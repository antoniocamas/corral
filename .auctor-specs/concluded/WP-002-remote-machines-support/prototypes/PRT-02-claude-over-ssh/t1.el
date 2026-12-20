;; PRT-02 t1: Claude on bash-host over ssh in vterm -- startup, trust
;; dialog, a short turn, a long streaming turn, a permission dialog
;; cancelled with Esc, then /exit and the bare shell left behind.
(let ((b (prt-spawn "*claude-prt02@bash-host*"
                    "ssh -t bash-host 'mkdir -p /tmp/corral-prt02 && cd /tmp/corral-prt02 && claude'")))
  (prt-log "== startup (trust dialog expected: blocked)")
  (prt-watch b 40 (prt-screen-has "\\(Enter to confirm\\|❯\\)"))
  (prt-pump 1.5)
  (prt-snap b "startup")
  (when (string-match-p "Enter to confirm" (corral--buffer-tail b))
    (with-current-buffer b (vterm-send-string "\r"))
    (prt-log "== trust accepted")
    (prt-watch b 20 (prt-screen-has "^❯"))
    (prt-pump 2)
    (prt-snap b "after-trust"))

  (prt-log "== short turn")
  (with-current-buffer b (vterm-send-string "Reply with the single word pong."))
  (prt-pump 0.5)
  (with-current-buffer b (vterm-send-string "\r"))
  (prt-watch b 60 'idle)
  (prt-snap b "short-done")

  (prt-log "== long streaming turn")
  (with-current-buffer b (vterm-send-string "Write a 250-word story about a lighthouse keeper. Do not use any tools."))
  (prt-pump 0.5)
  (with-current-buffer b (vterm-send-string "\r"))
  (prt-pump 4)
  (prt-snap b "long-mid")
  (prt-watch b 120 'idle)
  (prt-snap b "long-done")

  (prt-log "== permission dialog (blocked expected), then Esc")
  (with-current-buffer b (vterm-send-string "Use the Bash tool to run exactly: touch /tmp/corral-prt02/marker"))
  (prt-pump 0.5)
  (with-current-buffer b (vterm-send-string "\r"))
  (prt-watch b 60 'blocked)
  (prt-snap b "blocked")
  (with-current-buffer b (vterm-send-key "<escape>"))
  (prt-watch b 20 'idle)
  (prt-pump 2)
  (prt-snap b "after-esc")

  (prt-log "== /exit, bare local shell remains")
  (with-current-buffer b (vterm-send-string "/exit"))
  (prt-pump 0.8)
  (with-current-buffer b (vterm-send-string "\r"))
  (prt-pump 5)
  (prt-snap b "after-exit")
  (prt-log "process live: %s" (process-live-p (get-buffer-process b))))

(prt-log "== unreachable host")
(let ((b (prt-spawn "*claude-prt02@nohost*"
                    "ssh -o ConnectTimeout=5 -t no-such-host-prt02.invalid 'cd /tmp && claude'")))
  (prt-pump 8)
  (prt-snap b "unreachable"))

(prt-log "== command not found on remote")
(let ((b (prt-spawn "*claude-prt02-missing@bash-host*"
                    "ssh -t bash-host 'cd /tmp && no-such-cmd-prt02'")))
  (prt-pump 8)
  (prt-snap b "cmd-not-found"))
