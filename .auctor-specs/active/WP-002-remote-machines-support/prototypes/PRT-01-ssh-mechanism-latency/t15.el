;;; t15.el --- PRT-01 THROWAWAY: file-access latency per mechanism  -*- lexical-binding: t; -*-
(when (getenv "TWEAK") (setq create-lockfiles nil vc-handled-backends nil auto-save-default nil remote-file-name-inhibit-locks t remote-file-name-inhibit-auto-save-visited t))
;; Usage: VARIANT=tramp-ssh emacs -Q --batch -l t15.el
;; VARIANT: tramp-ssh | tramp-sshx | tramp-scp | tramp-ssh-sh | local-path:<DIR> (e.g. a gvfs mount)
(require 'tramp)
(setq tramp-shell-prompt-pattern
      "\\(?:^\\|\r\\)[^]#$%>\n]*#?[]#$%>] *\\(?:# [^\n]* \\)?\\(\e\\[[0-9;]*[a-zA-Z] *\\)*")
(setq tramp-verbose 1)
(let ((v (getenv "VARIANT")))
  (when (equal v "tramp-ssh-sh")
    (add-to-list 'tramp-connection-properties
                 (list (regexp-quote "/ssh:remote-host:") "remote-shell" "/bin/sh"))))
(defconst prt-root
  (let ((v (getenv "VARIANT")) (d "/work/project/"))
    (cond ((member v '("tramp-ssh" "tramp-ssh-sh")) (concat "/ssh:remote-host:" d))
          ((equal v "tramp-sshx") (concat "/sshx:remote-host:" d))
          ((equal v "tramp-scp") (concat "/scp:remote-host:" d))
          ((string-prefix-p "local-path:" v) (concat (substring v 11) d)))))
(defmacro prt-t (label &rest body)
  `(let ((t0 (float-time)) r)
     (condition-case e (setq r (progn ,@body)) (error (setq r (list 'ERR e))))
     (princ (format "%-28s %7.0f ms  %s\n" ,label (* 1000 (- (float-time) t0))
                    (if (and (consp r) (eq (car r) 'ERR)) r "")))))
(princ (format "== %s  %s\n" (getenv "VARIANT") prt-root))
(prt-t "connect (dir exists)" (file-directory-p prt-root))
(prt-t "directory-files" (directory-files prt-root))
(prt-t "read doc-0.md" (with-temp-buffer (insert-file-contents (concat prt-root "doc-0.md"))))
(prt-t "read doc-a.md" (with-temp-buffer (insert-file-contents (concat prt-root "doc-a.md"))))
(prt-t "read big.html 535KB" (with-temp-buffer (insert-file-contents (concat prt-root "big.html"))))
(prt-t "find-file-noselect AGENTS" (find-file-noselect (concat prt-root "doc-0.md")))
(prt-t "find-file-noselect bug_backlog" (find-file-noselect (concat prt-root "doc-b.md")))
(prt-t "file-exists x20 (uncached)"
       (let ((remote-file-name-inhibit-cache t))
         (dotimes (i 20) (file-exists-p (concat prt-root "nope" (number-to-string i))))))
(prt-t "dir-files-recursive subdir" (length (directory-files-recursively (concat prt-root "subdir/") "" )))
(prt-t "write small file (save)"
       (with-temp-buffer (insert "x") (write-region nil nil (concat prt-root "scratch/.prt01-probe") nil 'silent)))
(prt-t "delete probe" (delete-file (concat prt-root "scratch/.prt01-probe")))
