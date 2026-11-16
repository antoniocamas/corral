;;; corral-kiro.el --- Kiro CLI harness (scrape strategy) -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Antonio Camas

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Kiro CLI (`kiro-cli') does have an agent-lifecycle hook system, but
;; those hooks only fire for a *named agent config file*
;; (~/.kiro/agents/<name>.json), not for the built-in default agent a
;; plain `kiro-cli chat' runs -- and none of its hook triggers
;; (agentSpawn/userPromptSubmit/preToolUse/postToolUse/stop)
;; corresponds to "blocked, waiting on a tool-permission decision", the
;; one state that most needs the panel's attention.  So this harness
;; uses corral's scrape strategy (`corral-scrape.el') instead:
;; periodically read the tail of the tracked buffer and classify it
;; against known on-screen text.
;;
;; Rules below are ported from herdr's own `kiro.toml' manifest
;; (`src/detect/manifests/kiro.toml', id "kiro", version 2026.09.19.1,
;; aliases ["kiro-cli"]) -- the same evidence-based, priority-ordered
;; screen-text approach `corral-antigravity.el' took from
;; `antigravity.toml'.  All literal matching is case-insensitive, as
;; herdr lowercases both sides before a `contains' test.
;;
;; REGION SCOPING is essential and was the fix after the first live
;; test.  Every kiro.toml rule matches only the bottom few NON-EMPTY
;; lines (`bottom_non_empty_lines(4)' for the live idle/working footer,
;; `(8)' for a dialog), never the whole scrollback.  corral hands the
;; classifier a ~20000-char tail, so a *previous* dialog's
;; `esc to close'/`esc to cancel' text still in scrollback forced a
;; permanent false `blocked' until this was scoped to the live footer
;; lines the way herdr does.  See `corral-scrape-bottom-non-empty-lines'.
;;
;; The blocked rules also gate on a footer AND a body line together,
;; not a lone phrase -- the first port matched `esc to close' or
;; `esc to cancel' alone and over-fired.  See `corral-kiro--blocked-p'.
;;
;; Ported rules and the state each yields:
;;   - tool_approval / crew_approval / question_panel (priorities
;;     1050/1040/1030) -> `blocked': a permission/approval/question
;;     dialog is up.  (tool_approval_edit, 1045, folds into the same
;;     footer+option gate.)
;;   - live_prompt_idle (1100) -> `idle': the live "ask a question or
;;     describe a task" prompt.
;;   - live_working_footer (950) -> `working': "kiro is working" /
;;     "type to steer" / "ctrl+s to queue".
;;
;; DELIBERATELY NOT ported: kiro.toml's osc_title_working (900) and
;; osc_progress_working (890) rules.  Those match against the terminal's
;; OSC title / OSC progress escape sequences (herdr feeds them to its
;; engine as separate `osc_title'/`osc_progress' regions), not against
;; rendered buffer text.  corral's scrape strategy only ever sees the
;; rendered buffer tail (`corral--buffer-tail'), so there is no
;; equivalent input to match them against -- porting them would be a
;; guess, which `.agents/rules/harness-design.md' forbids.
;;
;; NOTE on ordering: within the scoped regions the three footers are
;; mutually exclusive on screen (a dialog replaces the live footer), so
;; ordering only decides a rare double-match.  blocked is checked first
;; (it most needs the panel's attention); among non-blocked footers
;; idle precedes working, mirroring kiro.toml's 1100 > 950.

;;; Code:

(require 'cl-lib)
(require 'corral-core)
(require 'corral-harness)
(require 'corral-scrape)

;; Region scoping -- the key correction after live testing. kiro.toml
;; matches its blocked/idle/working rules only against the bottom few
;; NON-EMPTY lines (`bottom_non_empty_lines(4)'/`(8)'), never the whole
;; scrollback. corral hands the classifier a large character tail
;; (`corral-vterm-tail-chars', ~20000), so an earlier dialog's
;; `esc to close'/`esc to cancel' text still sitting in scrollback
;; would otherwise force `blocked' forever even after Kiro has moved on
;; to working or idle. Scoping to the live footer lines the way herdr
;; does is what makes the three states mutually exclusive. The region
;; helper (`corral-scrape-bottom-non-empty-lines') lives in
;; `corral-scrape.el', shared with the other scrape harnesses.

;; Blocked: an approval/question dialog is up. kiro.toml gates each
;; blocked rule on BOTH a dialog footer AND a dialog body line -- not a
;; lone footer phrase, which over-matched in the first port. The footer
;; `esc to close ... to navigate/to select/tab to edit' (tool_approval)
;; or the `... to navigate ... to submit ... esc to cancel' cluster
;; (question_panel) is the footer; an option line (`❯ Yes, single
;; permission', `Allow'/`Deny', etc.) or `tool approval'/`approve all
;; pending' (crew_approval) is the body.

(defconst corral-kiro--approval-footer-regexp
  "esc to close\\(?:.*to navigate\\|.*to select\\|.*tab to edit\\)"
  "Case-insensitive footer from kiro.toml's `tool_approval'.
It is `esc to close' followed by navigation hints.  Requires more than a bare
`esc to close' so a stale close hint alone doesn't trip blocked.")

(defconst corral-kiro--approval-option-line-regexp
  "^[ \t]*[>❯][ \t]*\\(allow\\|always allow\\|deny\\|always deny\\|yes, single permission\\|trust,\\|trust \\|no (tab to edit)\\|entire tool\\)"
  "Case-insensitive regexp for a selected option line in an approval dialog.
A selected option starts with `>' or `❯'; from kiro.toml's `tool_approval'
option regexps.")

(defconst corral-kiro--crew-approval-contains
  '("tool approval" "approve all pending"
    "configure individually (agent monitor)" "exit (cancel subagents)")
  "Body phrases from kiro.toml's `crew_approval' (any one).")

(defconst corral-kiro--question-panel-contains
  '("to navigate" "to submit" "esc to cancel")
  "Phrase cluster from kiro.toml's `question_panel'.
All three must be present together.")

(defconst corral-kiro--idle-line-regexp
  "^[ \t]*[>›][ \t]*ask a question or describe a task"
  "Regexp for the live idle prompt line (kiro.toml `live_prompt_idle').")

(defconst corral-kiro--working-contains
  '("kiro is working" "type to steer" "ctrl+s to queue")
  "Phrases from kiro.toml's `live_working_footer' (any one).")

(defun corral-kiro--contains-p (text needle)
  "Return non-nil if TEXT contains NEEDLE, ignoring case."
  (let ((case-fold-search t))
    (and (string-match-p (regexp-quote needle) text) t)))

(defun corral-kiro--line-matches-p (text regexp)
  "Return non-nil if any line of TEXT matches REGEXP, ignoring case.
This is herdr's `line_regex' semantics (match tested per line)."
  (let ((case-fold-search t))
    (cl-some (lambda (l) (string-match-p regexp l)) (split-string text "\n"))))

(defun corral-kiro--blocked-p (region)
  "Return non-nil if REGION shows an approval or question dialog.
REGION is the bottom non-empty lines.  Follows kiro.toml's blocked rules --
each requiring a footer AND a body line, not a lone phrase."
  (or
   ;; tool_approval: approval footer + a selected option line.
   (and (corral-kiro--line-matches-p region corral-kiro--approval-footer-regexp)
        (corral-kiro--line-matches-p region corral-kiro--approval-option-line-regexp))
   ;; crew_approval: any of its distinctive body phrases.
   (cl-some (lambda (n) (corral-kiro--contains-p region n))
            corral-kiro--crew-approval-contains)
   ;; question_panel: all three cluster phrases present together.
   (cl-every (lambda (n) (corral-kiro--contains-p region n))
             corral-kiro--question-panel-contains)))

(defun corral-kiro--classify (tail)
  "Classify TAIL for a Kiro CLI session.
Return `blocked', `idle', or `working'.  All matching is scoped to the
bottom non-empty lines of TAIL (see
`corral-scrape-bottom-non-empty-lines'), not the whole scrollback -- the
correction after live testing, where stale dialog text in scrollback
forced a permanent false `blocked'.

Order mirrors kiro.toml's priorities with one deliberate change:
blocked is checked before idle/working (it most needs the panel's
attention, and a dialog replaces the live footer on screen).  Among the
non-blocked footers, idle outranks working, as `live_prompt_idle'
\(1100) outranks `live_working_footer' (950).  Unmatched falls back to
idle."
  (let* ((blocked-region (corral-scrape-bottom-non-empty-lines tail 8))
         (live-region (corral-scrape-bottom-non-empty-lines tail 4)))
    (cond
     ((corral-kiro--blocked-p blocked-region) 'blocked)
     ((corral-kiro--line-matches-p live-region corral-kiro--idle-line-regexp) 'idle)
     ((cl-some (lambda (n) (corral-kiro--contains-p live-region n))
               corral-kiro--working-contains)
      'working)
     (t 'idle))))

(defconst corral-kiro--prompt-region-lines 12
  "Number of bottom non-empty lines searched for the prompt line.")

(defconst corral-kiro--idle-placeholder "ask a question or describe a task"
  "Text kiro shows in an empty prompt.")

(defun corral-kiro--prompt-state (tail _point-offset)
  "Return the prompt state of a Kiro CLI screen: `empty', `draft' or nil.
TAIL is the screen text.  The prompt is the last of the bottom lines
starting with `›'; its text being empty or the placeholder reads
`empty', anything else `draft'.  Nil when no such line is shown.  The
cursor is not needed."
  (let* ((lines (split-string
                 (corral-scrape-bottom-non-empty-lines
                  tail corral-kiro--prompt-region-lines)
                 "\n"))
         (line (cl-find-if (lambda (l) (string-prefix-p "›" l))
                           lines :from-end t)))
    (when line
      (let ((text (string-trim (substring line 1)))
            (case-fold-search t))
        (if (or (string-empty-p text)
                (string-prefix-p corral-kiro--idle-placeholder text t))
            'empty
          'draft)))))

(defun corral-kiro--paste-placeholder (line-count)
  "Return the regexp of the collapsed paste of LINE-COUNT lines."
  (format "›[ \u00a0]+%d lines" line-count))

(corral-harness-register
 (make-corral-harness :id 'kiro
                       :abbrev "kr"
                       :strategy 'scrape
                       :classifier #'corral-kiro--classify
                       :prompt-state #'corral-kiro--prompt-state
                       :paste-placeholder #'corral-kiro--paste-placeholder))

(corral-harness-add-variant 'kiro nil "kiro-cli chat")

(provide 'corral-kiro)
;;; corral-kiro.el ends here
