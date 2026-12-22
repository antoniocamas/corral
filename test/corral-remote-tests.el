;;; corral-remote-tests.el --- ERT tests for corral-remote.el -*- lexical-binding: t; -*-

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

;; Persistence-tool resolution, remote-shell quoting, template
;; expansion, persistent names, TRAMP target parsing and the typed ssh
;; lines.  TRAMP names are plain strings; no test opens a connection.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'tramp)

(let ((root (expand-file-name ".."
                              (file-name-directory
                               (or load-file-name buffer-file-name
                                   default-directory)))))
  (add-to-list 'load-path root))

(require 'corral-remote)

(defconst corral-remote-test--tmux
  (cdr (assoc "tmux" (eval (car (get 'corral-persist-tools 'standard-value)))))
  "The shipped tmux entry.")

(defmacro corral-remote-test--with-hosts (hosts &rest body)
  "Run BODY with `corral-remote-hosts' HOSTS and the shipped tools."
  (declare (indent 1))
  `(let ((corral-remote-hosts ,hosts)
         (corral-default-persist "tmux")
         (corral-persist-tools
          (list (cons "tmux" corral-remote-test--tmux)
                '("none")
                '("other" :launch "o %n %c" :attach "oa %n"
                  :exists "oe %n" :kill "ok %n"))))
     ,@body))

;;;; Resolution

(ert-deftest corral-remote-test-exact-key-beats-earlier-regexp ()
  (corral-remote-test--with-hosts '(("remote-.*" :persist "none")
                                    ("remote-host" :persist "other"))
    (should (equal (car (corral-remote-persist-for "remote-host")) "other"))
    (should-not (corral-remote-persist-for "remote-x"))))

(ert-deftest corral-remote-test-regexp-key-matches-whole-host ()
  (corral-remote-test--with-hosts '(("remote" :persist "none"))
    (should (equal (car (corral-remote-persist-for "remote-host")) "tmux"))
    (should-not (corral-remote-persist-for "remote"))))

(ert-deftest corral-remote-test-no-entry-gives-default ()
  (corral-remote-test--with-hosts nil
    (should (equal (corral-remote-persist-for "h")
                   (cons "tmux" corral-remote-test--tmux))))
  (corral-remote-test--with-hosts '(("h" :other 1))
    (should (equal (car (corral-remote-persist-for "h")) "tmux"))))

(ert-deftest corral-remote-test-none-gives-nil ()
  (corral-remote-test--with-hosts '(("h" :persist "none"))
    (should-not (corral-remote-persist-for "h")))
  (corral-remote-test--with-hosts nil
    (let ((corral-default-persist "none"))
      (should-not (corral-remote-persist-for "h")))))

(ert-deftest corral-remote-test-inline-plist-is-spec ()
  (let ((inline '(:launch "x %n %c" :attach "a" :exists "e" :kill "k")))
    (corral-remote-test--with-hosts `(("h" :persist ,inline))
      (should (equal (corral-remote-persist-for "h") (cons inline inline))))))

(ert-deftest corral-remote-test-unknown-name-signals ()
  (corral-remote-test--with-hosts '(("h" :persist "dtach"))
    (let ((err (should-error (corral-remote-persist-for "h")
                             :type 'user-error)))
      (should (string-match-p "dtach.*for h" (cadr err))))))

(ert-deftest corral-remote-test-half-entry-names-missing-key ()
  (dolist (missing '(:attach :exists :kill))
    (let ((plist (list :launch "l" :attach "a" :exists "e" :kill "k")))
      (cl-remf plist missing)
      (corral-remote-test--with-hosts `(("h" :persist ,plist))
        (let ((err (should-error (corral-remote-persist-for "h")
                                 :type 'user-error)))
          (should (string-search (symbol-name missing) (cadr err))))))))

;;;; Quoting and expansion

(ert-deftest corral-remote-test-quote-safe-words-unchanged ()
  (dolist (w '("kiro-cli" "/home/me/proj" "me@host" "a=b,c:d+e%f_g.h"))
    (should (equal (corral-remote-quote w) w))))

(ert-deftest corral-remote-test-quote-specials ()
  (should (equal (corral-remote-quote "my proj") "'my proj'"))
  (should (equal (corral-remote-quote "it's") "'it'\\''s'"))
  (should (equal (corral-remote-quote "$HOME") "'$HOME'"))
  (should (equal (corral-remote-quote "a;b") "'a;b'"))
  (should (equal (corral-remote-quote "*") "'*'"))
  (should (equal (corral-remote-quote "") "''")))

(ert-deftest corral-remote-test-quote-newline-signals ()
  (should-error (corral-remote-quote "a\nb") :type 'user-error))

(ert-deftest corral-remote-test-expand ()
  (should (equal (corral-remote-expand "a %n b %c %%" "N" "kiro-cli chat")
                 "a N b 'kiro-cli chat' %"))
  (should (equal (corral-remote-expand "t %c" "N" "claude --flag 'it''s'")
                 "t 'claude --flag '\\''it'\\'''\\''s'\\'''")))

;;;; Names

(ert-deftest corral-remote-test-new-name-shape ()
  (should (string-match-p "\\`corral-proj-[0-9a-f]\\{6\\}\\'"
                          (corral-remote-new-name "proj")))
  (let ((name (corral-remote-new-name "a.b:c d")))
    (should (string-match-p "\\`corral-a-b-c-d-[0-9a-f]\\{6\\}\\'" name))
    (should-not (string-match-p "[.:]" name)))
  (should (string-match-p
           (format "\\`corral-%s-[0-9a-f]\\{6\\}\\'" (make-string 24 ?x))
           (corral-remote-new-name (make-string 40 ?x))))
  (should-not (equal (corral-remote-new-name "p") (corral-remote-new-name "p"))))

;;;; Target and typed lines

(defconst corral-remote-test--tmux-tail
  " \\; set-option prefix None \\; set-option status off \\; set-option mouse off \\; set-option set-titles on \\; set-option set-titles-string '\\''#{pane_title}'\\'' \\; set-option -s focus-events on \\; bind-key -n S-PPage copy-mode -eu'"
  "End of a typed tmux launch line.")

(ert-deftest corral-remote-test-target-parses ()
  (should-not (corral-remote-target "/home/me/proj"))
  (should (equal (corral-remote-target "/ssh:me@remote-host:/home/me/proj")
                 '(:host "remote-host" :user "me"
                   :directory "/ssh:me@remote-host:/home/me/proj/"
                   :localname "/home/me/proj")))
  (should (equal (plist-get (corral-remote-target "/ssh:h:/") :localname) "/"))
  (should (equal (plist-get (corral-remote-target "/sshx:h:~/") :localname)
                 "~")))

(ert-deftest corral-remote-test-target-refusals ()
  (dolist (dir '("/ssh:a|ssh:b:/x" "/ssh:hostb#2222:/x" "/sudo::/x"))
    (should-error (corral-remote-target dir) :type 'user-error)))

(ert-deftest corral-remote-test-command-rows ()
  (cl-flet ((line (dir cmd &optional persist name)
              (corral-remote-command (corral-remote-target dir) cmd persist name)))
    (should (equal (line "/ssh:remote-host:/home/me/proj" "kiro-cli chat")
                   "ssh -t remote-host 'cd /home/me/proj && kiro-cli chat'"))
    (should (equal (line "/ssh:remote-host:/home/me/my proj" "kiro-cli chat")
                   "ssh -t remote-host 'cd '\\''/home/me/my proj'\\'' && kiro-cli chat'"))
    (should (equal (line "/ssh:hostb:/home/me/proj" "/opt/kiro/bin/kiro-cli chat")
                   "ssh -t hostb 'cd /home/me/proj && /opt/kiro/bin/kiro-cli chat'"))
    (should (equal (line "/ssh:remote-host:~/proj" "kiro-cli chat")
                   "ssh -t remote-host 'cd ~/proj && kiro-cli chat'"))
    (should (equal (line "/ssh:me@remote-host:/home/me/proj" "kiro-cli chat"
                         corral-remote-test--tmux "corral-proj-3f9a1c")
                   (concat "ssh -t me@remote-host 'cd /home/me/proj && tmux -L corral -f /dev/null start-server \\; set-option -g history-limit 50000 \\; new-session -A -s corral-proj-3f9a1c '\\''kiro-cli chat'\\''"
                           corral-remote-test--tmux-tail)))))

(ert-deftest corral-remote-test-command-matches-prototype-line ()
  "The shipped tmux entry types the line run on a tcsh host."
  (should (equal (corral-remote-command
                  (corral-remote-target "/ssh:tcsh-host:/tmp/corral prt04")
                  "kiro-cli chat" corral-remote-test--tmux "corral-t3-00000b")
                 (concat "ssh -t tcsh-host 'cd '\\''/tmp/corral prt04'\\'' && tmux -L corral -f /dev/null start-server \\; set-option -g history-limit 50000 \\; new-session -A -s corral-t3-00000b '\\''kiro-cli chat'\\''"
                         corral-remote-test--tmux-tail))))

(ert-deftest corral-remote-test-tilde-forms ()
  (should (equal (corral-remote--cd-word "~") "~"))
  (should (equal (corral-remote--cd-word "~/my proj") "~/'my proj'"))
  (should (equal (corral-remote--cd-word "~bob/x") "~bob/x")))

(ert-deftest corral-remote-test-tilde-opens-no-connection ()
  (let ((before (process-list))
        (native-comp-enable-subr-trampolines nil)
        (guard (lambda (name &rest _)
                 (when (and (stringp name) (file-remote-p name))
                   (error "Expanded %s" name)))))
    (advice-add 'expand-file-name :before guard)
    (unwind-protect
        (should (equal (corral-remote-command
                        (corral-remote-target "/ssh:no-such-host-x.invalid:~/proj")
                        "agy" nil nil)
                       "ssh -t no-such-host-x.invalid 'cd ~/proj && agy'"))
      (advice-remove 'expand-file-name guard))
    (should (equal (process-list) before))))

(ert-deftest corral-remote-test-attach-line ()
  (should (equal (corral-remote-attach-command
                  '(:host "tcsh-host") corral-remote-test--tmux "corral-t3-00000b")
                 "ssh -t tcsh-host 'tmux -L corral attach-session -t corral-t3-00000b'"))
  (should (equal (corral-remote-attach-command
                  '(:host "h" :user "me") corral-remote-test--tmux "n")
                 "ssh -t me@h 'tmux -L corral attach-session -t n'")))

(provide 'corral-remote-tests)
;;; corral-remote-tests.el ends here
