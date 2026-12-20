(defun prt-time-call (&rest args)
  "Run ARGS synchronously, return (SECS . OUTPUT-TAIL)."
  (let ((t0 (float-time)))
    (with-temp-buffer
      (apply #'call-process args)
      (cons (- (float-time) t0) (buffer-string)))))
(defvar prt-cm "-o ControlMaster=auto -o ControlPath=/tmp/prt01-cm-%C -o ControlPersist=120")
(defun prt-ssh (cm &rest cmd)
  (apply #'prt-time-call "ssh" nil t nil
         (append (when cm (split-string prt-cm)) (list "-o" "BatchMode=yes" "remote-host") cmd)))
(defun prt-ms (xs) (mapconcat (lambda (x) (format "%.0f" (* 1000 x))) xs ","))

(setq prt-result
 (let (out)
   ;; B: connect cost, plain vs ControlMaster
   (push (format "B plain  ssh true x4 (ms): %s" (prt-ms (cl-loop repeat 4 collect (car (prt-ssh nil "true"))))) out)
   (push (format "B CM     ssh true x6 (ms): %s" (prt-ms (cl-loop repeat 6 collect (car (prt-ssh t "true"))))) out)
   ;; C: tmux
   (prt-ssh t "tmux kill-session -t prt01 2>/dev/null; true")
   (let* ((b (prt-spawn "*kiro-tmux*"
                        "ssh -o ControlMaster=auto -o ControlPath=/tmp/prt01-cm-%C -t remote-host \"tmux new-session -A -s prt01 'cd /tmp/corral-prt01-scratch && kiro-cli chat'\""))
          (r (prt-wait b "ask a question or describe a task" 60)))
     (prt-pump 1.0)
     (push (format "C tmux: prompt visible after %s; classify in vterm=%s prompt-state=%S"
                   (and r (format "%.2fs" r)) (prt-classify-now b)
                   (corral-kiro--prompt-state (corral--buffer-tail b) nil)) out)
     (push (format "C vterm tail (tmux status bar visible?):\n%s"
                   (corral-scrape-bottom-non-empty-lines (corral--buffer-tail b) 5)) out)
     ;; submit a turn inside tmux and watch states through vterm
     (with-current-buffer b (vterm-send-string "reply with the single word ok"))
     (prt-pump 0.3)
     (with-current-buffer b (vterm-send-string "\r"))
     (let ((t0 (float-time)) last seen)
       (while (< (- (float-time) t0) 8)
         (accept-process-output nil 0.02)
         (let ((st (prt-classify-now b)))
           (unless (eq st last) (setq last st)
                   (push (format "%.0fms %s" (* 1000 (- (float-time) t0)) st) seen))))
       (push (format "C tmux turn states via vterm: %s" (mapconcat #'identity (nreverse seen) " -> ")) out))
     ;; drop the connection
     (delete-process (get-buffer-process b))
     (prt-pump 1.0)
     (push (format "C after drop, tmux ls: %s"
                   (string-trim (cdr (prt-ssh t "tmux ls 2>&1 | grep prt01")) )) out)
     ;; capture-pane polling cost
     (let* ((calls (cl-loop repeat 8 collect (prt-ssh t "tmux capture-pane -p -t prt01")))
            (txt (cdr (car calls))))
       (push (format "C capture-pane via CM x8 (ms): %s" (prt-ms (mapcar #'car calls))) out)
       (push (format "C capture-pane classify: %s prompt-state=%S"
                     (corral-kiro--classify txt) (corral-kiro--prompt-state txt nil)) out))
     (let ((calls (cl-loop repeat 3 collect (prt-ssh nil "tmux capture-pane -p -t prt01"))))
       (push (format "C capture-pane NO CM x3 (ms): %s" (prt-ms (mapcar #'car calls))) out))
     ;; reattach
     (let* ((b2 (prt-spawn "*kiro-tmux2*" "ssh -t remote-host 'tmux attach -t prt01'"))
            (r2 (prt-wait b2 "ask a question or describe a task" 30)))
       (prt-pump 1.0)
       (push (format "C reattach: prompt visible after %s classify=%s"
                     (and r2 (format "%.2fs" r2)) (prt-classify-now b2)) out)))
   (prt-ssh t "tmux kill-session -t prt01; true")
   (call-process "ssh" nil nil nil "-o" "ControlPath=/tmp/prt01-cm-%C" "-O" "exit" "remote-host")
   (mapconcat #'identity (nreverse out) "\n")))
