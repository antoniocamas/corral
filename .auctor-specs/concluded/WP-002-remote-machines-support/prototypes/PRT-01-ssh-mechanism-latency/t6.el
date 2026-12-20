(require 'tramp)
;; setting copied from the author's ~/.emacs.d/setup-files/setup-tramp.el
(setq tramp-shell-prompt-pattern
      "\\(?:^\\|\r\\)[^]#$%>\n]*#?[]#$%>] *\\(?:# [^\n]* \\)?\\(\e\\[[0-9;]*[a-zA-Z] *\\)*")
(defun prt-ms1 (x) (format "%.0fms" (* 1000 x)))
(defmacro prt-timed (&rest body)
  `(let ((t0 (float-time)) (v (progn ,@body))) (cons (- (float-time) t0) v)))
(setq prt-result
 (let* ((p "/ssh:remote-host:/work/project/") out)
   (let* ((b (prt-spawn "*ssh-plain*" "ssh remote-host")))
     (prt-wait b "connected to:" 30) (prt-pump 1.0)
     (with-current-buffer b (vterm-send-string "cd /work/project\n"))
     (prt-pump 1.0)
     (push (format "Q5 vterm-over-ssh default-directory after remote cd: %S" (buffer-local-value 'default-directory b)) out))
   (let ((r1 (prt-timed (file-exists-p p)))
         (r2 (prt-timed (file-exists-p p)))
         (r3 (prt-timed (directory-files p nil "AGENTS" t)))
         (r4 (prt-timed (with-temp-buffer (insert-file-contents (concat p "doc-0.md") nil 0 2000) (buffer-size)))))
     (push (format "Q5 TRAMP exists first=%s second=%s dir-files=%s(%S) read2k=%s(%S)"
                   (prt-ms1 (car r1)) (prt-ms1 (car r2)) (prt-ms1 (car r3)) (cdr r3) (prt-ms1 (car r4)) (cdr r4)) out))
   (let ((pr (prt-timed (let ((default-directory p)) (project-current nil p)))))
     (push (format "Q5 project-current remote: %s -> %S" (prt-ms1 (car pr)) (cdr pr)) out))
   (push (format "Q2 in-dir remote file/remote dir=%S ; local dir vs remote file=%S ; other host vs same path=%S"
                 (file-in-directory-p (concat p "subdir/x.md") p)
                 (file-in-directory-p (concat p "x.md") "/work/")
                 (file-in-directory-p "/ssh:otherhost:/work/project/x.md" p)) out)
   (push (format "Q2 file-local-name=%S host=%S abbreviate=%S" (file-local-name p) (file-remote-p p 'host) (abbreviate-file-name p)) out)
   (mapconcat #'identity (nreverse out) "\n")))
