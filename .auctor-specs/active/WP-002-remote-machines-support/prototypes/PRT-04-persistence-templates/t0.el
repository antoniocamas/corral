;; PRT-04 t0: tmux basics on both hosts, no harness -- options accepted,
;; exit codes of has-session, session names with . and :.
(dolist (host '("bash-host" "tcsh-host"))
  (prt-log "== %s" host)
  (with-temp-buffer
    (call-process "ssh" nil t nil "-o" "BatchMode=yes" host
                  "tmux -L corral -f /dev/null new-session -d -s corral-t0-abc123 'sleep 60' \\; set-option prefix None \\; set-option status off \\; set-option mouse off \\; set-option set-titles on \\; set-option set-titles-string '#{pane_title}' ; echo new=$? ; tmux -L corral show-options -t corral-t0-abc123 ; tmux -L corral has-session -t corral-t0-abc123 ; echo has-live=$? ; tmux -L corral has-session -t corral-t0-nothere ; echo has-missing=$? ; tmux -L corral new-session -d -s a.b 'sleep 5' ; echo dot=$? ; tmux -L corral new-session -d -s a:b 'sleep 5' ; echo colon=$? ; tmux -L corral ls ; tmux -L corral kill-session -t corral-t0-abc123 ; echo kill=$? ; tmux -L corral has-session -t corral-t0-abc123 ; echo has-after-kill=$? ; tmux -L corral kill-server 2>/dev/null; true")
    (prt-log "%s" (replace-regexp-in-string "\\*\\*.*\n" "" (buffer-string)))))
