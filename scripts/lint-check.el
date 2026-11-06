;;; lint-check.el --- checkdoc + package-lint over every corral*.el -*- lexical-binding: t; -*-

;; Run from the repo root:
;;   emacs -Q --batch -L . -l scripts/lint-check.el
;;
;; Exits non-zero if checkdoc or package-lint reports anything.
;; checkdoc ships with Emacs.  package-lint comes from .lint-deps/,
;; installed by scripts/lint-bootstrap.el; when missing the run fails.

(require 'checkdoc)
(require 'package)
(setq package-user-dir (expand-file-name ".lint-deps/elpa"))
(add-to-list 'package-archives '("melpa" . "https://melpa.org/packages/") t)
(package-initialize)
(add-to-list 'load-path ".")

(defvar lint-check--failed nil)

(defun lint-check--checkdoc (file)
  "Run checkdoc on FILE and report any diagnostics."
  (let ((checkdoc-diagnostic-buffer "*lint-check checkdoc*"))
    (when (get-buffer checkdoc-diagnostic-buffer)
      (kill-buffer checkdoc-diagnostic-buffer))
    (with-current-buffer (find-file-noselect file)
      (checkdoc-current-buffer t))
    (when-let* ((buf (get-buffer checkdoc-diagnostic-buffer))
                (text (with-current-buffer buf
                        (string-trim
                         (replace-regexp-in-string
                          "^\\*\\*\\* .*checkdoc-current-buffer$" ""
                          (buffer-string))
                         "[ \t\n\r\f]+" "[ \t\n\r\f]+"))))
      (unless (string-empty-p text)
        (setq lint-check--failed t)
        (message "checkdoc: %s\n%s" file text)))))

(defun lint-check--package-lint (file)
  "Run package-lint on FILE and report any diagnostics."
  (defvar package-lint-main-file)
  (declare-function package-lint-buffer "package-lint")
  (let ((package-lint-main-file "corral.el"))
    (with-current-buffer (find-file-noselect file)
      (dolist (d (package-lint-buffer))
        (setq lint-check--failed t)
        (message "package-lint: %s:%d:%d: %s: %s"
                 file (nth 0 d) (nth 1 d) (nth 2 d) (nth 3 d))))))

(let ((files (directory-files "." nil "\\`corral.*\\.el\\'"))
      (have-package-lint (require 'package-lint nil t)))
  (unless have-package-lint
    (setq lint-check--failed t)
    (message "lint-check: package-lint missing, run scripts/lint-bootstrap.el"))
  (dolist (f files)
    (lint-check--checkdoc f)
    (when have-package-lint
      (lint-check--package-lint f))))

(if lint-check--failed
    (kill-emacs 1)
  (message "lint-check: clean"))
;;; lint-check.el ends here
