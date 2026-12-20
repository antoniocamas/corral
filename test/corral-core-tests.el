;;; corral-core-tests.el --- ERT tests for corral-core.el -*- lexical-binding: t; -*-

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

;; Covers `corral-recover-sessions': `corral-reload-from-source' wipes
;; `corral--sessions' (an `unload-feature' effect, verified directly --
;; it also clears every buffer-local variable defined by a reloaded
;; file, including the pane-id one) while leaving already-running vterm
;; processes untouched. Recovery therefore has to identify a session
;; from something that survives `unload-feature': a real process's
;; property list, not any Lisp variable. These tests use a real,
;; trivial subprocess (`sleep') as a stand-in for a vterm-backed
;; process, since `process-get'/`process-put' require an actual
;; process object.

;;; Code:

(require 'ert)

(let ((root (expand-file-name ".."
                               (file-name-directory
                                (or load-file-name buffer-file-name default-directory)))))
  (add-to-list 'load-path root))

(require 'corral-core)

(defmacro corral-core-test--with-fake-session (buffer-var proc-var &rest body)
  "Bind BUFFER-VAR/PROC-VAR to a fresh buffer and a real, trivial
subprocess attached to it, run BODY, then always kill both."
  (declare (indent 2))
  `(let* ((,buffer-var (generate-new-buffer " *corral-core-test*"))
          (,proc-var (start-process "corral-core-test" ,buffer-var "sleep" "5")))
     ;; Without this, killing a buffer with a live process (the
     ;; dead-buffer test below does exactly that) pops an interactive
     ;; "still running; kill it?" `yes-or-no-p' via
     ;; `process-kill-buffer-query-function' -- fatal in batch ERT,
     ;; where nothing is present to answer it.
     (set-process-query-on-exit-flag ,proc-var nil)
     (unwind-protect
         (progn ,@body)
       (when (process-live-p ,proc-var) (delete-process ,proc-var))
       (when (buffer-live-p ,buffer-var) (kill-buffer ,buffer-var)))))

(ert-deftest corral-core-test-register-stashes-identity-on-process ()
  "`corral--register' stashes pane-id/harness/variant/suffix as
properties on the buffer's process, not just in `corral--sessions'."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-x" buffer 'claude "zai" "myproj")
    (should (equal (process-get proc 'corral-pane-id) "pane-x"))
    (should (eq (process-get proc 'corral-harness) 'claude))
    (should (equal (process-get proc 'corral-variant) "zai"))
    (should (equal (process-get proc 'corral-suffix) "myproj"))))

(ert-deftest corral-core-test-recover-sessions-restores-wiped-entry ()
  "A session whose `corral--sessions' entry is gone (simulating what
`unload-feature' does) but whose process still carries corral's
identity properties is reconstructed by `corral-recover-sessions',
with the same pane-id, harness, variant and suffix."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-y" buffer 'claude "orig" "widgets")
    ;; Simulate the reload wipe: the registry entry and the buffer-local
    ;; pane-id are gone, but the process (and its properties) survive.
    (remhash "pane-y" corral--sessions)
    (with-current-buffer buffer (kill-local-variable 'corral--pane-id))
    (corral-recover-sessions)
    (let ((session (gethash "pane-y" corral--sessions)))
      (should session)
      (should (eq (plist-get session :buffer) buffer))
      (should (eq (plist-get session :harness) 'claude))
      (should (equal (plist-get session :variant) "orig"))
      (should (equal (plist-get session :suffix) "widgets"))
      (should (eq (plist-get session :state) 'unknown)))))

(defconst corral-core-test--remote
  '(:host "remote-host" :user "me" :directory "/ssh:me@remote-host:/home/me/proj/"
          :persist "tmux" :persist-name "corral-proj-3f9a1c")
  "A remote plist as a launch passes it to `corral--register'.")

(ert-deftest corral-core-test-register-remote-stores-keys-and-properties ()
  "REMOTE's keys go into the session and onto the process."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-r" buffer 'kiro nil "proj" corral-core-test--remote)
    (dolist (pair '((:host . corral-host) (:user . corral-user)
                    (:directory . corral-directory) (:persist . corral-persist)
                    (:persist-name . corral-persist-name)))
      (should (equal (corral-session-get "pane-r" (car pair))
                     (plist-get corral-core-test--remote (car pair))))
      (should (equal (process-get proc (cdr pair))
                     (plist-get corral-core-test--remote (car pair)))))))

(ert-deftest corral-core-test-register-local-has-no-remote-keys ()
  "Without REMOTE, neither the session nor the process carries a host."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-l" buffer 'claude nil "web")
    (dolist (key '(:host :user :directory :persist :persist-name))
      (should-not (plist-member (gethash "pane-l" corral--sessions) key)))
    (should-not (process-get proc 'corral-host))
    (should-not (corral--process-remote proc))))

(ert-deftest corral-core-test-recover-sessions-restores-remote ()
  "Reload recovery restores host, user, directory and persistence."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-z" buffer 'kiro nil "proj" corral-core-test--remote)
    (remhash "pane-z" corral--sessions)
    (with-current-buffer buffer (kill-local-variable 'corral--pane-id))
    (corral-recover-sessions)
    (should (eq (corral-session-get "pane-z" :state) 'unknown))
    (dolist (key '(:host :user :directory :persist :persist-name))
      (should (equal (corral-session-get "pane-z" key)
                     (plist-get corral-core-test--remote key))))
    (should (equal (corral-session-directory "pane-z")
                   "/ssh:me@remote-host:/home/me/proj/"))))

(ert-deftest corral-core-test-recover-sessions-skips-already-tracked ()
  "A session still present in `corral--sessions' is left alone --
recovery doesn't clobber its current state back to `unknown'."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-z" buffer 'claude nil "already-tracked")
    (corral--set-state "pane-z" 'working)
    (corral-recover-sessions)
    (should (eq (plist-get (gethash "pane-z" corral--sessions) :state) 'working))))

(ert-deftest corral-core-test-recover-sessions-ignores-processes-without-identity ()
  "A live process with no corral properties at all (never registered)
is not mistaken for a corral session."
  (corral-core-test--with-fake-session buffer proc
    (let ((before (hash-table-count corral--sessions)))
      (corral-recover-sessions)
      (should (= (hash-table-count corral--sessions) before)))))

(ert-deftest corral-core-test-recover-sessions-ignores-dead-buffer ()
  "A process whose buffer was killed (the underlying session is really
gone, not just untracked) is not resurrected into a phantom entry."
  (corral-core-test--with-fake-session buffer proc
    (corral--register "pane-dead" buffer 'claude nil "gone")
    (remhash "pane-dead" corral--sessions)
    (kill-buffer buffer)
    (corral-recover-sessions)
    (should-not (gethash "pane-dead" corral--sessions))))

(ert-deftest corral-core-test-new-pane-id-is-unique-per-call ()
  "`corral--new-pane-id' hands out a different id each call."
  (let ((corral--pane-counter 0))
    (let ((a (corral--new-pane-id))
          (b (corral--new-pane-id)))
      (should-not (equal a b)))))

(ert-deftest corral-core-test-new-pane-id-skips-registered-ids ()
  "`corral--new-pane-id' never returns an id already in
`corral--sessions', even when the counter has been reset back under
live sessions -- the `corral-reload-from-source' case, where the
counter re-initialises to 0 while `corral-recover-sessions' has
re-registered survivors under their original higher-numbered ids. A
bare increment would re-mint a live id and `corral--register' would
silently overwrite that session (a freshly launched session replacing
an earlier one in the panel)."
  (corral-core-test--with-fake-session buffer _proc
    (clrhash corral--sessions)
    (setq corral--pane-counter 0)
    ;; Three pre-existing sessions holding ids ...-1, ...-2, ...-3.
    (let ((id1 (corral--new-pane-id)))
      (corral--register id1 buffer 'kiro nil "s1"))
    (let ((id2 (corral--new-pane-id)))
      (corral--register id2 buffer 'kiro nil "s2"))
    (let ((id3 (corral--new-pane-id)))
      (corral--register id3 buffer 'kiro nil "s3"))
    (should (= (hash-table-count corral--sessions) 3))
    ;; Reload resets the counter while the three survive.
    (setq corral--pane-counter 0)
    ;; The next id must dodge all three, not collide with them.
    (let ((id4 (corral--new-pane-id)))
      (should-not (gethash id4 corral--sessions))
      (corral--register id4 buffer 'kiro nil "s4")
      (should (= (hash-table-count corral--sessions) 4)))))

(ert-deftest corral-core-test-recover-sessions-renumbers-colliding-stashed-id ()
  "Two live processes carrying the SAME stashed pane-id (a duplicate
baked into two shells by a pre-fix launch after a counter reset) must
recover as TWO sessions, not one clobbering the other. The colliding
process gets a fresh id via `corral--new-pane-id', restashed on it."
  (let ((b1 (generate-new-buffer " *corral-core-test-1*"))
        (b2 (generate-new-buffer " *corral-core-test-2*")))
    (let ((p1 (start-process "corral-core-test-1" b1 "sleep" "5"))
          (p2 (start-process "corral-core-test-2" b2 "sleep" "5")))
      (set-process-query-on-exit-flag p1 nil)
      (set-process-query-on-exit-flag p2 nil)
      (unwind-protect
          (progn
            (clrhash corral--sessions)
            (dolist (p (list p1 p2))
              (process-put p 'corral-pane-id "corral-dup-1")
              (process-put p 'corral-harness 'claude)
              (process-put p 'corral-variant nil))
            (process-put p1 'corral-suffix "first")
            (process-put p2 'corral-suffix "second")
            (corral-recover-sessions)
            ;; Both survive.
            (should (= (hash-table-count corral--sessions) 2))
            ;; The two buffers now carry DIFFERENT stashed ids.
            (should-not (equal (process-get p1 'corral-pane-id)
                               (process-get p2 'corral-pane-id)))
            ;; Every session points at a distinct live buffer.
            (let (buffers)
              (maphash (lambda (_id s) (push (plist-get s :buffer) buffers)) corral--sessions)
              (should (= (length (delete-dups (copy-sequence buffers))) 2))))
        (dolist (p (list p1 p2)) (when (process-live-p p) (delete-process p)))
        (dolist (b (list b1 b2)) (when (buffer-live-p b) (kill-buffer b)))))))

;;; Attention-ordered switching

;; These exercise the ordering behind `corral-switch-to-attention':
;; the sort (blocked -> idle/unknown -> working, newest-first within a
;; tier), the candidate list it builds, current-session exclusion, the
;; duplicate-name guard, and the no-other-session error. The command's
;; `completing-read' call is stubbed -- the completion UI is not
;; corral's code to test.

(defmacro corral-core-test--with-clean-registry (&rest body)
  "Run BODY against a freshly emptied session registry, restoring
nothing -- each test starts from a known-empty state. Uses real
subprocess-backed buffers so `buffer-live-p' and the process-stashing
in `corral--register' behave as in production; all are killed on exit."
  (declare (indent 0))
  `(let ((bufs nil) (procs nil))
     (clrhash corral--sessions)
     (unwind-protect
         (cl-flet ((mk (name)
                     (let* ((b (generate-new-buffer (format " *corral-attn-%s*" name)))
                            (p (start-process (format "corral-attn-%s" name) b "sleep" "30")))
                       (set-process-query-on-exit-flag p nil)
                       (push b bufs) (push p procs)
                       b)))
           ,@body)
       (dolist (p procs) (when (process-live-p p) (delete-process p)))
       (dolist (b bufs) (when (buffer-live-p b) (kill-buffer b))))))

(defun corral-core-test--register-with-state (pane-id buffer state &optional updated-at)
  "Register PANE-ID/BUFFER and force its STATE and (optionally) its
`:updated-at', bypassing `current-time' so tests can pin an explicit
ordering within a tier."
  (corral--register pane-id buffer 'claude nil pane-id)
  (corral--set-state pane-id state)
  (when updated-at
    (let ((s (gethash pane-id corral--sessions)))
      (plist-put s :updated-at updated-at)
      (puthash pane-id s corral--sessions))))

(ert-deftest corral-core-test-attention-orders-by-priority ()
  "Sorted pane-ids are blocked first, then idle, then working."
  (corral-core-test--with-clean-registry
    (corral-core-test--register-with-state "w" (mk "w") 'working)
    (corral-core-test--register-with-state "i" (mk "i") 'idle)
    (corral-core-test--register-with-state "b" (mk "b") 'blocked)
    (should (equal (corral--attention-sorted-pane-ids) '("b" "i" "w")))))

(ert-deftest corral-core-test-attention-unknown-ranks-as-idle ()
  "An `unknown' session sorts in the idle tier, not after working."
  (corral-core-test--with-clean-registry
    (corral-core-test--register-with-state "w" (mk "w") 'working)
    (corral-core-test--register-with-state "u" (mk "u") 'unknown)
    (corral-core-test--register-with-state "b" (mk "b") 'blocked)
    ;; unknown ('u') must come before working ('w').
    (should (equal (corral--attention-sorted-pane-ids) '("b" "u" "w")))))

(ert-deftest corral-core-test-attention-newest-first-within-tier ()
  "Within one tier, the most recently updated session comes first --
freshest context in mind."
  (corral-core-test--with-clean-registry
    ;; Two blocked sessions; 'new' updated after 'old'.
    (corral-core-test--register-with-state "old" (mk "old") 'blocked '(100 0))
    (corral-core-test--register-with-state "new" (mk "new") 'blocked '(200 0))
    (should (equal (corral--attention-sorted-pane-ids) '("new" "old")))))

(ert-deftest corral-core-test-attention-excludes-dead-buffers ()
  "A session whose buffer was killed is not in the order."
  (corral-core-test--with-clean-registry
    (let ((live (mk "live"))
          (dead (mk "dead")))
      (corral-core-test--register-with-state "live" live 'blocked)
      (corral-core-test--register-with-state "dead" dead 'blocked)
      (kill-buffer dead)
      (should (equal (corral--attention-sorted-pane-ids) '("live"))))))

(ert-deftest corral-core-test-attention-candidates-are-name-paneid-in-order ()
  "`corral-attention-candidates' maps buffer name -> pane-id, in
attention order."
  (corral-core-test--with-clean-registry
    (let ((bb (mk "b")) (ii (mk "i")))
      (corral-core-test--register-with-state "pb" bb 'blocked '(200 0))
      (corral-core-test--register-with-state "pi" ii 'idle '(100 0))
      (should (equal (corral-attention-candidates)
                     (list (cons (buffer-name bb) "pb")
                           (cons (buffer-name ii) "pi")))))))

(ert-deftest corral-core-test-attention-candidates-disambiguate-duplicate-names ()
  "Two sessions whose buffers somehow share a name still yield two
distinct candidates -- the collision is broken with the pane-id."
  (corral-core-test--with-clean-registry
    (let ((b1 (mk "dup1")) (b2 (mk "dup2")))
      ;; Force identical buffer names (generate-new-buffer won't, so
      ;; stub buffer-name to collide and prove the guard fires).
      (corral-core-test--register-with-state "p1" b1 'blocked '(200 0))
      (corral-core-test--register-with-state "p2" b2 'blocked '(100 0))
      (cl-letf (((symbol-function 'buffer-name)
                 (lambda (&optional _buf) "*same*")))
        (let ((cands (corral-attention-candidates)))
          (should (= (length cands) 2))
          ;; Both pane-ids present, names distinct.
          (should (equal (sort (mapcar #'cdr cands) #'string<) '("p1" "p2")))
          (should (= (length (delete-dups (mapcar #'car cands))) 2)))))))

(ert-deftest corral-core-test-switch-to-attention-excludes-current-and-focuses ()
  "`corral-switch-to-attention' omits the current session from the
candidates, defaults to the most-urgent remaining one, and focuses the
chosen session in place. `completing-read' is stubbed to take the
default; `corral--attention-focus' is stubbed to just record the id."
  (corral-core-test--with-clean-registry
    (let ((bb (mk "b")) (ii (mk "i")) (ww (mk "w")) focused prompted-names)
      (corral-core-test--register-with-state "pb" bb 'blocked '(300 0))
      (corral-core-test--register-with-state "pi" ii 'idle '(200 0))
      (corral-core-test--register-with-state "pw" ww 'working '(100 0))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt collection &rest _)
                   (setq prompted-names (copy-sequence collection))
                   ;; Emulate a bare RET: take the default (first).
                   (car collection)))
                ((symbol-function 'corral--attention-focus)
                 (lambda (pane-id) (setq focused pane-id) pane-id)))
        ;; Standing in the blocked session: it must be excluded, so the
        ;; default becomes idle "pi" (next most urgent), and that is
        ;; what gets focused.
        (with-current-buffer bb
          (corral-switch-to-attention))
        (should (equal focused "pi"))
        ;; The current (blocked) session's buffer name is not offered.
        (should-not (member (buffer-name bb) prompted-names))
        ;; The two others are, idle before working.
        (should (equal prompted-names
                       (list (buffer-name ii) (buffer-name ww))))))))

(defmacro corral-core-test--picker-with-preferred (fn &rest check)
  "Run the picker with FN as preference, then CHECK.
Sessions blocked `pb', idle `pi', working `pw' exist; the picker runs
from an unregistered buffer.  CHECK sees `focused', `offered' and
`names' (buffer names of pb, pi, pw)."
  (declare (indent 1))
  `(let ((bb (mk "b")) (ii (mk "i")) (ww (mk "w")) (here (mk "here"))
         focused offered)
     (corral-core-test--register-with-state "pb" bb 'blocked '(300 0))
     (corral-core-test--register-with-state "pi" ii 'idle '(200 0))
     (corral-core-test--register-with-state "pw" ww 'working '(100 0))
     (let ((corral-attention-preferred-function ,fn))
       (cl-letf (((symbol-function 'completing-read)
                  (lambda (_p collection &rest args)
                    (setq offered (copy-sequence collection))
                    (nth 4 args)))
                 ((symbol-function 'corral--attention-focus)
                  (lambda (id) (setq focused id))))
         (with-current-buffer here (corral-switch-to-attention))))
     (let ((names (mapcar #'buffer-name (list bb ii ww))))
       ,@check)))

(ert-deftest corral-core-test-preferred-session-offered-first ()
  "A preferred session moves to the front and is the default."
  (corral-core-test--with-clean-registry
    (corral-core-test--picker-with-preferred (lambda () "pi")
      (should (equal focused "pi"))
      (should (equal offered (list (nth 1 names) (nth 0 names)
                                   (nth 2 names)))))))

(ert-deftest corral-core-test-preferred-nil-or-unknown-keeps-order ()
  "A nil or non-candidate preference leaves the attention order."
  (dolist (fn (list nil (lambda () nil) (lambda () "nobody")))
    (corral-core-test--with-clean-registry
      (corral-core-test--picker-with-preferred fn
        (should (equal focused "pb"))
        (should (equal offered names))))))

(ert-deftest corral-core-test-switch-to-attention-errors-when-alone ()
  "With no OTHER session than the current one, switching is a
`user-error', not a crash."
  (corral-core-test--with-clean-registry
    (let ((only (mk "only")))
      (corral-core-test--register-with-state "p-only" only 'idle)
      (with-current-buffer only
        (should-error (corral-switch-to-attention) :type 'user-error)))))

(ert-deftest corral-core-test-switch-to-attention-errors-with-no-sessions ()
  "With no sessions at all, switching is a `user-error'."
  (corral-core-test--with-clean-registry
    (should-error (corral-switch-to-attention) :type 'user-error)))

;;; Session minor mode

(ert-deftest corral-core-test-session-mode-auto-enabled-on-register ()
  "`corral--register' turns on the buffer-local `corral-session-mode'
in the session buffer."
  (corral-core-test--with-clean-registry
    (let ((b (mk "p1")))
      (corral-core-test--register-with-state "p1" b 'idle)
      (with-current-buffer b
        (should corral-session-mode)
        ;; Buffer-local, not global.
        (should (local-variable-p 'corral-session-mode))))))

(ert-deftest corral-core-test-session-mode-not-global ()
  "`corral-session-mode' is off in an unrelated buffer -- it is
buffer-local, enabled only where corral turns it on."
  (corral-core-test--with-clean-registry
    (let ((b (mk "p1")))
      (corral-core-test--register-with-state "p1" b 'idle))
    (with-temp-buffer
      (should-not corral-session-mode))))

(ert-deftest corral-core-test-session-mode-binds-switch-to-attention ()
  "The mode map binds `corral-switch-to-attention'."
  (corral-core-test--with-clean-registry
    (let ((b (mk "p1")))
      (corral-core-test--register-with-state "p1" b 'idle)
      (with-current-buffer b
        (should (eq (key-binding (kbd "C-c C-SPC"))
                    'corral-switch-to-attention))))))

(ert-deftest corral-core-test-session-directory-resolves-symlink ()
  "A session reached through a symlink reports the real path with a slash."
  (corral-core-test--with-clean-registry
    (let* ((root (file-truename (make-temp-file "corral-dir" t)))
           (real (expand-file-name "real" root))
           (link (expand-file-name "link" root)))
      (unwind-protect
          (progn
            (make-directory real)
            (make-symbolic-link real link)
            (let ((b (mk "s")))
              (with-current-buffer b (setq default-directory (concat link "/")))
              (corral-core-test--register-with-state "s" b 'idle)
              (should (equal (corral-session-directory "s")
                             (file-name-as-directory real)))
              (should (eq (corral-session-get "s" :buffer) b))
              (should (eq (corral-session-get "s" :state) 'idle))
              (should (eq (corral-session-get "s" :harness) 'claude))))
        (delete-directory root t)))))

(ert-deftest corral-core-test-session-accessors-nil-when-gone ()
  "A killed buffer or unknown pane-id yields nil and drops out of the list."
  (corral-core-test--with-clean-registry
    (let ((live (mk "live")) (dead (mk "dead")))
      (corral-core-test--register-with-state "live" live 'idle)
      (corral-core-test--register-with-state "dead" dead 'idle)
      (kill-buffer dead)
      (should-not (corral-session-directory "dead"))
      (should-not (corral-session-directory "nope"))
      (should-not (corral-session-get "nope" :buffer))
      (should (equal (mapcar #'car (corral-live-sessions)) '("live"))))))

(ert-deftest corral-core-test-real-name-remote-is-lexical ()
  "A remote name is expanded lexically, a `~' one kept, with no process."
  (let ((before (process-list)))
    (should (equal (corral--real-name "/ssh:h:/a/../b") "/ssh:h:/b"))
    (should (equal (corral--real-name "/ssh:h:~/b") "/ssh:h:~/b"))
    (should (equal (process-list) before))))

(ert-deftest corral-core-test-session-directory-of-stored-or-computed ()
  "A stored `:directory' wins; without one the buffer's real directory."
  (let* ((root (file-truename (make-temp-file "corral-dir" t)))
         (b (generate-new-buffer " corral-dir-of")))
    (unwind-protect
        (progn
          (with-current-buffer b (setq default-directory root))
          (should (equal (corral-session-directory-of
                          (list :buffer b :directory "/ssh:h:/p/"))
                         "/ssh:h:/p/"))
          (should (equal (corral-session-directory-of (list :buffer b))
                         (file-name-as-directory root)))
          (kill-buffer b)
          (should-not (corral-session-directory-of (list :buffer b)))
          (should-not (corral-session-directory-of
                       (list :buffer b :directory "/ssh:h:/p/"))))
      (when (buffer-live-p b) (kill-buffer b))
      (delete-directory root t))))

(ert-deftest corral-core-test-entry-point-loads-every-feature ()
  (require 'corral)
  (dolist (feature '(corral-comments corral-owner corral-send))
    (should (featurep feature))))

(ert-deftest corral-core-test-version-reads-the-header ()
  (require 'corral)
  (should (string-match-p "\\`[0-9]+\\.[0-9]+\\.[0-9]+\\'" (corral-version))))

(provide 'corral-core-tests)
;;; corral-core-tests.el ends here
