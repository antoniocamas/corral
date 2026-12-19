(setq prt-result
 (let* ((b (prt-spawn "*mosh*" "mosh --predict=always remote-host")) out)
   (prt-wait b "remote-host>" 60) (prt-pump 2.0)
   ;; type 3 chars slowly, snapshot last line each time it changes
   (dolist (ch '("Q" "J" "X"))
     (let ((t0 (float-time)) last)
       (with-current-buffer b (vterm-send-key ch))
       (while (< (- (float-time) t0) 0.4)
         (accept-process-output nil 0.002)
         (let* ((tx (prt-text b)) (ln (car (last (split-string (string-trim-right tx) "\n")))))
           (unless (equal ln last)
             (setq last ln)
             (push (format "%s +%.0fms: %S" ch (* 1000 (- (float-time) t0)) (substring ln 0 (min 60 (length ln)))) out))))
       (prt-pump 0.3)))
   (push (format "props on typed char? %S"
                 (with-current-buffer b (save-excursion (goto-char (point-min))
                   (when (re-search-forward "[QJX]" nil t) (text-properties-at (1- (point))))))) out)
   (delete-process (get-buffer-process b))
   (mapconcat #'identity (nreverse out) "\n")))
