;;; corral-comments-tests.el --- ERT tests for corral-comments.el -*- lexical-binding: t; -*-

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

;; Covers adding, editing, deleting, listing and jumping comments, the
;; refusal outside file buffers, and following the text after the file
;; changes on disk.  Files are temporary and opened with
;; `find-file-noselect'; no window is needed.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'shell)
(require 'dired)
(require 'corral-comments)

(defvar corral-comments-test--files nil)

(defun corral-comments-test--file (name content)
  "Write CONTENT to a temp file called NAME and return it opened."
  (let* ((dir (make-temp-file "corral-cmt" t))
         (file (expand-file-name name dir)))
    (write-region content nil file nil 'silent)
    (push dir corral-comments-test--files)
    (let ((create-lockfiles nil))
      (find-file-noselect file))))

(defmacro corral-comments-test--with-clean (&rest body)
  "Run BODY with the mode on, an empty list and temp files cleaned up."
  (declare (indent 0))
  `(let ((corral-comments--list nil)
         (corral-comments-test--files nil)
         (kill-buffer-query-functions nil))
     (corral-comments-mode 1)
     (unwind-protect (progn ,@body)
       (corral-comments-mode -1)
       (dolist (b (buffer-list))
         (when (and (buffer-file-name b)
                    (member (file-name-directory (buffer-file-name b))
                            (mapcar #'file-name-as-directory
                                    corral-comments-test--files)))
           (with-current-buffer b (set-buffer-modified-p nil))
           (kill-buffer b)))
       (dolist (d corral-comments-test--files)
         (delete-directory d t)))))

(defun corral-comments-test--lines (n)
  "Return N lines \"line 1\" to \"line N\"."
  (mapconcat (lambda (i) (format "line %d" i)) (number-sequence 1 n) "\n"))

(defun corral-comments-test--goto-line (n)
  "Move point to the start of line N."
  (goto-char (point-min))
  (forward-line (1- n)))

(defun corral-comments-test--select (beg end)
  "Activate a region from BEG to END."
  (setq transient-mark-mode t)
  (goto-char beg)
  (push-mark end t t)
  (activate-mark))

(defun corral-comments-test--add-line (buf line text)
  "Add a comment with TEXT on LINE of BUF; return it."
  (with-current-buffer buf
    (corral-comments-test--goto-line line)
    (corral-comment-add text)))

(defun corral-comments-test--rewrite (buf content)
  "Write CONTENT to the file of BUF and revert BUF."
  (with-current-buffer buf
    (write-region content nil buffer-file-name nil 'silent)
    (revert-buffer t t t)))

(ert-deftest corral-comments-test-add-line-and-region ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file "plan.txt" "retry three times\nsecond"))
           (c1 (progn (with-current-buffer buf
                        (corral-comments-test--select 1 12)
                        (corral-comment-add "why three?"))))
           (c2 (corral-comments-test--add-line buf 2 "split this")))
      (should (equal (corral-comment-quote c1) "retry three"))
      (should (= (corral-comments--number c1) 1))
      (should (= (corral-comments--number c2) 2))
      (should (equal (corral-comment-quote c2) "second"))
      (should (overlay-get (corral-comment-overlay c1) 'after-string))
      (with-current-buffer buf
        (should (equal (buffer-string) "retry three times\nsecond"))
        (should-not (buffer-modified-p))))))

(ert-deftest corral-comments-test-empty-text-creates-nothing ()
  (corral-comments-test--with-clean
    (let ((buf (corral-comments-test--file "a.txt" "one\ntwo")))
      (should-not (corral-comments-test--add-line buf 1 ""))
      (should-not (corral-comments-test--add-line buf 1 "   "))
      (should-not (corral-comments-all)))))

(ert-deftest corral-comments-test-numbering-global-and-gap-closing ()
  (corral-comments-test--with-clean
    (let* ((a (corral-comments-test--file "a.txt" (corral-comments-test--lines 6)))
           (b (corral-comments-test--file "b.txt" (corral-comments-test--lines 6)))
           (c1 (corral-comments-test--add-line a 1 "one"))
           (c2 (corral-comments-test--add-line a 2 "two"))
           (c3 (corral-comments-test--add-line b 1 "three")))
      (should (equal (mapcar #'corral-comments--number (list c1 c2 c3)) '(1 2 3)))
      (corral-comments-remove c2)
      (should (= (corral-comments--number c3) 2))
      (let ((c4 (corral-comments-test--add-line b 3 "four")))
        (should (= (corral-comments--number c4) 3))))))

(ert-deftest corral-comments-test-kill-buffer-drops-comments ()
  (corral-comments-test--with-clean
    (let* ((a (corral-comments-test--file "a.txt" "x\ny"))
           (b (corral-comments-test--file "b.txt" "x\ny")))
      (corral-comments-test--add-line a 1 "in a")
      (corral-comments-test--add-line a 2 "in a too")
      (let ((cb (corral-comments-test--add-line b 1 "in b")))
        (kill-buffer a)
        (should (equal (corral-comments-all) (list cb)))
        (should (= (corral-comments--number cb) 1))))))

(ert-deftest corral-comments-test-edit-prefills-and-replaces ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file "a.txt" "x\ny"))
           (c (corral-comments-test--add-line buf 1 "why three?"))
           seen)
      (with-current-buffer buf
        (corral-comments-test--goto-line 1)
        (cl-letf (((symbol-function 'read-string)
                   (lambda (_p &optional initial &rest _)
                     (setq seen initial) "why three, not five?")))
          (corral-comment-edit))
        (should (equal seen "why three?"))
        (should (equal (corral-comment-text c) "why three, not five?"))
        (should (= (corral-comments--number c) 1))))))

(ert-deftest corral-comments-test-edit-empty-deletes ()
  (corral-comments-test--with-clean
    (let ((buf (corral-comments-test--file "a.txt" "x\ny")))
      (corral-comments-test--add-line buf 1 "gone")
      (with-current-buffer buf
        (corral-comments-test--goto-line 1)
        (corral-comment-edit nil ""))
      (should-not (corral-comments-all)))))

(ert-deftest corral-comments-test-no-comment-at-point ()
  (corral-comments-test--with-clean
    (let ((buf (corral-comments-test--file "a.txt" "x\ny\nz")))
      (corral-comments-test--add-line buf 1 "here")
      (with-current-buffer buf
        (corral-comments-test--goto-line 3)
        (should-error (corral-comment-edit nil "new") :type 'user-error)
        (should-error (corral-comment-delete) :type 'user-error))
      (should (= (length (corral-comments-all)) 1)))))

(ert-deftest corral-comments-test-delete-at-point-leaves-file ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file "a.txt" "x\ny\nz"))
           (_c1 (corral-comments-test--add-line buf 1 "1"))
           (c2 (corral-comments-test--add-line buf 2 "2"))
           (c3 (corral-comments-test--add-line buf 3 "3")))
      (with-current-buffer buf
        (corral-comments-test--goto-line 2)
        (corral-comment-delete)
        (should (equal (buffer-string) "x\ny\nz")))
      (should-not (memq c2 (corral-comments-all)))
      (should-not (overlay-buffer (corral-comment-overlay c2)))
      (should (= (corral-comments--number c3) 2)))))

(ert-deftest corral-comments-test-overlap-and-shared-line ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file "a.txt" "retry predicate here"))
           (c1 (corral-comments-test--add-line buf 1 "line"))
           (c2 (with-current-buffer buf
                 (corral-comments-test--select 7 16)
                 (corral-comment-add "which predicate?"))))
      (should (= (corral-comments--number c2) 2))
      (should (equal (corral-comment-quote c2) "predicate"))
      (with-current-buffer buf
        (corral-comments-test--goto-line 1)
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (_p cands &rest _) (car (nth 1 cands)))))
          (should (eq (corral-comments--at-point) c2))))
      (should (memq c1 (corral-comments-all))))))

(ert-deftest corral-comments-test-works-in-any-mode ()
  (corral-comments-test--with-clean
    (define-derived-mode corral-comments-test-xyz-mode fundamental-mode "Xyz")
    (dolist (spec '((text-mode "notes.txt") (python-mode "scheduler.py")
                    (emacs-lisp-mode "corral.el") (c-mode "main.c")
                    (js-json-mode "config.json") (fundamental-mode "plan.md")
                    (corral-comments-test-xyz-mode "rules.xyz")))
      (when (fboundp (car spec))
        (let ((buf (corral-comments-test--file (cadr spec) "a\nb\nunclear\nd")))
          (with-current-buffer buf (funcall (car spec)))
          (let ((c (corral-comments-test--add-line buf 3 "unclear")))
            (should c)
            (should (equal (corral-comment-quote c) "unclear"))
            (with-current-buffer buf
              (should (equal (buffer-string) "a\nb\nunclear\nd"))
              (should-not (buffer-modified-p)))))))))

(ert-deftest corral-comments-test-refused-outside-file-buffers ()
  (corral-comments-test--with-clean
    (dolist (mk (list (lambda () (get-buffer-create "*scratch*"))
                      (lambda () (with-current-buffer
                                     (generate-new-buffer "*sh*")
                                   (shell-mode) (current-buffer)))
                      (lambda () (with-current-buffer
                                     (generate-new-buffer "*vterm*")
                                   (current-buffer)))
                      (lambda () (dired temporary-file-directory))))
      (let ((b (funcall mk)))
        (with-current-buffer b
          (should-error (corral-comment-add "no") :type 'user-error)
          (should-error (corral-comment-next) :type 'user-error))
        (unless (equal (buffer-name b) "*scratch*") (kill-buffer b))))
    (should-not (corral-comments-all))))

(ert-deftest corral-comments-test-next-previous ()
  (corral-comments-test--with-clean
    (let ((buf (corral-comments-test--file "a.txt" (corral-comments-test--lines 30))))
      (dolist (l '(4 12 30)) (corral-comments-test--add-line buf l "c"))
      (with-current-buffer buf
        (corral-comments-test--goto-line 5)
        (corral-comment-next)
        (should (= (line-number-at-pos) 12))
        (corral-comment-previous)
        (should (= (line-number-at-pos) 4))
        (corral-comment-next) (corral-comment-next)
        (should (= (line-number-at-pos) 30))
        (should-error (corral-comment-next) :type 'user-error)
        (should (= (line-number-at-pos) 30))
        (corral-comments-test--goto-line 2)
        (should-error (corral-comment-previous) :type 'user-error)))))

(ert-deftest corral-comments-test-list-rows-and-jump ()
  (corral-comments-test--with-clean
    (let* ((a (corral-comments-test--file "a.txt" "x\ny"))
           (b (corral-comments-test--file "b.txt" "x\ny"))
           (corral-comments-owner-function (lambda (f) (concat "own-" (file-name-nondirectory f)))))
      (corral-comments-test--add-line a 1 "first")
      (corral-comments-test--add-line a 2 "second")
      (let ((c3 (corral-comments-test--add-line b 2 "third")))
        (save-window-excursion
          (corral-comment-list)
          (with-current-buffer "*corral-comments*"
            (should (= (length tabulated-list-entries) 3))
            (let ((row (cadr (nth 2 tabulated-list-entries))))
              (should (equal (aref row 2) "b.txt"))
              (should (equal (aref row 3) "2"))
              (should (equal (aref row 4) "own-b.txt"))
              (should (string-match-p "third" (aref row 5))))
            (goto-char (point-min))
            (while (not (eq (tabulated-list-get-id) c3)) (forward-line 1))
            (corral-comments-list-jump)
            (should (eq (current-buffer) b))
            (should (= (line-number-at-pos) 2))))
        (kill-buffer "*corral-comments*")))))

(ert-deftest corral-comments-test-list-legend-and-row-keys ()
  (corral-comments-test--with-clean
    (let ((a (corral-comments-test--file "a.txt" "x\ny")))
      (corral-comments-test--add-line a 1 "first")
      (save-window-excursion
        (corral-comment-list)
        (with-current-buffer "*corral-comments*"
          (should (save-excursion (goto-char (point-max))
                                  (search-backward "delete the comment" nil t)))
          (should (eq (key-binding "d") 'corral-comments-list-delete))
          (goto-char (point-min))
          (corral-comments-list-delete)
          (should-not (corral-comments-all)))
        (kill-buffer "*corral-comments*")))))

(ert-deftest corral-comments-test-list-buttons-are-buttons ()
  (corral-comments-test--with-clean
    (let ((a (corral-comments-test--file "a.txt" "x\ny")))
      (corral-comments-test--add-line a 1 "first")
      (save-window-excursion
        (corral-comment-list)
        (with-current-buffer "*corral-comments*"
          (goto-char (point-min))
          (search-forward "✕")
          (backward-char)
          (should (button-at (point)))
          (should (eq (key-binding [mouse-2] nil nil (point)) 'push-button))
          (push-button)
          (should-not (corral-comments-all)))
        (when (get-buffer "*corral-comments*")
          (kill-buffer "*corral-comments*"))))))

(ert-deftest corral-comments-test-commands-have-docstrings ()
  (dolist (f '(corral-comment-add corral-comment-edit corral-comment-delete
               corral-comment-next corral-comment-previous corral-comment-list
               corral-comment-reanchor corral-comment-next-stale))
    (should (commandp f))
    (should (string-match-p "\\." (documentation f)))
    (should (eq (lookup-key corral-comments-map
                            (kbd (pcase f ('corral-comment-add "a")
                                   ('corral-comment-edit "e")
                                   ('corral-comment-delete "d")
                                   ('corral-comment-next "n")
                                   ('corral-comment-previous "p")
                                   ('corral-comment-list "l")
                                   ('corral-comment-reanchor "r")
                                   (_ "S"))))
                f))))

(ert-deftest corral-comments-test-mode-binds-no-key-and-documents-map ()
  (should (string-match-p "corral-comment-add"
                          (documentation 'corral-comments-mode))))

;;; Anchoring

(defun corral-comments-test--doc (&rest lines)
  "Join LINES with newlines."
  (mapconcat #'identity lines "\n"))

(ert-deftest corral-comments-test-anchor-insert-above ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "retry three times" "z")))
           (c (corral-comments-test--add-line buf 2 "why")))
      (corral-comments-test--rewrite
       buf (corral-comments-test--doc "n1" "n2" "n3" "n4" "a" "retry three times" "z"))
      (should-not (corral-comment-stale c))
      (should (equal (corral-comments--text-of (corral-comment-overlay c))
                     "retry three times"))
      (should (= (corral-comment-line c) 6))
      (should (= (corral-comments--number c) 1))
      (should (equal (corral-comment-text c) "why")))))

(ert-deftest corral-comments-test-anchor-moved-paragraph ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "retry three times" "b" "c")))
           (c (corral-comments-test--add-line buf 1 "why")))
      (corral-comments-test--rewrite
       buf (concat (corral-comments-test--lines 20) "\nretry three times\nc"))
      (should-not (corral-comment-stale c))
      (should (= (corral-comment-line c) 21)))))

(ert-deftest corral-comments-test-anchor-two-copies-nearest ()
  (corral-comments-test--with-clean
    (let* ((orig (concat (corral-comments-test--lines 11) "\nretry three times\nend"))
           (buf (corral-comments-test--file "p.txt" orig))
           (c (corral-comments-test--add-line buf 12 "why"))
           (new (corral-comments-test--doc
                 "a" "b" "c" "d" "retry three times"
                 "f" "g" "h" "i" "j" "k" "l" "m" "n" "o" "p")))
      (corral-comments-test--rewrite
       buf (concat new "\n" (corral-comments-test--lines 30) "\nretry three times"))
      (should-not (corral-comment-stale c))
      (should (= (corral-comment-line c) 5)))))

(ert-deftest corral-comments-test-anchor-orphan-is-stale-at-old-line ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "retry three times" "z")))
           (c (corral-comments-test--add-line buf 2 "why")))
      (corral-comments-test--rewrite
       buf (corral-comments-test--doc "a" "rewritten entirely" "z"))
      (should (corral-comment-stale c))
      (should (equal (corral-comment-quote c) "retry three times"))
      (should (equal (corral-comment-text c) "why"))
      (should (= (corral-comment-line c) 2))
      (should (equal (corral-comments--text-of (corral-comment-overlay c))
                     "rewritten entirely"))
      (should (memq c (corral-comments-all))))))

(ert-deftest corral-comments-test-anchor-orphan-line-clamped ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "b" "retry three times")))
           (c (corral-comments-test--add-line buf 3 "why")))
      (corral-comments-test--rewrite buf "short")
      (should (corral-comment-stale c))
      (should (overlay-buffer (corral-comment-overlay c))))))

(ert-deftest corral-comments-test-anchor-unrelated-edit ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "retry three times" "z")))
           (c (corral-comments-test--add-line buf 2 "why")))
      (corral-comments-test--rewrite
       buf (corral-comments-test--doc "a" "retry three times" "changed z"))
      (should-not (corral-comment-stale c))
      (should (= (corral-comment-line c) 2)))))

(ert-deftest corral-comments-test-anchor-survives-mode-resetting-revert ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "s.py" (corral-comments-test--doc "x = 1" "y = 2" "z = 3")))
           (c (corral-comments-test--add-line buf 3 "why")))
      (with-current-buffer buf (python-mode))
      (corral-comments-test--rewrite
       buf (corral-comments-test--doc "# new" "x = 1" "y = 2" "z = 3"))
      (should-not (corral-comment-stale c))
      (should (= (corral-comment-line c) 4)))))

(defun corral-comments-test--make-stale (buf line)
  "Add a comment on LINE of BUF, then rewrite the file so it is stale."
  (let ((c (corral-comments-test--add-line buf line "why")))
    (corral-comments-test--rewrite
     buf (corral-comments-test--doc "a" "b" "c" "retry up to five times" "e"))
    c))

(ert-deftest corral-comments-test-reanchor-region-and-line ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "retry three times" "c" "d" "e")))
           (c (corral-comments-test--make-stale buf 2)))
      (should (corral-comment-stale c))
      (with-current-buffer buf
        (goto-char (point-min))
        (search-forward "retry up to five times")
        (corral-comments-test--select (match-beginning 0) (match-end 0))
        (corral-comment-reanchor))
      (should-not (corral-comment-stale c))
      (should (equal (corral-comment-quote c) "retry up to five times"))
      (should (= (corral-comment-line c) 4))
      (should (equal (corral-comment-text c) "why"))
      (should (= (corral-comments--number c) 1)))
    ))

(ert-deftest corral-comments-test-reanchor-current-line ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "retry three times" "c" "d" "e")))
           (c (corral-comments-test--make-stale buf 2)))
      (with-current-buffer buf
        (corral-comments-test--goto-line 5)
        (corral-comment-reanchor))
      (should-not (corral-comment-stale c))
      (should (= (corral-comment-line c) 5))
      (should (equal (corral-comment-quote c) "e")))))

(ert-deftest corral-comments-test-reanchor-pick-and-none ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "q1" "q2" "d" "e"))))
      (with-current-buffer buf
        (let (msg)
          (cl-letf (((symbol-function 'message)
                     (lambda (f &rest a) (setq msg (apply #'format f a)))))
            (corral-comment-reanchor))
          (should (equal msg "No stale comment"))))
      (let ((c1 (corral-comments-test--add-line buf 2 "one"))
            (c2 (corral-comments-test--add-line buf 3 "two"))
            offered)
        (corral-comments-test--rewrite buf "zzz\nyyy\nxxx\nwww\nvvv")
        (should (and (corral-comment-stale c1) (corral-comment-stale c2)))
        (with-current-buffer buf
          (corral-comments-test--goto-line 4)
          (cl-letf (((symbol-function 'completing-read)
                     (lambda (_p cands &rest _)
                       (setq offered (mapcar #'car cands))
                       (car (nth 1 cands)))))
            (corral-comment-reanchor)))
        (should (= (length offered) 2))
        (should (string-match-p "q1" (car offered)))
        (should (string-match-p "one" (car offered)))
        (should (corral-comment-stale c1))
        (should-not (corral-comment-stale c2))))))

(ert-deftest corral-comments-test-next-stale ()
  (corral-comments-test--with-clean
    (let* ((buf (corral-comments-test--file
                 "p.txt" (corral-comments-test--doc "a" "q1" "q2" "d" "e")))
           (_c1 (corral-comments-test--add-line buf 2 "one"))
           (_c2 (corral-comments-test--add-line buf 3 "two"))
           msg)
      (with-current-buffer buf
        (should-error (corral-comment-next-stale) :type 'user-error))
      (corral-comments-test--rewrite buf "zzz\nyyy\nxxx\nwww\nvvv")
      (with-current-buffer buf
        (corral-comments-test--goto-line 5)
        (cl-letf (((symbol-function 'message)
                   (lambda (f &rest a) (setq msg (apply #'format f a)))))
          (corral-comment-next-stale))
        (should (= (line-number-at-pos) 2))
        (should (string-match-p "q1" msg))))))

(provide 'corral-comments-tests)
;;; corral-comments-tests.el ends here
