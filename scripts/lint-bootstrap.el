;;; lint-bootstrap.el --- install package-lint into .lint-deps/ -*- lexical-binding: t; -*-

;; Run from the repo root:
;;   emacs -Q --batch -l scripts/lint-bootstrap.el
;;
;; Installs package-lint from MELPA into the gitignored, repo-local
;; .lint-deps/elpa.  Nothing is written to the user's own elpa dir.
;; Needs network access.  A no-op when already installed.

(require 'package)

(setq package-user-dir (expand-file-name ".lint-deps/elpa"))
(add-to-list 'package-archives '("melpa" . "https://melpa.org/packages/") t)
(package-initialize)

(unless (package-installed-p 'package-lint)
  (package-refresh-contents)
  (package-install 'package-lint))

(message "lint-bootstrap: package-lint %s"
         (if (package-installed-p 'package-lint) "ready" "MISSING"))
(unless (package-installed-p 'package-lint)
  (kill-emacs 1))
;;; lint-bootstrap.el ends here
