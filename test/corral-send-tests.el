;;; corral-send-tests.el --- tests for corral-send -*- lexical-binding: t; -*-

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

;; Guards, fill and landing of `corral-send--deliver', on fake sessions
;; and on screens captured from real sessions (test/fixtures).  No real
;; vterm and no real timer wait: the clock and the screen are stubbed.

;;; Code:

(require 'ert)
(require 'cl-lib)

(let ((root (expand-file-name ".."
                               (file-name-directory
                                (or load-file-name buffer-file-name default-directory)))))
  (add-to-list 'load-path root))

(require 'corral-send)
(require 'corral-comments)
(require 'corral-owner)
(require 'corral-claude)
(require 'corral-kiro)
(require 'corral-antigravity)

(defconst corral-send-test--dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of this test file, where `fixtures/' lives.")

(defun corral-send-test--fixture (name)
  "Return the text of the captured screen test/fixtures/NAME.txt."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (concat "fixtures/" name ".txt")
                       corral-send-test--dir))
    (buffer-string)))

(defun corral-send-test--message (n)
  "Return the N-comment message that was pasted to take the captures."
  (mapconcat
   (lambda (i)
     (if (= i 1) "Review these comments:\n"
       (format "[%d] wp-012/plan.md:%d — comment text number %d %s"
               i (* i 3) i (cond ((= i n) "LANDMARK-LAST")
                                 ((= i 2) "LANDMARK-FIRST")
                                 (t "filler filler filler")))))
   (number-sequence 1 n) "\n"))

;;; Landing, on captured screens

(ert-deftest corral-send-test-landed-after-paste ()
  "Each harness's screen after a paste of 5, 30 and 120 lines shows it."
  (dolist (case '((claude "claude" 5 t) (claude "claude" 30 t)
                  (claude "claude" 120 t)
                  (kiro "kiro" 5 t) (kiro "kiro" 30 t)
                  (antigravity "agy" 5 t) (antigravity "agy" 30 t)))
    (pcase-let ((`(,id ,file ,n ,_) case))
      (let ((screen (corral-send-test--fixture
                     (format "%s-paste-%d-after" file n)))
            (message (corral-send-test--message n)))
        (should (corral-send--landed-p screen message
                                       (corral-harness-get id)))))))

(ert-deftest corral-send-test-not-landed-before-paste ()
  (dolist (case '((claude "claude") (kiro "kiro") (antigravity "agy")))
    (pcase-let ((`(,id ,file) case))
      (dolist (n '(5 30 120))
        (should-not
         (corral-send--landed-p
          (corral-send-test--fixture (format "%s-paste-%d-before" file n))
          (corral-send-test--message n) (corral-harness-get id)))))))

(ert-deftest corral-send-test-not-landed-while-the-placeholder-lags ()
  "Captures taken before the placeholder rendered show an empty prompt."
  (should-not (corral-send--landed-p
               (corral-send-test--fixture "kiro-paste-120-after")
               (corral-send-test--message 120) (corral-harness-get 'kiro)))
  (should-not (corral-send--landed-p
               (corral-send-test--fixture "agy-paste-120-after")
               (corral-send-test--message 120)
               (corral-harness-get 'antigravity))))

(ert-deftest corral-send-test-not-landed-with-wrong-placeholder-count ()
  "A placeholder left by an earlier paste of another size does not count."
  (dolist (case '((claude "claude") (kiro "kiro") (antigravity "agy")))
    (pcase-let ((`(,id ,file) case))
      (should-not
       (corral-send--landed-p
        (corral-send-test--fixture (format "%s-paste-30-after" file))
        (corral-send-test--message 120) (corral-harness-get id)))
      (should-not
       (corral-send--landed-p
        (corral-send-test--fixture (format "%s-paste-30-after" file))
        (corral-send-test--message 5) (corral-harness-get id))))))

(ert-deftest corral-send-test-landed-despite-wrapped-lines ()
  "Whitespace and line breaks do not matter when the text shows in full."
  (let ((message "first line\n\nlast line here")
        (harness (make-corral-harness :id 'x)))
    (should (corral-send--landed-p "> first   line\n  last\nline here\n"
                                   message harness))
    (should-not (corral-send--landed-p "> first line\n" message harness))))

;;; Waiting for the landing

(defmacro corral-send-test--with-clock (&rest body)
  "Run BODY with `float-time' a counter that `accept-process-output' advances."
  (declare (indent 0))
  `(let ((now 1000.0))
     (cl-letf (((symbol-function 'float-time) (lambda (&rest _) now))
               ((symbol-function 'accept-process-output)
                (lambda (&rest _) (cl-incf now 1.0) nil)))
       ,@body)))

(defmacro corral-send-test--with-session (id &rest body)
  "Run BODY with a registry holding live session ID of harness `claude'."
  (declare (indent 1))
  `(let ((corral--sessions (make-hash-table :test 'equal))
         (buf (generate-new-buffer " *corral-send-test*")))
     (unwind-protect
         (progn
           (puthash ,id (list :buffer buf :harness 'claude :state 'idle)
                    corral--sessions)
           ,@body)
       (when (buffer-live-p buf) (kill-buffer buf)))))

(ert-deftest corral-send-test-await-landing-succeeds-after-polls ()
  (corral-send-test--with-clock
    (corral-send-test--with-session "p"
      (let ((polls 0)
            (landed (corral-send-test--fixture "claude-paste-5-after")))
        (cl-letf (((symbol-function 'corral-send--tail-and-offset)
                   (lambda (_id)
                     (cl-incf polls)
                     (cons (if (> polls 3) landed "❯ \n") 1))))
          (should (corral-send--await-landing
                   "p" (corral-send-test--message 5)))
          (should (= polls 4)))))))

(ert-deftest corral-send-test-await-landing-times-out ()
  (corral-send-test--with-clock
    (corral-send-test--with-session "p"
      (let ((corral-send--landing-timeout 5))
        (cl-letf (((symbol-function 'corral-send--tail-and-offset)
                   (lambda (_id) (cons "❯ \n" 1))))
          (should-error (corral-send--await-landing
                         "p" (corral-send-test--message 5))
                        :type 'user-error))))))

(ert-deftest corral-send-test-tail-and-offset-cursor-mid-redraw ()
  "A cursor vterm cannot place while it redraws reads as off screen."
  (corral-send-test--with-session "p"
    (with-current-buffer buf (insert "❯ \n"))
    (cl-letf (((symbol-function 'vterm-reset-cursor-point)
               (lambda () (signal 'end-of-buffer nil))))
      (should (equal (corral-send--tail-and-offset "p") '("❯ \n"))))))

(ert-deftest corral-send-test-await-landing-session-killed ()
  (corral-send-test--with-clock
    (corral-send-test--with-session "p"
      (kill-buffer buf)
      (should-error (corral-send--await-landing "p" "x")
                    :type 'user-error))))

;;; Deliver

(defmacro corral-send-test--with-deliver (state prompt &rest body)
  "Run BODY delivering to a fake session; STATE is its fresh state.
PROMPT is what its prompt-state reports.  `fills' and `landings'
record the calls."
  (declare (indent 2))
  `(corral-send-test--with-session "p"
     (let (fills landings)
       (cl-letf (((symbol-function 'corral-scrape-state-now)
                  (lambda (_id) ,state))
                 ((symbol-function 'corral-send--tail-and-offset)
                  (lambda (_id) (cons "tail" 1)))
                 ((symbol-function 'corral-claude--prompt-state)
                  (lambda (&rest _) ,prompt))
                 ((symbol-function 'corral--vterm-fill)
                  (lambda (b text) (push (cons b text) fills)))
                 ((symbol-function 'corral-send--await-landing)
                  (lambda (id text) (push (cons id text) landings) t)))
         (let ((harness (corral-harness-get 'claude)))
           (setf (corral-harness-prompt-state harness)
                 #'corral-claude--prompt-state))
         ,@body))))

(ert-deftest corral-send-test-deliver-fills-an-empty-prompt ()
  (corral-send-test--with-deliver 'idle 'empty
    (should (eq (corral-send--deliver "p" "msg") 'filled))
    (should (equal fills (list (cons buf "msg"))))
    (should (equal landings '(("p" . "msg"))))))

(ert-deftest corral-send-test-deliver-fills-while-working-or-unknown ()
  (dolist (state '(working nil))
    (corral-send-test--with-deliver state 'empty
      (should (eq (corral-send--deliver "p" "msg") 'filled))
      (should (= (length fills) 1)))))

(ert-deftest corral-send-test-deliver-refuses-blocked ()
  "Fresh `blocked' refuses even though the stored state says idle."
  (corral-send-test--with-deliver 'blocked 'empty
    (should (eq (plist-get (gethash "p" corral--sessions) :state) 'idle))
    (should-error (corral-send--deliver "p" "msg") :type 'user-error)
    (should-not fills)))

(ert-deftest corral-send-test-deliver-refuses-a-draft ()
  (corral-send-test--with-deliver 'idle 'draft
    (should-error (corral-send--deliver "p" "msg") :type 'user-error)
    (should-not fills)
    (should-not landings)))

(ert-deftest corral-send-test-deliver-refuses-without-a-prompt-line ()
  (corral-send-test--with-deliver 'idle nil
    (should-error (corral-send--deliver "p" "msg") :type 'user-error)
    (should-not fills)))

(ert-deftest corral-send-test-deliver-refuses-a-gone-session ()
  (corral-send-test--with-deliver 'idle 'empty
    (kill-buffer buf)
    (should-error (corral-send--deliver "p" "msg") :type 'user-error)
    (should-error (corral-send--deliver "nobody" "msg") :type 'user-error)
    (should-not fills)))

(ert-deftest corral-send-test-deliver-failed-landing-propagates ()
  (corral-send-test--with-deliver 'idle 'empty
    (cl-letf (((symbol-function 'corral-send--await-landing)
               (lambda (&rest _) (user-error "The message did not land"))))
      (should-error (corral-send--deliver "p" "msg") :type 'user-error))))

(ert-deftest corral-send-test-fill-is-one-paste-and-no-key ()
  "`corral--vterm-fill' sends the text in one paste and no other key."
  (let ((calls nil)
        (buf (generate-new-buffer " *corral-send-fill*")))
    (unwind-protect
        (cl-letf (((symbol-function 'vterm-send-string)
                   (lambda (s &optional paste) (push (list s paste) calls)))
                  ((symbol-function 'vterm-send-return)
                   (lambda () (error "Must not send return")))
                  ((symbol-function 'vterm-send-escape)
                   (lambda () (error "Must not send Escape")))
                  ((symbol-function 'vterm-send-key)
                   (lambda (&rest _) (error "Must not send a key"))))
          (corral--vterm-fill buf "line 1\nline 2")
          (should (equal calls '(("line 1\nline 2" t)))))
      (kill-buffer buf))))

;;; Message, selection and the send command

(defvar corral-send-test--root nil "Real path of the temp tree, with slash.")

(defmacro corral-send-test--with-tree (&rest body)
  "Run BODY with a temp tree, an empty registry, assignments and comments.
`session' (ID DIR) starts a fake session in DIR of the tree; `note'
\(REL CONTENT TEXT BEG END) writes REL, then comments BEG..END of it with
TEXT and returns the comment; `f' gives a path in the tree."
  (declare (indent 0))
  `(let* ((corral-send-test--root
           (file-name-as-directory
            (file-truename (make-temp-file "corral-snd" t))))
          (corral--sessions (make-hash-table :test 'equal))
          (corral-owner--assignments nil)
          (corral-comments--list nil)
          (create-lockfiles nil)
          (kill-buffer-query-functions nil)
          (bufs nil))
     (unwind-protect
         (cl-flet ((f (rel) (expand-file-name rel corral-send-test--root))
                   (session (id dir)
                     (let ((b (generate-new-buffer id))
                           (d (expand-file-name dir corral-send-test--root)))
                       (make-directory d t)
                       (with-current-buffer b
                         (setq default-directory (file-name-as-directory d)))
                       (push b bufs)
                       (puthash id (list :buffer b :state 'idle
                                         :harness 'claude)
                                corral--sessions)
                       id)))
           (cl-flet ((note (rel content text beg end)
                       (let ((file (f rel)))
                         (make-directory (file-name-directory file) t)
                         (write-region content nil file nil 'silent)
                         (let ((b (find-file-noselect file)))
                           (push b bufs)
                           (with-current-buffer b
                             (corral-comments--make beg end text))))))
             ,@body))
       (mapc (lambda (b) (when (buffer-live-p b)
                           (with-current-buffer b (set-buffer-modified-p nil))
                           (kill-buffer b)))
             bufs)
       (delete-directory corral-send-test--root t))))

(ert-deftest corral-send-test-message-several-files-in-numbering-order ()
  (corral-send-test--with-tree
    (let* ((c1 (note "t/wp/plan.md" "a\nretry three times before giving up\n"
                     "why three?" 3 38))
           (c2 (note "t/wp/design.md" "x\n## Retry policy\n" "dup?" 3 18)))
      (should (equal
               (corral-send--message (list c1 c2) (f "t/"))
               (concat "Review these comments:\n\n"
                       "[1] wp/plan.md:2 — why three?\n"
                       "    > retry three times be…\n"
                       "[2] wp/design.md:2 — dup?\n"
                       "    > ## Retry policy")))
      (should (string-prefix-p "Review this comment:\n\n"
                              (corral-send--message (list c1) (f "t/")))))))

(ert-deftest corral-send-test-message-quote-cut-and-whole ()
  (corral-send-test--with-tree
    (let ((long (note "t/a.md" "retry three times before giving up\n" "n" 1 36))
          (exact (note "t/b.md" "12345678901234567890\n" "n" 1 21))
          (short (note "t/c.md" "retry count\n" "n" 1 12)))
      (should (string-search "> retry three times be…"
                             (corral-send--message (list long) (f "t/"))))
      (should (string-suffix-p "> 12345678901234567890"
                               (corral-send--message (list exact) (f "t/"))))
      (should (string-suffix-p "> retry count"
                               (corral-send--message (list short) (f "t/")))))))

(ert-deftest corral-send-test-message-line-range ()
  (corral-send-test--with-tree
    (let* ((content (concat (mapconcat (lambda (i) (format "line %d" i))
                                       (number-sequence 1 19) "\n")
                            "\ndef schedule_job(job, now)\nb\nc\nd\ne\n"))
           (c (note "t/scheduler.py" content "extract this"
                    (1+ (string-search "def schedule" content))
                    (+ 1 (string-search "d\ne" content) 1))))
      (should (string-search
               "[1] scheduler.py:20-23 — extract this\n    > def schedule_job(job"
               (corral-send--message (list c) (f "t/")))))))

(ert-deftest corral-send-test-message-verbatim-and-control-characters ()
  (corral-send-test--with-tree
    (let ((c (note "t/main.c" "#include \"a>b.h\"\n" "n" 1 17))
          (e (note "t/e.c" "ab\e[31mcd\n" "t\ex" 1 10)))
      (should (string-search "> #include \"a>b"
                             (corral-send--message (list c) (f "t/"))))
      (let ((m (corral-send--message (list e) (f "t/"))))
        (should-not (string-search "\e" m))
        (should (string-search "�" m))))))

(ert-deftest corral-send-test-message-path-outside-directory ()
  (corral-send-test--with-tree
    (let ((c (note "other/x.md" "text\n" "n" 1 5)))
      (should (string-search (format "[1] %s:1" (f "other/x.md"))
                             (corral-send--message (list c) (f "t/")))))))

(ert-deftest corral-send-test-message-multi-line-text-is-indented ()
  (corral-send-test--with-tree
    (let ((c (note "t/x.md" "text\n" "first\nsecond" 1 5)))
      (should (string-search "— first\n    second\n    > text"
                             (corral-send--message (list c) (f "t/")))))))

(ert-deftest corral-send-test-pending-for-owner-only ()
  "Other sessions' files, unowned files and stale comments stay out."
  (corral-send-test--with-tree
    (session "trading" "t") (session "auctor" "a")
    (let ((mine (note "t/plan.md" "text\n" "1" 1 5))
          (theirs (note "a/spec.md" "text\n" "2" 1 5))
          (nobody (note "z/draft.md" "text\n" "3" 1 5))
          (stale (note "t/old.md" "text\n" "4" 1 5)))
      (setf (corral-comment-stale stale) t)
      (should (equal (corral-send--pending-for "trading") (list mine)))
      (should (equal (corral-send--pending-for "auctor") (list theirs)))
      (ignore nobody))))

(ert-deftest corral-send-test-target-from-a-file-buffer ()
  (corral-send-test--with-tree
    (session "trading" "t")
    (note "t/plan.md" "text\n" "1" 1 5)
    (with-current-buffer (find-file-noselect (f "t/plan.md"))
      (should (equal (corral-send--target) "trading")))))

(ert-deftest corral-send-test-target-unowned-file-offers-and-cancels ()
  (corral-send-test--with-tree
    (session "trading" "t")
    (note "z/draft.md" "text\n" "1" 1 5)
    (with-current-buffer (find-file-noselect (f "z/draft.md"))
      (cl-letf (((symbol-function 'corral-owner-ensure) (lambda (_f) nil)))
        (should-not (corral-send--target))))))

(ert-deftest corral-send-test-target-without-sessions ()
  (corral-send-test--with-tree
    (note "t/plan.md" "text\n" "1" 1 5)
    (with-current-buffer (find-file-noselect (f "t/plan.md"))
      (should-error (corral-send--target) :type 'user-error))))

(ert-deftest corral-send-test-target-from-a-non-file-buffer-picks ()
  "Only sessions with pending comments are offered."
  (corral-send-test--with-tree
    (session "trading" "t") (session "auctor" "a") (session "idle" "i")
    (note "t/plan.md" "text\n" "1" 1 5)
    (note "a/spec.md" "text\n" "2" 1 5)
    (let (offered)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_p names &rest _)
                   (setq offered names)
                   (nth 1 names))))
        (with-temp-buffer
          (let ((id (corral-send--target)))
            (should (= (length offered) 2))
            (should-not (member "idle" offered))
            (should (member id '("trading" "auctor")))))))))

(ert-deftest corral-send-test-target-non-file-buffer-nothing-pending ()
  (corral-send-test--with-tree
    (session "trading" "t")
    (with-temp-buffer
      (should-error (corral-send--target) :type 'user-error))))

(defmacro corral-send-test--sending (&rest body)
  "Run BODY with `corral-send--deliver' recording its calls in `delivered'.
It returns `filled' unless `refuse' is non-nil, when it signals."
  (declare (indent 0))
  `(let ((delivered nil) (refuse nil))
     (cl-letf (((symbol-function 'corral-send--deliver)
                (lambda (id message)
                  (push (cons id message) delivered)
                  (when refuse (user-error "Refused"))
                  'filled)))
       ,@body)))

(ert-deftest corral-send-test-send-one-session-only-and-clears-its-comments ()
  (corral-send-test--with-tree
    (session "trading" "t") (session "auctor" "a")
    (let ((mine (note "t/plan.md" "text\n" "1" 1 5))
          (theirs (note "a/spec.md" "text\n" "2" 1 5)))
      (corral-send-test--sending
        (with-current-buffer (find-file-noselect (f "t/plan.md"))
          (corral-comment-send))
        (should (= (length delivered) 1))
        (should (equal (car (car delivered)) "trading"))
        (should (string-search "plan.md" (cdr (car delivered))))
        (should-not (string-search "spec.md" (cdr (car delivered))))
        (should (equal (corral-comments-all) (list theirs)))
        (ignore mine)))))

(ert-deftest corral-send-test-send-refused-keeps-every-comment ()
  (corral-send-test--with-tree
    (session "trading" "t")
    (let ((c (note "t/plan.md" "text\n" "1" 1 5)))
      (corral-send-test--sending
        (setq refuse t)
        (with-current-buffer (find-file-noselect (f "t/plan.md"))
          (should-error (corral-comment-send) :type 'user-error))
        (should (= (length delivered) 1))
        (should (equal (corral-comments-all) (list c)))))))

(ert-deftest corral-send-test-send-nothing-pending ()
  (corral-send-test--with-tree
    (session "trading" "t")
    (note "t/plan.md" "text\n" "1" 1 5)
    (corral-send-test--sending
      (let ((c (car (corral-comments-all))))
        (setf (corral-comment-stale c) t))
      (with-current-buffer (find-file-noselect (f "t/plan.md"))
        (should-error (corral-comment-send) :type 'user-error))
      (should-not delivered))))

(ert-deftest corral-send-test-send-key-and-command ()
  (should (eq (lookup-key corral-comments-map "s") #'corral-comment-send)))

(ert-deftest corral-send-test-deliver-refuses-disconnected ()
  "A `disconnected' session is refused before its screen is read."
  (corral-send-test--with-deliver 'idle 'empty
    (corral--set-state "p" 'disconnected)
    (let ((err (should-error (corral-send--deliver "p" "msg") :type 'user-error)))
      (should (string-match-p "disconnected" (cadr err))))
    (should-not fills)
    (should-not landings)))

;;; Remote entries

(defmacro corral-send-test--with-files (&rest body)
  "Run BODY with no comments, no sessions and no assignments.
`on-file' (FILE LINE TEXT) comments line LINE of a buffer whose file
name is FILE, never visiting it, and returns the comment."
  (declare (indent 0))
  `(let ((corral-comments--list nil)
         (corral--sessions (make-hash-table :test 'equal))
         (corral-owner--assignments nil)
         (bufs nil))
     (unwind-protect
         (cl-flet ((on-file (file line text)
                     (let ((b (generate-new-buffer "remote-file")))
                       (push b bufs)
                       (with-current-buffer b
                         (dotimes (i line) (insert (format "line %d\n" (1+ i))))
                         (set-buffer-modified-p nil)
                         (setq buffer-file-name file)
                         (goto-char (point-min))
                         (forward-line (1- line))
                         (corral-comments--make (point) (line-end-position)
                                                text)))))
           ,@body)
       (dolist (b bufs)
         (with-current-buffer b
           (set-buffer-modified-p nil)
           (setq buffer-file-name nil))
         (kill-buffer b)))))

(defun corral-send-test--first-line (comment directory)
  "Return the first line of COMMENT's entry for a session in DIRECTORY."
  (car (split-string (corral-send--entry comment directory) "\n")))

(ert-deftest corral-send-test-entry-paths-by-machine ()
  "Each file and session location gives its exact entry line."
  (dolist (row
           '(("/home/me/web/a.md" 4 "Fix the title" "/home/me/web/"
              "[1] a.md:4 — Fix the title")
             ("/ssh:remote-host:/home/me/proj/docs/a.md" 12 "Clarify"
              "/ssh:remote-host:/home/me/proj/"
              "[1] docs/a.md:12 — Clarify")
             ("/ssh:remote-host:/home/me/other/b.md" 3 "Typo"
              "/ssh:remote-host:/home/me/proj/"
              "[1] /home/me/other/b.md:3 — Typo")
             ("/ssh:tcsh-host:/workspace/proj/NOTES.md" 1 "Comment 1"
              "/home/me/web/"
              "[1] use ssh -o BatchMode=yes tcsh-host 'cat /workspace/proj/NOTES.md' to read the file /ssh:tcsh-host:/workspace/proj/NOTES.md:1 — Comment 1")
             ("/ssh:tcsh-host:/workspace/my dir/x.md" 1 "Note" "/home/me/web/"
              "[1] use ssh -o BatchMode=yes tcsh-host 'cat '\\''/workspace/my dir/x.md'\\''' to read the file /ssh:tcsh-host:/workspace/my dir/x.md:1 — Note")))
    (pcase-let ((`(,file ,line ,text ,dir ,expected) row))
      (corral-send-test--with-files
        (should (equal (corral-send-test--first-line
                        (on-file file line text) dir)
                       expected))))))

(ert-deftest corral-send-test-entry-other-method-is-relative ()
  (corral-send-test--with-files
    (should (equal (corral-send-test--first-line
                    (on-file "/sshx:remote-host:/home/me/proj/docs/a.md" 2 "n")
                    "/ssh:remote-host:/home/me/proj/")
                   "[1] docs/a.md:2 — n"))))

(ert-deftest corral-send-test-entry-ssh-target-keeps-user ()
  (corral-send-test--with-files
    (should (string-prefix-p
             "[1] use ssh -o BatchMode=yes me@tcsh-host 'cat /w/a.md' to read"
             (corral-send-test--first-line
              (on-file "/ssh:me@tcsh-host:/w/a.md" 1 "n") "/home/me/web/")))))

(ert-deftest corral-send-test-message-starts-no-process ()
  (corral-send-test--with-files
    (let ((comments (list (on-file "/ssh:remote-host:/home/me/proj/a.md" 1 "a")
                          (on-file "/ssh:tcsh-host:/workspace/my dir/x.md" 1 "b")))
          (before (process-list))
          (native-comp-enable-subr-trampolines nil))
      (cl-letf (((symbol-function 'call-process)
                 (lambda (&rest _) (error "Started a process")))
                ((symbol-function 'process-file)
                 (lambda (&rest _) (error "Started a process"))))
        (should (corral-send--message comments
                                      "/ssh:remote-host:/home/me/proj/"))
        (should (corral-send--message comments "/home/me/web/")))
      (should (equal (process-list) before)))))

(ert-deftest corral-send-test-mixed-message-only-remote-has-instruction ()
  "A local and a remote file sent to one local session."
  (corral-send-test--with-files
    (let ((buf (generate-new-buffer "*claude-web*")))
      (push buf bufs)
      (puthash "web" (list :buffer buf :state 'idle :harness 'claude
                           :directory "/home/me/web/")
               corral--sessions)
      (let ((local (on-file "/home/me/web/a.md" 1 "Local"))
            (remote (on-file "/ssh:tcsh-host:/workspace/proj/NOTES.md" 1
                             "Comment 1"))
            (delivered nil))
        (corral-owner--assign (corral--real-name "/home/me/web/a.md") "web")
        (corral-owner--assign "/ssh:tcsh-host:/workspace/proj/NOTES.md" "web")
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (&rest _) "*claude-web*"))
                  ((symbol-function 'corral-send--deliver)
                   (lambda (id message) (push (cons id message) delivered)
                     'filled)))
          (with-temp-buffer (corral-comment-send)))
        (should (equal (car (car delivered)) "web"))
        (should (equal
                 (cdr (car delivered))
                 (concat "Review these comments:\n\n"
                         "[1] a.md:1 — Local\n"
                         "    > line 1\n"
                         "[2] use ssh -o BatchMode=yes tcsh-host "
                         "'cat /workspace/proj/NOTES.md' to read the file "
                         "/ssh:tcsh-host:/workspace/proj/NOTES.md:1 — Comment 1\n"
                         "    > line 1")))
        (should-not (corral-comments-all))
        (ignore local remote)))))

(provide 'corral-send-tests)
;;; corral-send-tests.el ends here
