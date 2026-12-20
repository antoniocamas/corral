;;; corral-owner-tests.el --- ERT tests for corral-owner.el -*- lexical-binding: t; -*-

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

;; Covers default ownership (deepest session, ties, symlinks),
;; assignments (levels, most specific wins, remembered, cancel), the
;; assignments list, and the end of assignments when a session closes.
;; Sessions are fake: plists on temp buffers whose `default-directory'
;; is a directory of a temp tree, in a private registry.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'corral-comments)
(require 'corral-owner)
(require 'corral-send)
(require 'corral-harness)

(defvar corral-owner-test--root nil "Real path of the temp tree, with slash.")

(defmacro corral-owner-test--with-tree (&rest body)
  "Run BODY with a temp tree, an empty registry and no assignments.
`mk' (ID DIR) starts a fake session in DIR, relative to the tree."
  (declare (indent 0))
  `(let* ((corral-owner-test--root
           (file-name-as-directory
            (file-truename (make-temp-file "corral-own" t))))
          (corral--sessions (make-hash-table :test 'equal))
          (corral-owner--assignments nil)
          (bufs nil))
     (unwind-protect
         (cl-flet ((mk (id dir)
                     (let ((b (generate-new-buffer id))
                           (d (expand-file-name dir corral-owner-test--root)))
                       (make-directory d t)
                       (with-current-buffer b (setq default-directory
                                                    (file-name-as-directory d)))
                       (push b bufs)
                       (puthash id (list :buffer b :state 'idle :harness 'claude
                                         :updated-at (current-time))
                                corral--sessions)
                       id))
                   (f (rel) (expand-file-name rel corral-owner-test--root)))
           ,@body)
       (mapc #'kill-buffer (cl-remove-if-not #'buffer-live-p bufs))
       (delete-directory corral-owner-test--root t))))

(defun corral-owner-test--close (id)
  "Close session ID: leave the registry, then prune."
  (remhash id corral--sessions)
  (corral-owner--prune))

;;; Default ownership

(ert-deftest corral-owner-test-deepest-session-wins ()
  (corral-owner-test--with-tree
    (mk "A" "") (mk "B" "trading")
    (should (equal (corral-owner-default (f "trading/plan.md")) '(owned . "B")))
    (should (equal (corral-owner-default (f "notes/todo.md")) '(owned . "A")))
    (should (equal (corral-owner-default (f "trading/docs/adr/ADR-4.md"))
                   '(owned . "B")))))

(ert-deftest corral-owner-test-symlinked-path ()
  (corral-owner-test--with-tree
    (mk "B" "trading/agentic-resources")
    (make-directory (f "agenticAI") t)
    (make-symbolic-link (f "trading/agentic-resources")
                        (f "agenticAI/agentic-resources"))
    (should (equal (corral-owner-default
                    (f "agenticAI/agentic-resources/rules.md"))
                   '(owned . "B")))
    (should (equal (corral-owner-default
                    (f "trading/agentic-resources/rules.md"))
                   '(owned . "B")))))

(ert-deftest corral-owner-test-session-started-through-symlink ()
  (corral-owner-test--with-tree
    (make-directory (f "real") t)
    (make-symbolic-link (f "real") (f "link"))
    (mk "S" "link")
    (should (equal (corral-owner-default (f "real/x.md")) '(owned . "S")))))

(ert-deftest corral-owner-test-file-under-no-session ()
  (corral-owner-test--with-tree
    (mk "A" "trading")
    (should (equal (corral-owner-default (f "review/draft.md")) '(none)))
    (should (equal (corral-owner-default "/nonexistent-zz/x/draft.md") '(none)))))

(ert-deftest corral-owner-test-session-set-read-at-call-time ()
  (corral-owner-test--with-tree
    (mk "A" "")
    (should (equal (corral-owner-default (f "trading/plan.md")) '(owned . "A")))
    (mk "B" "trading")
    (should (equal (corral-owner-default (f "trading/plan.md")) '(owned . "B")))))

(ert-deftest corral-owner-test-tie-owns-nothing ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (let ((r (corral-owner-default (f "trading/plan.md"))))
      (should (eq (car r) 'tied))
      (should (equal (sort (copy-sequence (cdr r)) #'string<)
                     '("trading" "trading2"))))))

(ert-deftest corral-owner-test-deeper-single-beats-tie ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading") (mk "C" "trading/docs")
    (should (equal (corral-owner-default (f "trading/docs/adr/ADR-4.md"))
                   '(owned . "C")))))

(ert-deftest corral-owner-test-tie-does-not-fall-to-shallower ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading") (mk "A" "")
    (should (eq (car (corral-owner-default (f "trading/plan.md"))) 'tied))
    (should (equal (corral-owner-default (f "notes/todo.md")) '(owned . "A")))))

(ert-deftest corral-owner-test-tie-ends-when-one-closes ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (remhash "trading2" corral--sessions)
    (should (equal (corral-owner-default (f "trading/plan.md"))
                   '(owned . "trading")))))

;;; Assignments

(defmacro corral-owner-test--picks (levels sessions &rest body)
  "Run BODY with `completing-read' answering LEVELS then SESSIONS.
Each is a list of answers used in turn by the level and session prompts."
  (declare (indent 2))
  `(let ((lv ,levels) (ss ,sessions))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt &rest _)
                  (if (string-match-p "level" prompt) (pop lv) (pop ss)))))
       ,@body)))

(ert-deftest corral-owner-test-levels ()
  (corral-owner-test--with-tree
    (let ((levels (corral-owner--levels (f "trading/wp-012/plan.md"))))
      (should (equal (car levels) (f "trading/wp-012/plan.md")))
      (should (equal (cadr levels) (f "trading/wp-012/")))
      (should (equal (caddr levels) (f "trading/")))
      (should (equal (car (last levels)) "/")))))

(ert-deftest corral-owner-test-offer-lists-levels-then-sessions ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (let (offered)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt coll &rest _)
                   (push (cons prompt coll) offered)
                   (if (string-match-p "level" prompt)
                       (abbreviate-file-name (f "trading/wp-012/"))
                     "trading2"))))
        (should (equal (corral-owner-ensure (f "trading/wp-012/plan.md"))
                       "trading2")))
      (let ((lv (mapcar #'car (cdr (cadr offered))))
            (se (cdr (car offered))))
        (should (equal (car lv) (abbreviate-file-name
                                 (f "trading/wp-012/plan.md"))))
        (should (= (length lv) (length (corral-owner--levels
                                        (f "trading/wp-012/plan.md")))))
        (should (equal (sort (copy-sequence se) #'string<)
                       '("trading" "trading2")))))))

(ert-deftest corral-owner-test-assign-folder-and-remembered ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner-test--picks (list (abbreviate-file-name (f "trading/wp-012/")))
        (list "trading2")
      (should (equal (corral-owner-ensure (f "trading/wp-012/plan.md"))
                     "trading2")))
    (should (equal (corral-owner-of-file (f "trading/wp-012/design.md"))
                   '(owned . "trading2")))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (&rest _) (error "Asked again"))))
      (should (equal (corral-owner-ensure (f "trading/wp-012/design.md"))
                     "trading2")))))

(ert-deftest corral-owner-test-assign-one-file-only ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner-test--picks
        (list (abbreviate-file-name (f "trading/wp-012/plan.md")))
        (list "trading")
      (corral-owner-ensure (f "trading/wp-012/plan.md")))
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading")))
    (should (eq (car (corral-owner-of-file (f "trading/wp-012/design.md")))
                'tied))))

(ert-deftest corral-owner-test-most-specific-wins ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner--assign (f "trading/") "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (corral-owner--assign (f "trading/wp-012/notes.md") "trading")
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading2")))
    (should (equal (corral-owner-of-file (f "trading/wp-012/notes.md"))
                   '(owned . "trading")))
    (should (equal (corral-owner-of-file (f "trading/wp-013/plan.md"))
                   '(owned . "trading")))))

(ert-deftest corral-owner-test-assignment-beats-default ()
  (corral-owner-test--with-tree
    (mk "A" "") (mk "B" "trading")
    (corral-owner--assign (f "trading/wp-012/") "A")
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "A")))
    (should (equal (corral-owner-of-file (f "trading/other.md"))
                   '(owned . "B")))))

(ert-deftest corral-owner-test-outside-every-directory ()
  (corral-owner-test--with-tree
    (mk "trading" "trading")
    (let (levels)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt coll &rest _)
                   (if (string-match-p "level" prompt)
                       (progn (setq levels (mapcar #'car coll))
                              (abbreviate-file-name (f "review/")))
                     "trading"))))
        (should (equal (corral-owner-ensure (f "review/draft.md")) "trading")))
      (should (equal (car (last levels)) "/"))
      (should (equal (corral-owner-of-file (f "review/other.md"))
                     '(owned . "trading"))))))

(ert-deftest corral-owner-test-assign-ahead-of-send ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (let ((buf (generate-new-buffer "plan")))
      (unwind-protect
          (with-current-buffer buf
            (setq buffer-file-name (f "trading/wp-012/plan.md"))
            (corral-owner-test--picks
                (list (abbreviate-file-name (f "trading/wp-012/")))
                (list "trading2")
              (should (equal (corral-comment-assign-owner) "trading2")))
            (should (equal corral-owner--assignments
                           (list (cons (f "trading/wp-012/") "trading2")))))
        (set-buffer-modified-p nil)
        (setq buffer-file-name nil)
        (kill-buffer buf)))))

(ert-deftest corral-owner-test-assign-needs-file-buffer ()
  (with-temp-buffer
    (should-error (corral-comment-assign-owner) :type 'user-error)))

(ert-deftest corral-owner-test-cancel-stores-nothing ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner-test--picks (list nil) nil
      (should-not (corral-owner-ensure (f "trading/plan.md"))))
    (corral-owner-test--picks
        (list (abbreviate-file-name (f "trading/"))) (list nil)
      (should-not (corral-owner-ensure (f "trading/plan.md"))))
    (corral-owner-test--picks
        (list (abbreviate-file-name (f "trading/"))) (list "")
      (should-not (corral-owner-ensure (f "trading/plan.md"))))
    (should-not corral-owner--assignments)))

(ert-deftest corral-owner-test-assignment-to-dead-session-is-ignored ()
  (corral-owner-test--with-tree
    (mk "A" "")
    (corral-owner--assign (f "x/") "ghost")
    (should (equal (corral-owner-of-file (f "x/y.md")) '(owned . "A")))))

;;; List, change, remove

(ert-deftest corral-owner-test-list-rows ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (corral-owner--assign (f "trading/docs/ADR-4.md") "trading")
    (save-window-excursion
      (corral-comment-list-assignments)
      (with-current-buffer "*corral-assignments*"
        (should (= (length tabulated-list-entries) 2))
        (let ((rows (mapcar (lambda (e) (cadr e)) tabulated-list-entries)))
          (should (equal (sort (mapcar (lambda (r) (aref r 3)) rows) #'string<)
                         '("file" "folder")))
          (should (member "trading2" (mapcar (lambda (r) (aref r 2)) rows)))))
      (kill-buffer "*corral-assignments*"))))

(ert-deftest corral-owner-test-list-none ()
  (corral-owner-test--with-tree
    (let (msg)
      (cl-letf (((symbol-function 'message)
                 (lambda (f &rest a) (setq msg (apply #'format f a)))))
        (corral-comment-list-assignments))
      (should (equal msg "No assignments"))
      (should-not (get-buffer "*corral-assignments*")))))

(ert-deftest corral-owner-test-change-assignment-moves-files ()
  (corral-owner-test--with-tree
    (mk "trading2" "trading") (mk "trading3" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (corral-owner--assign (f "trading/wp-012/") "trading3")
    (should (= (length corral-owner--assignments) 1))
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading3")))
    (should (gethash "trading2" corral--sessions))))

(ert-deftest corral-owner-test-remove-returns-default ()
  (corral-owner-test--with-tree
    (mk "A" "") (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "A")
    (setq corral-owner--assignments nil)
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading2")))))

(ert-deftest corral-owner-test-list-keys-change-and-remove ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading")
    (save-window-excursion
      (corral-comment-list-assignments)
      (with-current-buffer "*corral-assignments*"
        (goto-char (point-min))
        (should (save-excursion
                  (goto-char (point-max))
                  (search-backward "remove this assignment" nil t)))
        (should (eq (key-binding "e") 'corral-owner-change-at-point))
        (should (eq (key-binding "d") 'corral-owner-remove-at-point))
        (cl-letf (((symbol-function 'corral-owner--read-session)
                   (lambda (&rest _) "trading2")))
          (corral-owner-change-at-point))
        (should (equal (cdar corral-owner--assignments) "trading2"))
        (goto-char (point-min))
        (corral-owner-remove-at-point))
      (should-not corral-owner--assignments)
      (when (get-buffer "*corral-assignments*")
        (kill-buffer "*corral-assignments*")))))

(ert-deftest corral-owner-test-list-buttons-are-buttons ()
  (corral-owner-test--with-tree
    (mk "trading" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading")
    (save-window-excursion
      (corral-comment-list-assignments)
      (with-current-buffer "*corral-assignments*"
        (goto-char (point-min))
        (should (button-at (point)))
        (should (eq (key-binding [mouse-2] nil nil (point)) 'push-button))
        (goto-char (+ (point-min) 2))
        (push-button)
        (should-not corral-owner--assignments)))))

(ert-deftest corral-owner-test-label ()
  (corral-owner-test--with-tree
    (mk "A" "a") (mk "t1" "t") (mk "t2" "t")
    (should (equal (corral-owner--label (f "a/x.md")) "A"))
    (should (equal (corral-owner--label (f "t/x.md")) "tied"))
    (should (equal (corral-owner--label (f "zz/x.md")) "none"))
    (should (eq corral-comments-owner-function #'corral-owner--label))
    (should (eq (lookup-key corral-comments-map "o")
                #'corral-comment-assign-owner))
    (should (eq (lookup-key corral-comments-map "O")
                #'corral-comment-list-assignments))))

;;; Closing a session

(ert-deftest corral-owner-test-close-ends-assignment ()
  (corral-owner-test--with-tree
    (mk "trading" "trading") (mk "trading2" "trading3")
    (corral-owner--assign (f "trading3/wp-012/") "trading2")
    (corral-owner--assign (f "trading/wp-013/") "trading")
    (corral-owner-test--close "trading2")
    (should (equal corral-owner--assignments
                   (list (cons (f "trading/wp-013/") "trading"))))
    (should (equal (corral-owner-of-file (f "trading3/wp-012/plan.md"))
                   '(none)))))

(ert-deftest corral-owner-test-close-falls-back-to-default ()
  (corral-owner-test--with-tree
    (mk "S" "trading") (mk "trading2" "trading")
    (mk "T" "")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (corral-owner-test--close "trading2")
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "S")))))

(ert-deftest corral-owner-test-new-session-inherits-nothing ()
  (corral-owner-test--with-tree
    (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (corral-owner-test--close "trading2")
    (mk "trading2b" "trading")
    (should-not corral-owner--assignments)
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading2b")))))

(ert-deftest corral-owner-test-prune-runs-on-session-change-hook ()
  (corral-owner-test--with-tree
    (mk "trading2" "trading")
    (corral-owner--assign (f "trading/") "trading2")
    (should (memq #'corral-owner--prune
                  (default-value 'corral-session-change-hook)))
    (let ((corral-session-change-hook '(corral-owner--prune)))
      (remhash "trading2" corral--sessions)
      (run-hooks 'corral-session-change-hook))
    (should-not corral-owner--assignments)))

(ert-deftest corral-owner-test-rename-keeps-assignment ()
  (corral-owner-test--with-tree
    (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (let ((corral-session-change-hook '(corral-owner--prune)))
      (corral--rename-session "trading2" "renamed"))
    (should (equal corral-owner--assignments
                   (list (cons (f "trading/wp-012/") "trading2"))))
    (should (equal (corral-owner-of-file (f "trading/wp-012/plan.md"))
                   '(owned . "trading2")))
    (should (equal (corral-owner--label (f "trading/wp-012/plan.md"))
                   "*claude-renamed*"))))

(ert-deftest corral-owner-test-list-forgets-closed ()
  (corral-owner-test--with-tree
    (mk "trading2" "trading")
    (corral-owner--assign (f "trading/wp-012/") "trading2")
    (remhash "trading2" corral--sessions)
    (let (msg)
      (cl-letf (((symbol-function 'message)
                 (lambda (f &rest a) (setq msg (apply #'format f a)))))
        (corral-comment-list-assignments))
      (should (equal msg "No assignments")))))

(provide 'corral-owner-tests)
;;; Picker preference

(ert-deftest corral-owner-test-preferred-owned-file ()
  (corral-owner-test--with-tree
    (mk "A" "a")
    (with-temp-buffer
      (setq buffer-file-name (f "a/x.md"))
      (should (equal (corral-owner--preferred) "A")))
    (should (eq corral-attention-preferred-function
                #'corral-owner--preferred))))

(ert-deftest corral-owner-test-preferred-assigned-file ()
  (corral-owner-test--with-tree
    (mk "A" "a") (mk "B" "b")
    (corral-owner--assign (f "a/sub/") "B")
    (with-temp-buffer
      (setq buffer-file-name (f "a/sub/x.md"))
      (should (equal (corral-owner--preferred) "B")))))

(ert-deftest corral-owner-test-preferred-tied-unowned-and-non-file ()
  (corral-owner-test--with-tree
    (mk "t1" "t") (mk "t2" "t")
    (with-temp-buffer
      (setq buffer-file-name (f "t/x.md"))
      (should-not (corral-owner--preferred)))
    (with-temp-buffer
      (setq buffer-file-name (f "zz/x.md"))
      (should-not (corral-owner--preferred)))
    (with-temp-buffer
      (should-not (corral-owner--preferred)))))

;;; Machines

(defmacro corral-owner-test--with-machines (&rest body)
  "Run BODY with an empty registry and no assignments.
`on' (ID DIR &optional HOST USER) starts a fake session with stored
directory DIR, remote when HOST is given; it opens no connection."
  (declare (indent 0))
  `(let ((corral--sessions (make-hash-table :test 'equal))
         (corral-owner--assignments nil)
         (bufs nil))
     (unwind-protect
         (cl-flet ((on (id dir &optional host user)
                     (let ((b (generate-new-buffer id)))
                       (push b bufs)
                       (puthash id (append (list :buffer b :state 'idle
                                                 :harness 'claude
                                                 :updated-at (current-time)
                                                 :directory dir)
                                           (and host (list :host host))
                                           (and user (list :user user)))
                                corral--sessions)
                       id)))
           ,@body)
       (mapc #'kill-buffer (cl-remove-if-not #'buffer-live-p bufs)))))

(defun corral-owner-test--offered (path)
  "Return the session names the assign prompt offers for PATH, sorted."
  (let (offered)
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt coll &rest _) (setq offered coll) nil)))
      (corral-owner--read-session "Session: " path))
    (sort (copy-sequence offered) #'string<)))

(defmacro corral-owner-test--with-three (&rest body)
  "Run BODY with sessions R on remote-host, B on hostb and L local."
  (declare (indent 0))
  `(corral-owner-test--with-machines
     (on "R" "/ssh:remote-host:/home/me/proj/" "remote-host")
     (on "B" "/ssh:hostb:/home/me/" "hostb")
     (on "L" "/home/me/web/")
     ,@body))

(ert-deftest corral-owner-test-same-machine-ignores-method ()
  (should (corral--same-machine-p "/ssh:h:/a/" "/sshx:h:/b/c.md"))
  (should (corral--same-machine-p "/home/me/a" "/tmp/b"))
  (should (corral--same-machine-p "/ssh:me@h:/a/" "/sshx:me@h:/b"))
  (should-not (corral--same-machine-p "/ssh:h:/a/" "/ssh:me@h:/a/b"))
  (should-not (corral--same-machine-p "/ssh:h:/a/" "/ssh:g:/a/b"))
  (should-not (corral--same-machine-p "/ssh:h:/a/" "/a/b")))

(ert-deftest corral-owner-test-remote-file-own-host ()
  (corral-owner-test--with-three
    (should (equal (corral-owner-default
                    "/ssh:remote-host:/home/me/proj/docs/a.md")
                   '(owned . "R")))
    (should (equal (corral-owner-test--offered
                    "/ssh:remote-host:/home/me/proj/docs/a.md")
                   '("L" "R")))))

(ert-deftest corral-owner-test-remote-file-other-method ()
  (corral-owner-test--with-three
    (should (equal (corral-owner-default
                    "/sshx:remote-host:/home/me/proj/docs/a.md")
                   '(owned . "R")))
    (should (equal (corral-owner-test--offered
                    "/sshx:remote-host:/home/me/proj/docs/a.md")
                   '("L" "R")))))

(ert-deftest corral-owner-test-remote-file-other-user ()
  (corral-owner-test--with-three
    (should (equal (corral-owner-default
                    "/ssh:me@remote-host:/home/me/proj/a.md")
                   '(none)))
    (should (equal (corral-owner-test--offered
                    "/ssh:me@remote-host:/home/me/proj/a.md")
                   '("L")))))

(ert-deftest corral-owner-test-local-file-local-session ()
  (corral-owner-test--with-three
    (should (equal (corral-owner-default "/home/me/web/a.md") '(owned . "L")))
    (should (equal (corral-owner-test--offered "/home/me/web/a.md") '("L")))))

(ert-deftest corral-owner-test-remote-file-second-host ()
  (corral-owner-test--with-three
    (should (equal (corral-owner-default "/ssh:hostb:/home/me/c.md")
                   '(owned . "B")))
    (should (equal (corral-owner-test--offered "/ssh:hostb:/home/me/c.md")
                   '("B" "L")))))

(ert-deftest corral-owner-test-refuses-local-file-to-remote-session ()
  (corral-owner-test--with-machines
    (on "R" "/ssh:remote-host:/home/me/proj/" "remote-host")
    (should (equal (corral-owner-default "/home/me/web/a.md") '(none)))
    (let ((err (should-error (corral-owner-test--offered "/home/me/web/a.md")
                             :type 'user-error)))
      (should (equal (cadr err) "A remote session cannot read a local file")))))

(ert-deftest corral-owner-test-refuses-file-on-another-host ()
  (corral-owner-test--with-machines
    (on "R" "/ssh:remote-host:/home/me/proj/" "remote-host")
    (should (equal (corral-owner-default "/ssh:hostb:/home/me/c.md") '(none)))
    (let ((err (should-error
                (corral-owner-test--offered "/ssh:hostb:/home/me/c.md")
                :type 'user-error)))
      (should (equal (cadr err)
                     "A session on remote-host cannot read a file on hostb")))))

(ert-deftest corral-owner-test-change-offers-only-readers ()
  (corral-owner-test--with-three
    (let (offered)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt coll &rest _) (setq offered coll) "L"))
                ((symbol-function 'corral-comment-list-assignments) #'ignore))
        (corral-owner--change "/home/me/web/"))
      (should (equal offered '("L")))
      (should (equal corral-owner--assignments '(("/home/me/web/" . "L")))))))

(ert-deftest corral-owner-test-send-refused-keeps-comments ()
  "With no session able to read the file, sending refuses and keeps it."
  (dolist (case '(("/home/me/web/a.md"
                   "A remote session cannot read a local file")
                  ("/ssh:hostb:/home/me/c.md"
                   "A session on remote-host cannot read a file on hostb")))
    (corral-owner-test--with-machines
      (on "R" "/ssh:remote-host:/home/me/proj/" "remote-host")
      (let ((corral-comments--list nil)
            (buf (generate-new-buffer "unreadable")))
        (unwind-protect
            (with-current-buffer buf
              (insert "text\n")
              (set-buffer-modified-p nil)
              (setq buffer-file-name (car case))
              (let ((c (corral-comments--make 1 5 "n")))
                (cl-letf (((symbol-function 'corral-owner--read-level)
                           (lambda (file) file))
                          ((symbol-function 'corral-send--deliver)
                           (lambda (&rest _) (error "Must not deliver"))))
                  (let ((err (should-error (corral-comment-send)
                                           :type 'user-error)))
                    (should (equal (cadr err) (cadr case)))))
                (should (equal (corral-comments-all) (list c)))
                (should-not corral-owner--assignments)))
          (with-current-buffer buf
            (set-buffer-modified-p nil)
            (setq buffer-file-name nil))
          (kill-buffer buf))))))

;;; corral-owner-tests.el ends here
