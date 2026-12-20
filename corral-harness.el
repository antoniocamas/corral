;;; corral-harness.el --- harness/variant registry and launch commands -*- lexical-binding: t; -*-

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

;; A harness describes DETECTION for one coding-agent tool (how to
;; recognize working/blocked/idle from its screen) and nothing about how it's launched.  A variant
;; describes one way to launch it: a plain command string, registered
;; separately (typically from the user's own config, e.g.
;; setup-corral.el) so personal wrapper scripts never need to touch
;; this package's own files.  Each registered variant auto-generates
;; its own `corral-launch-<harness>[-<variant>]' command.
;;
;; Buffer naming always prompts for a suffix, pre-filled with a
;; computed default (the current project's root name via `project.el',
;; or the directory's basename otherwise) rather than fully
;; automating it -- a workspace root holding several sibling
;; repositories is a real, common case where automatic project
;; detection has nothing useful to suggest beyond that default, and
;; the user may want to override it either way.

;;; Code:

(require 'cl-lib)
(require 'corral-core)
(require 'corral-remote)
(require 'corral-vterm)

(cl-defstruct corral-harness
  id            ; symbol, e.g. 'claude, 'antigravity
  abbrev        ; short display prefix for the panel, e.g. "cl" for claude
  strategy      ; 'scrape
  classifier    ; function (tail-string -> state symbol)
  tail-chars    ; override `corral-vterm-tail-chars' if needed
  prompt-state  ; nil or function (tail point-offset -> `empty', `draft' or nil)
  paste-placeholder) ; nil or function (line-count -> regexp of a collapsed paste)

(defvar corral--harnesses (make-hash-table :test 'eq)
  "Harness id -> `corral-harness' struct.")

(defvar corral--variants (make-hash-table :test 'equal)
  "Hash table mapping (HARNESS-ID . VARIANT-NAME) to a command string.
VARIANT-NAME is nil for a harness's default/unnamed variant.")

(defun corral-harness-register (harness)
  "Register HARNESS (a `corral-harness'), keyed by its `id'."
  (puthash (corral-harness-id harness) harness corral--harnesses))

(defun corral-harness-get (harness-id)
  "Return the harness registered under HARNESS-ID, or nil."
  (gethash harness-id corral--harnesses))

(defun corral--project-root-name (directory)
  "Return a suggested name for DIRECTORY.
It is the current project's root directory name via `project.el' if
DIRECTORY is inside one, else DIRECTORY's own basename."
  (require 'project nil t)
  (let* ((default-directory directory)
         (proj (and (fboundp 'project-current) (project-current))))
    (if proj
        (file-name-nondirectory
         (directory-file-name
          (cond
           ((fboundp 'project-root) (project-root proj))
           ((fboundp 'project-roots) (car (project-roots proj)))
           (t directory))))
      (file-name-nondirectory (directory-file-name directory)))))

(defun corral--launcher-name (harness-id variant-name)
  "Return the launcher command symbol for HARNESS-ID and VARIANT-NAME."
  (intern (if variant-name
              (format "corral-launch-%s-%s" harness-id variant-name)
            (format "corral-launch-%s" harness-id))))

;; `corral-panel' requires this file, so it is required lazily below.
(declare-function corral--panel-window "corral-panel")
(declare-function corral-show-panel "corral-panel")

(defcustom corral-auto-show-panel t
  "When non-nil, launching a session opens the panel if it is hidden."
  :type 'boolean
  :group 'corral)

(defun corral--session-buffer-name (harness-id variant-name suffix
                                               &optional host)
  "Return the buffer name for HARNESS-ID/VARIANT-NAME/SUFFIX.
The shape is `*<harness>[-<variant>]-<suffix>*', or
`*<harness>[-<variant>]-<suffix>@<host>*' for a session on HOST; the
one `corral--split-host' and `corral--infer-session-info' parse back."
  (format "*%s%s*"
          (mapconcat #'identity
                     (delq nil (list (symbol-name harness-id)
                                     variant-name suffix))
                     "-")
          (if host (concat "@" host) "")))

(defun corral--split-host (name)
  "Split buffer NAME into (BASE . HOST).
NAME loses its surrounding *...*; HOST is the text after its last `@'
when that is non-empty, BASE what precedes it.  With no host, BASE is
the whole stripped name and HOST is nil."
  (let ((stripped (corral--strip-buffer-name name)))
    (if (string-match "\\`\\(.*\\)@\\([^@]+\\)\\'" stripped)
        (cons (match-string 1 stripped) (match-string 2 stripped))
      (cons stripped nil))))

(defun corral--rename-session (pane-id suffix)
  "Rename session PANE-ID to SUFFIX.
Update the panel label, the suffix stashed on the process for
`corral-recover-sessions', and the buffer name, which keeps the
session's host."
  (let* ((session (gethash pane-id corral--sessions))
         (buffer (plist-get session :buffer)))
    (unless (buffer-live-p buffer)
      (user-error "That session's buffer is gone"))
    (puthash pane-id (plist-put session :suffix suffix) corral--sessions)
    (let ((proc (get-buffer-process buffer)))
      (when proc (process-put proc 'corral-suffix suffix)))
    (with-current-buffer buffer
      (rename-buffer (corral--session-buffer-name
                      (plist-get session :harness)
                      (plist-get session :variant)
                      suffix
                      (plist-get session :host))
                     t))
    (run-hooks 'corral-session-change-hook)))

(defun corral--spawn-session (buffer-name directory harness-id variant-name
                                          suffix command remote)
  "Start a tracked vterm session and return its pane-id.
The buffer is named BUFFER-NAME and its shell starts in the local
DIRECTORY, typing COMMAND.  The session is registered under
HARNESS-ID/VARIANT-NAME/SUFFIX, and REMOTE, nil for a local session,
is passed to `corral--register'.  It starts at state `unknown'."
  (let* ((pane-id (corral--new-pane-id))
         (extra-env (list (cons "CORRAL_PANE_ID" pane-id)))
         (buffer (corral--vterm-spawn buffer-name directory extra-env)))
    (corral--register pane-id buffer harness-id variant-name suffix remote)
    (corral--vterm-send-command buffer command)
    (when corral-auto-show-panel
      (require 'corral-panel)
      (unless (corral--panel-window)
        (corral-show-panel)))
    pane-id))

(defun corral--remote-suffix (target)
  "Return the suggested session suffix for remote TARGET.
It is the last component of its directory, or its host for `~' or
`/', computed without a connection."
  (let ((localname (plist-get target :localname)))
    (if (member localname '("~" "/"))
        (plist-get target :host)
      (file-name-nondirectory localname))))

(defun corral--do-launch (harness-id variant-name command)
  "Prompt for a directory and a session name, then start a session.
Spawn and track a new vterm session for HARNESS-ID/VARIANT-NAME,
typing COMMAND into it.

A TRAMP directory such as /ssh:host:/path starts a remote session: the
vterm's shell is local and types `ssh -t host \"cd /path && COMMAND\"',
COMMAND wrapped in the host's persistence tool (see
`corral-remote-hosts'), and the buffer name ends in `@host'."
  (let ((harness (corral-harness-get harness-id)))
    (unless harness
      (user-error "No harness registered for `%s'" harness-id))
    (let* ((dir (read-directory-name (format "Start %s in directory: " harness-id)
                                      default-directory))
           (target (corral-remote-target dir))
           (suggestion (if target
                           (corral--remote-suffix target)
                         (corral--project-root-name dir)))
           (suffix (read-string (format "Session name suffix (default %s): " suggestion)
                                 nil nil suggestion))
           (host (plist-get target :host))
           (persist (and target (corral-remote-persist-for host)))
           (name (and persist (corral-remote-new-name suffix)))
           (buffer-name (generate-new-buffer-name
                         (corral--session-buffer-name harness-id variant-name
                                                      suffix host)))
           (pane-id
            (if target
                (corral--spawn-session
                 buffer-name (expand-file-name "~/") harness-id variant-name
                 suffix
                 (corral-remote-command target command (cdr persist) name)
                 (list :host host
                       :user (plist-get target :user)
                       :directory (plist-get target :directory)
                       :persist (car persist)
                       :persist-name name))
              (corral--spawn-session buffer-name dir harness-id variant-name
                                     suffix command nil))))
      ;; Idle, not working: COMMAND is typed after a short delay, and
      ;; the classifier takes over once the tool is on screen.
      (corral--set-state pane-id 'idle))))

(defun corral-harness-add-variant (harness-id variant-name command)
  "Register COMMAND as a launchable variant of HARNESS-ID.
COMMAND is a plain shell command string and may include flags.  Also
define the interactive command
`corral-launch-<HARNESS-ID>[-<VARIANT-NAME>]' for it.

Call this from your own configuration (e.g. a setup-corral.el you
load from init), not from a harness's own defining file -- which
wrapper scripts/flags you personally use is not this package's
concern.

Signals `user-error' when HARNESS-ID is not registered: a variant
whose harness never loaded (its file missing from the `load-path', or
an installed copy predating it) can never launch, and registering it
anyway just hides that behind a confusing error at launch time."
  (unless (corral-harness-get harness-id)
    (user-error "No harness registered for `%s' -- its corral-%s.el \
never loaded (or the installed copy predates it); load the harness \
before adding variants" harness-id harness-id))
  (puthash (cons harness-id variant-name) command corral--variants)
  (let ((name (corral--launcher-name harness-id variant-name)))
    (defalias name
      (lambda ()
        (interactive)
        (corral--do-launch harness-id variant-name command))
      (format "Launch a %s session%s, tracked in the corral panel.
Prompts for a directory and a session name (see `corral--do-launch').
A TRAMP directory such as /ssh:host:/path launches it on that host,
in a buffer whose name ends in `@host'."
              harness-id (if variant-name (format " (variant %s)" variant-name) ""))))
  ;; Keep the launch keymap's vanilla keys in sync: a newly registered
  ;; harness/variant may have just created the launcher this map binds.
  (corral--rebuild-launch-map))

(defun corral--harness-ids ()
  "All registered harness ids."
  (let (ids) (maphash (lambda (id _) (push id ids)) corral--harnesses) ids))

(defun corral--registered-variant-names (harness-id)
  "Return the names (strings) of every NAMED variant of HARNESS-ID.
The unnamed default variant is excluded: it has no name to match
against a buffer name in the first place."
  (let (names)
    (maphash (lambda (key _)
               (when (and (eq (car key) harness-id) (cdr key))
                 (push (cdr key) names)))
             corral--variants)
    names))

(defun corral--strip-buffer-name (buffer-name)
  "BUFFER-NAME with its surrounding *...* removed, if any."
  (string-trim buffer-name "\\*" "\\*"))

(defun corral--infer-session-info (buffer-name)
  "Infer (HARNESS-ID VARIANT-NAME . SUFFIX) from BUFFER-NAME.
BUFFER-NAME has the `<harness>[-<variant>]-<suffix>' shape that
`corral--do-launch' builds buffer names from.  Return nil if no
registered harness id matches at all.

Matches HARNESS-ID and VARIANT-NAME against what is actually
registered, then keeps everything left over as SUFFIX verbatim rather
than splitting further on every `-' -- a suffix is very often a
project directory name that contains its own hyphens (e.g.
\"my-project\"), and blindly splitting on all of them would mangle it."
  (let ((stripped (corral--strip-buffer-name buffer-name)))
    (catch 'found
      (dolist (id (corral--harness-ids))
        (let ((prefix (concat (symbol-name id) "-")))
          (when (string-prefix-p prefix stripped)
            (let ((rest (substring stripped (length prefix))))
              (dolist (variant (corral--registered-variant-names id))
                (let ((vprefix (concat variant "-")))
                  (when (string-prefix-p vprefix rest)
                    (throw 'found (cl-list* id variant (substring rest (length vprefix)))))))
              (throw 'found (cl-list* id nil rest))))))
      nil)))

(defvar corral-adopt-remote-function nil
  "Function returning the remote identity of a buffer to adopt, or nil.
It is called by `corral-adopt-buffer' with HOST and BASE-NAME, the
buffer name split by `corral--split-host', and returns the REMOTE
plist for `corral--register' from a remembered record of that
session, or nil when there is none.")

;;;###autoload
(defun corral-adopt-buffer (buffer &optional harness-id variant-name suffix)
  "Re-register BUFFER under HARNESS-ID/VARIANT-NAME/SUFFIX.
BUFFER is a live vterm buffer already running a session that
`corral--do-launch' started but that corral has since lost track of.
All three are inferred from BUFFER's own name (see
`corral--infer-session-info') when called interactively, so there is
normally nothing to type beyond which buffer.  Recovering SUFFIX
specifically matters for the panel: without it, `corral--panel-label'
falls back to BUFFER's full raw name instead of the short abbreviated
label every other session gets.

A name ending in `@host' is a remote session: it is registered with
the host and directory of the remembered record of that session (see
`corral-recover-sessions'), and with no such record nothing is
registered.  So a local session whose suffix holds `@' cannot be
adopted.

This is specifically for a session that predates the process-property
stashing `corral--register' now does at launch time -- e.g. one
launched before that code existed, then dropped by
`corral-reload-from-source' with nothing for `corral-recover-sessions'
to find.  It is NOT a general \"attach to any pre-existing terminal\"
command: BUFFER's process must still carry the CORRAL_PANE_ID
`corral--do-launch' set in its environment at spawn time, or there is
nothing authoritative to recover the pane-id from, and this refuses
rather than invent one -- a wrong pane-id would silently misdirect a
process already running inside it. Only works where
`corral--process-environ-value' does (Linux's /proc)."
  (interactive (list (read-buffer "Adopt buffer: " nil t)))
  (let* ((buf (get-buffer buffer))
         (proc (and buf (get-buffer-process buf)))
         (split (and buf (corral--split-host (buffer-name buf))))
         (remote nil))
    (unless proc
      (user-error "No live process in buffer `%s'" buffer))
    (when (cdr split)
      (setq remote (and corral-adopt-remote-function
                        (funcall corral-adopt-remote-function
                                 (cdr split) (car split))))
      (unless remote
        (user-error "No remembered record for %s; nothing registered"
                    (buffer-name buf))))
    (unless harness-id
      (let ((inferred (corral--infer-session-info (car split))))
        (unless inferred
          (user-error "Could not infer a harness from buffer name `%s' \
(stripped to `%s'; known harnesses: %s) -- pass HARNESS-ID explicitly"
                      (buffer-name buf)
                      (corral--strip-buffer-name (buffer-name buf))
                      (mapconcat #'symbol-name (corral--harness-ids) ", ")))
        (setq harness-id (nth 0 inferred)
              variant-name (or variant-name (nth 1 inferred))
              suffix (or suffix (nthcdr 2 inferred)))))
    (let ((pane-id (corral--process-environ-value (process-id proc) "CORRAL_PANE_ID")))
      (unless pane-id
        (user-error "Could not recover CORRAL_PANE_ID from %s's environment -- \
was it really started by `corral--do-launch'?" buffer))
      ;; The env id can collide with a DIFFERENT live session's when a
      ;; pre-fix launch (before `corral--new-pane-id' became
      ;; collision-safe) stamped duplicate CORRAL_PANE_IDs into two
      ;; shells. Adopting under the shared id would overwrite the other
      ;; session in the panel; hand this one a fresh, free id instead.
      (let ((existing (gethash pane-id corral--sessions)))
        (when (and existing (not (eq (plist-get existing :buffer) buf)))
          (setq pane-id (corral--new-pane-id))))
      (corral--register pane-id buf harness-id variant-name suffix remote)
      (message "corral: adopted %s as pane %s (harness %s%s)"
                buffer pane-id harness-id
                (if variant-name (format ", variant %s" variant-name) "")))))

;;; Launching: dispatcher + auto-generated prefix keymap

;; Two ways to launch, both over the SAME runtime-registered variant
;; table (`corral--variants'), so a variant added from user config
;; appears in both with nothing to wire up per variant:
;;
;; - `corral-launch': a `completing-read' dispatcher over EVERY
;;   registered variant (vanilla and named -- claude, claude-zai,
;;   kiro-mcp, ...). One command, reaches everything.
;; - `corral-launch-map': a prefix keymap with a direct key per harness
;;   for its VANILLA (unnamed) launcher, plus `l' for the dispatcher.
;;   Keys are generated from the registered harnesses, not hardcoded,
;;   so a harness added later gets a key automatically (consistent with
;;   how the rest of corral discovers harnesses dynamically rather than
;;   from a fixed list).

(defun corral--variant-label (harness-id variant-name)
  "Return the completion label for HARNESS-ID and VARIANT-NAME.
It is the harness id, or `harness-variant' for a named one, the same
shape as its launcher command name without the `corral-launch-'
prefix."
  (if variant-name
      (format "%s-%s" harness-id variant-name)
    (symbol-name harness-id)))

(defun corral--launch-candidates ()
  "Return an alist of (LABEL . (HARNESS-ID . VARIANT-NAME)).
It covers every registered variant, vanilla and named."
  (let (out)
    (maphash (lambda (key _command)
               (push (cons (corral--variant-label (car key) (cdr key)) key) out))
             corral--variants)
    (sort out (lambda (a b) (string< (car a) (car b))))))

;;;###autoload
(defun corral-launch ()
  "Launch a corral session, choosing the variant from a completion prompt.
Offers every registered variant -- a harness's vanilla command and any
named variants (wrapper scripts, flags) added via
`corral-harness-add-variant'.  Then prompts for a directory and session
name like every launcher (see `corral--do-launch').  A TRAMP directory
such as /ssh:host:/path launches the variant's command unchanged on
that host, in a buffer whose name ends in `@host'."
  (interactive)
  (let ((candidates (corral--launch-candidates)))
    (unless candidates
      (user-error "No corral launch variants registered"))
    (let* ((label (completing-read "Launch session: " candidates nil t))
           (key (cdr (assoc label candidates))))
      (when key
        (corral--do-launch (car key) (cdr key)
                           (gethash key corral--variants))))))

(defvar corral-launch-map (make-sparse-keymap)
  "Prefix keymap for launching corral sessions.
Populated by `corral--rebuild-launch-map' from the registered
harnesses: one key per harness for its vanilla launcher, plus `l' for
the `corral-launch' dispatcher.  Bind this map to a prefix of your
choice (see the example config).")

(defun corral--launch-key-for (harness-id taken)
  "Pick a single-character key string for HARNESS-ID not in TAKEN.
TAKEN is a list of strings.  Tries each letter of the harness name in turn, then
falls back to any free lowercase letter, so first-letter clashes
between two harnesses never drop one.  Returns nil only if every
lowercase letter is somehow taken."
  (let ((name (symbol-name harness-id)))
    (or (cl-loop for ch across name
                 for s = (char-to-string (downcase ch))
                 when (and (string-match-p "[a-z]" s) (not (member s taken)))
                 return s)
        (cl-loop for ch from ?a to ?z
                 for s = (char-to-string ch)
                 unless (member s taken) return s))))

(defun corral--rebuild-launch-map ()
  "Rebuild `corral-launch-map' from the currently registered harnesses.
`l' is reserved for the `corral-launch' dispatcher; each harness then
gets a letter via `corral--launch-key-for' bound to its vanilla
launcher `corral-launch-<harness>'.  Idempotent -- call it after a
harness or variant is (re)registered."
  (setcdr corral-launch-map nil)         ; clear without rebinding the symbol
  (define-key corral-launch-map (kbd "l") #'corral-launch)
  (let ((taken (list "l")))
    (dolist (harness-id (sort (copy-sequence (corral--harness-ids))
                              (lambda (a b) (string< (symbol-name a) (symbol-name b)))))
      (let ((key (corral--launch-key-for harness-id taken))
            (launcher (corral--launcher-name harness-id nil)))
        (when (and key (fboundp launcher))
          (push key taken)
          (define-key corral-launch-map (kbd key) launcher)))))
  corral-launch-map)

(provide 'corral-harness)
;;; corral-harness.el ends here
