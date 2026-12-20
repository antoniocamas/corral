;; PRT-04 t3: Kiro on tcsh-host (tcsh login shell, tmux 2.7) under the
;; same template: the quoted command as one word in a directory with a
;; space, a turn, an approval dialog, a drop mid-turn, reattach, kill.
(setq prt-classifier #'corral-kiro--classify)
(defconst prt-tpl (concat "tmux -L corral -f /dev/null new-session -A -s %n %c"
                          " \\; set-option prefix None \\; set-option status off \\; set-option mouse off"
                          " \\; set-option set-titles on \\; set-option set-titles-string '#{pane_title}'"
                          " \\; set-option -s focus-events on"))
(defconst prt-attach "tmux -L corral attach-session -t %n")
(defconst prt-exists "tmux -L corral has-session -t %n")
(defconst prt-kill "tmux -L corral kill-session -t %n")
(defconst prt-name "corral-t3-00000b")

(defun prt-kiro-submit (b text)
  (with-current-buffer b (vterm-send-string text))
  (prt-pump 0.5)
  (with-current-buffer b (vterm-send-string "\r")))

(call-process "ssh" nil nil nil "-o" "BatchMode=yes" "tcsh-host" "mkdir -p '/tmp/corral prt04'")
(let ((b (prt-spawn "*kiro-t3@tcsh-host*"
                    (prt-launch-line "tcsh-host" "/tmp/corral prt04" prt-tpl prt-name "kiro-cli chat"))))
  (prt-watch b 60 (prt-has "\\(›\\|Trust\\)"))
  (prt-pump 3)
  (prt-snap b "startup")
  (with-temp-buffer
    (call-process "ssh" nil t nil "-o" "BatchMode=yes" "tcsh-host"
                  (prt-expand "tmux -L corral display-message -p -t %n '#{pane_start_command} | #{pane_current_path}'" prt-name ""))
    (prt-log "RESULT start command and path: %s"
             (car (last (split-string (string-trim (buffer-string)) "\n")))))
  (when (string-match-p "Trust" (prt-bottom b 20))
    (with-current-buffer b (vterm-send-string "\r"))
    (prt-watch b 20 (prt-has "›")) (prt-pump 2))
  (prt-log "children of the vterm shell: %S" (prt-children b))

  (prt-log "== turn")
  (prt-kiro-submit b "Write a 200-word story about a lighthouse keeper. Do not use any tools.")
  (prt-log "RESULT turn: %S" (prt-watch b 120 'idle))
  (prt-snap b "turn-done")

  (prt-log "== approval dialog, then Esc")
  (prt-kiro-submit b "Run the shell command: touch /tmp/corral-prt04-marker")
  (prt-log "RESULT to blocked: %S" (prt-watch b 90 'blocked))
  (prt-snap b "blocked")
  (with-current-buffer b (vterm-send-key "<escape>"))
  (prt-log "RESULT after esc: %S" (prt-watch b 20 'idle))

  (prt-log "== drop mid-turn")
  (prt-kiro-submit b "Write a 400-word story about a desert caravan. Do not use any tools.")
  (prt-pump 4)
  (prt-snap b "before-drop")
  (prt-drop b)
  (prt-snap b "after-drop")
  (prt-bg "tcsh-host" prt-exists prt-name)
  (prt-pump 25)
  (prt-log "== C-u + attach")
  (with-current-buffer b (vterm-send-string "garbage typed at the shell"))
  (prt-pump 0.5)
  (prt-pump 0.5)
  (prt-log "LINE before C-u: %S" (car (last (split-string (string-trim-right (corral--buffer-tail b 400)) "\n"))))
  (with-current-buffer b (vterm-send-string "\C-u"))
  (prt-pump 0.5)
  (prt-log "LINE after C-u: %S" (car (last (split-string (string-trim-right (corral--buffer-tail b 400)) "\n"))))
  (prt-type b (prt-attach-line "tcsh-host" prt-attach prt-name))
  (prt-pump 4)
  (prt-snap b "after-attach")
  (prt-log "RESULT after attach: %S" (prt-watch b 90 'idle))
  (prt-snap b "after-attach-settled")

  (prt-log "== kill")
  (prt-bg "tcsh-host" prt-kill prt-name)
  (prt-pump 3)
  (prt-bg "tcsh-host" prt-exists prt-name)
  (prt-log "children after kill: %S" (prt-children b))
  (prt-snap b "after-kill"))
