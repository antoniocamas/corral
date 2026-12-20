;;; corral-persist-tests.el --- ERT tests for corral-persist.el -*- lexical-binding: t; -*-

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

;; The remembered-sessions file, recovery after a restart, ending on
;; kill, adoption, and the link watch with its checks and retries.
;; No ssh runs: `corral-persist-run-function' records each call and the
;; test answers it; `corral-persist-child-function' and `run-at-time'
;; are replaced, and the watch is driven by hand.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)

(let ((root (expand-file-name ".."
                              (file-name-directory
                               (or load-file-name buffer-file-name
                                   default-directory)))))
  (add-to-list 'load-path root))

(require 'corral-persist)

;; Loading this file hooks every test in the batch, so no test may reach
;; the real sessions file or a host.
(setq corral-remote-sessions-file
      (make-temp-file "corral-persist-suite" nil ".eld")
      corral-persist-run-function #'ignore
      corral-persist-child-function #'ignore)
(delete-file corral-remote-sessions-file)

(corral-harness-register
 (make-corral-harness :id 'cpt :abbrev "cpt" :strategy 'scrape
                      :classifier #'ignore))

(defconst corral-persist-test--tmux
  (cdr (assoc "tmux" (eval (car (get 'corral-persist-tools 'standard-value)))))
  "The shipped tmux entry.")

(defmacro corral-persist-test--with-env (&rest body)
  "Run BODY against a temp sessions file, an empty registry and fakes.
In BODY: `runs' holds (TARGET COMMAND CALLBACK) calls, newest first;
`timers' holds (DELAY . FUNCTION), newest first; `sent' the typed
lines; `messages' the messages.  `mk' makes a session, `child' sets
whether its shell has a child, `answer' replies to the newest run and
`fire' calls the newest timer's function."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "corral-persist-test" t))
          (corral-remote-sessions-file (expand-file-name "sessions.eld" dir))
          (corral-persist--remembered nil)
          (corral-persist--loaded nil)
          (corral-persist--written nil)
          (corral-persist--timers (make-hash-table :test 'equal))
          (corral--sessions (make-hash-table :test 'equal))
          (corral-session-change-hook (list #'corral-persist--sync))
          (corral-persist-tools (list (cons "tmux" corral-persist-test--tmux)
                                      '("none")))
          (corral-reattach-intervals '(2 5 10 30 60))
          (corral-auto-show-panel nil)
          (runs nil) (timers nil) (sent nil) (messages nil)
          (children (make-hash-table))
          (bufs nil)
          (corral-persist-run-function
           (lambda (target command callback)
             (push (list target command callback) runs)))
          (corral-persist-child-function
           (lambda (pid) (gethash pid children))))
     (cl-letf (((symbol-function 'run-at-time)
                (lambda (delay _repeat function &rest _)
                  (push (cons delay function) timers)
                  (timer-create)))
               ((symbol-function 'corral--vterm-send-command)
                (lambda (_buffer line) (push line sent)))
               ((symbol-function 'message)
                (lambda (fmt &rest args)
                  (push (apply #'format fmt args) messages))))
       (cl-flet* ((mk (id &optional host name suffix)
                    (let* ((b (generate-new-buffer (format " *cpt-%s*" id)))
                           (p (start-process (format "cpt-%s" id) b "sleep" "60")))
                      (set-process-query-on-exit-flag p nil)
                      (push b bufs)
                      (corral--register
                       id b 'cpt nil (or suffix "proj")
                       (and host (list :host host
                                       :directory (format "/ssh:%s:/home/me/proj/" host)
                                       :persist (and name "tmux")
                                       :persist-name name)))
                      b))
                  (child (id value)
                    (puthash (process-id (get-buffer-process
                                          (corral-session-get id :buffer)))
                             value children))
                  (answer (code)
                    (let ((run (pop runs)))
                      (funcall (nth 2 run) code "")))
                  (fire ()
                    (funcall (cdr (pop timers))))
                  (link (id) (corral-session-get id :link))
                  (file-entries ()
                    (and (file-exists-p corral-remote-sessions-file)
                         (with-temp-buffer
                           (insert-file-contents corral-remote-sessions-file)
                           (read (current-buffer))))))
         (unwind-protect (progn ,@body)
           (dolist (b bufs)
             (when (buffer-live-p b)
               (with-current-buffer b
                 (remove-hook 'kill-buffer-hook #'corral-persist--on-kill t))
               (kill-buffer b)))
           (delete-directory dir t))))))

(defun corral-persist-test--write-file (file entries)
  "Write ENTRIES to sessions FILE as `corral-persist--text' would."
  (with-temp-file file (insert (corral-persist--text entries))))

(defun corral-persist-test--entry (name &rest overrides)
  "A remembered entry NAME on remote-host, with OVERRIDES applied."
  (let ((entry (list :persist-name name :host "remote-host" :user nil
                     :directory "/ssh:remote-host:/home/me/proj/"
                     :harness 'cpt :variant nil :suffix "proj"
                     :persist "tmux")))
    (while overrides
      (setq entry (plist-put entry (pop overrides) (pop overrides))))
    entry))

;;;; Writing

(ert-deftest corral-persist-test-writes-a-persisting-session ()
  (corral-persist-test--with-env
    (mk "p1" "remote-host" "corral-proj-aaaaaa")
    (should (equal (file-entries)
                   (list (corral-persist-test--entry "corral-proj-aaaaaa"))))
    (should (= (file-modes corral-remote-sessions-file) #o600))))

(ert-deftest corral-persist-test-skips-none-and-local-sessions ()
  (corral-persist-test--with-env
    (mk "p1" "bash-host" nil)
    (mk "p2")
    (corral--set-state "p2" 'working)
    (should-not (file-exists-p corral-remote-sessions-file))))

(ert-deftest corral-persist-test-state-change-does-not-rewrite ()
  (corral-persist-test--with-env
    (mk "p1" "remote-host" "corral-proj-aaaaaa")
    (let ((old (time-subtract (current-time) 100)))
      (set-file-times corral-remote-sessions-file old)
      (corral--set-state "p1" 'working)
      (corral--set-state "p1" 'disconnected)
      (should (time-equal-p
               (file-attribute-modification-time
                (file-attributes corral-remote-sessions-file))
               old)))))

(ert-deftest corral-persist-test-rename-rewrites-suffix ()
  (corral-persist-test--with-env
    (mk "p1" "remote-host" "corral-proj-aaaaaa")
    (corral--rename-session "p1" "api")
    (should (equal (plist-get (car (file-entries)) :suffix) "api"))
    (should (equal (plist-get (car (file-entries)) :persist-name)
                   "corral-proj-aaaaaa"))))

(ert-deftest corral-persist-test-load-before-write-keeps-old-entries ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-old-111111")))
    (mk "p1" "remote-host" "corral-proj-aaaaaa")
    (should (equal (mapcar (lambda (e) (plist-get e :persist-name)) (file-entries))
                   '("corral-old-111111" "corral-proj-aaaaaa")))))

;;;; Forgetting and ending

(ert-deftest corral-persist-test-kill-forgets-and-ends ()
  (corral-persist-test--with-env
    (let ((b (mk "p1" "remote-host" "corral-proj-aaaaaa")))
      (kill-buffer b)
      (should (equal (file-entries) nil))
      (should (equal (butlast (car runs))
                     '("remote-host"
                       "tmux -L corral kill-session -t corral-proj-aaaaaa")))
      (answer 0)
      (should-not (cl-some (lambda (m) (string-search "could not end" m)) messages)))))

(ert-deftest corral-persist-test-failed-kill-messages ()
  (corral-persist-test--with-env
    (kill-buffer (mk "p1" "remote-host" "corral-proj-aaaaaa"))
    (answer 255)
    (should (cl-some (lambda (m)
                       (string-search "could not end corral-proj-aaaaaa on remote-host" m))
                     messages))))

(ert-deftest corral-persist-test-unkilled-buffers-keep-entries ()
  "Exiting Emacs kills no buffer one by one, so every entry stays."
  (corral-persist-test--with-env
    (mk "p1" "remote-host" "corral-proj-aaaaaa")
    (mk "p2" "bash-host" "corral-api-bbbbbb")
    (should (= (length (file-entries)) 2))
    (should-not runs)))

;;;; Recovery after a restart

(ert-deftest corral-persist-test-recover-from-lisp-never-prompts ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-proj-aaaaaa")))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (&rest _) (error "Prompted"))))
      (corral-recover-sessions))
    (should-not runs)))

(defmacro corral-persist-test--offering (pick &rest body)
  "Run BODY after an interactive recovery that picks with PICK.
PICK is a function of the candidate labels returning the choice.
`offered' holds the labels."
  (declare (indent 1))
  `(let (offered)
     (cl-letf (((symbol-function 'completing-read)
                (lambda (_prompt collection &rest _)
                  (setq offered (mapcar #'car collection))
                  (funcall ,pick offered)))
               ((symbol-function 'corral--vterm-spawn)
                (lambda (name _dir _env)
                  (car (push (generate-new-buffer name) bufs))))
               ((symbol-function 'pop-to-buffer) #'ignore))
       (call-interactively #'corral-recover-sessions)
       ,@body)))

(ert-deftest corral-persist-test-offer-lists-entries-without-a-session ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file
     (list (corral-persist-test--entry "corral-proj-aaaaaa")
           (corral-persist-test--entry "corral-api-bbbbbb" :suffix "api")))
    (mk "live" "remote-host" "corral-api-bbbbbb" "api")
    (corral-persist-test--offering #'car
      (should (equal offered '("*cpt-proj@remote-host*  /home/me/proj/")))
      (should (equal (butlast (car runs))
                     '("remote-host"
                       "tmux -L corral has-session -t corral-proj-aaaaaa"))))))

(ert-deftest corral-persist-test-offer-reopens-any-of-several ()
  "Picking the first of several offered sessions checks that one."
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file
     (list (corral-persist-test--entry "corral-proj-aaaaaa")
           (corral-persist-test--entry "corral-api-bbbbbb" :suffix "api")))
    (corral-persist-test--offering #'car
      (should (= (length offered) 2))
      (should (equal (butlast (car runs))
                     '("remote-host"
                       "tmux -L corral has-session -t corral-proj-aaaaaa"))))))

(ert-deftest corral-persist-test-offer-reopens-on-exit-0 ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-proj-aaaaaa")))
    (corral-persist-test--offering #'car
      (answer 0)
      (should (equal sent '("ssh -t remote-host 'tmux -L corral attach-session -t corral-proj-aaaaaa'")))
      (let* ((cell (car (corral-live-sessions)))
             (session (cdr cell)))
        (should (equal (buffer-name (plist-get session :buffer))
                       "*cpt-proj@remote-host*"))
        (should (eq (plist-get session :state) 'unknown))
        (should (equal (plist-get session :directory)
                       "/ssh:remote-host:/home/me/proj/"))
        (should (equal (plist-get session :persist-name) "corral-proj-aaaaaa"))
        (should (equal (plist-get session :suffix) "proj"))))))

(ert-deftest corral-persist-test-offer-keeps-unreachable ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-proj-aaaaaa")))
    (corral-persist-test--offering #'car
      (answer 255)
      (should-not (corral-live-sessions))
      (should (= (length (file-entries)) 1))
      (should (cl-some (lambda (m) (string-search "unreachable" m)) messages)))))

(ert-deftest corral-persist-test-offer-drops-ended ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-proj-aaaaaa")))
    (corral-persist-test--offering #'car
      (answer 1)
      (should-not (corral-live-sessions))
      (should (equal (file-entries) nil))
      (should (cl-some (lambda (m)
                         (string-search "corral-proj-aaaaaa no longer exists on remote-host" m))
                       messages)))))

(ert-deftest corral-persist-test-offer-reports-unresolvable-tool ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file
     (list (corral-persist-test--entry "corral-proj-aaaaaa" :persist "gone")))
    (corral-persist-test--offering #'car
      (should-not runs)
      (should (= (length (file-entries)) 1))
      (should (cl-some (lambda (m) (string-search "gone" m)) messages)))))

(ert-deftest corral-persist-test-offer-with-nothing-to-recover ()
  (corral-persist-test--with-env
    (corral-persist-test--offering (lambda (_) (error "Prompted"))
      (should-not offered)
      (should (member "No remote session to recover" messages)))))

;;;; Reading

(ert-deftest corral-persist-test-corrupt-file-is-moved-aside ()
  (corral-persist-test--with-env
    (with-temp-file corral-remote-sessions-file (insert "((:persist-name \"x\""))
    (corral-persist--ensure-loaded)
    (should-not corral-persist--remembered)
    (should (file-exists-p (concat corral-remote-sessions-file ".bad")))
    (should-not (file-exists-p corral-remote-sessions-file))
    (should (cl-some (lambda (m) (string-search "unreadable" m)) messages))))

(ert-deftest corral-persist-test-malformed-entry-is-dropped ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file
     (list (corral-persist-test--entry "corral-bad-111111" :host 42)
           (corral-persist-test--entry "corral-proj-aaaaaa")))
    (corral-persist--ensure-loaded)
    (should (equal (mapcar (lambda (e) (plist-get e :persist-name))
                           corral-persist--remembered)
                   '("corral-proj-aaaaaa")))
    (should (cl-some (lambda (m) (string-search "corral-bad-111111" m)) messages))))

;;;; Adopting

(defun corral-persist-test--adoptable (name pane-id)
  "A buffer NAME whose process carries CORRAL_PANE_ID PANE-ID."
  (let* ((b (generate-new-buffer name))
         (process-environment (cons (concat "CORRAL_PANE_ID=" pane-id)
                                    process-environment))
         (p (start-process "cpt-adopt" b "sleep" "60")))
    (set-process-query-on-exit-flag p nil)
    b))

(ert-deftest corral-persist-test-adopt-with-a-record ()
  (corral-persist-test--with-env
    (corral-persist-test--write-file
     corral-remote-sessions-file (list (corral-persist-test--entry "corral-proj-aaaaaa")))
    (let ((b (corral-persist-test--adoptable "*cpt-proj@remote-host*" "pane-a")))
      (push b bufs)
      (corral-adopt-buffer b)
      (should (eq (corral-session-get "pane-a" :harness) 'cpt))
      (should (equal (corral-session-get "pane-a" :suffix) "proj"))
      (should (equal (corral-session-get "pane-a" :host) "remote-host"))
      (should (equal (corral-session-get "pane-a" :directory)
                     "/ssh:remote-host:/home/me/proj/")))))

(ert-deftest corral-persist-test-adopt-without-a-record ()
  (corral-persist-test--with-env
    (let ((b (corral-persist-test--adoptable "*cpt-proj@remote-host*" "pane-a")))
      (push b bufs)
      (should-error (corral-adopt-buffer b) :type 'user-error)
      (should (= (hash-table-count corral--sessions) 0)))))

;;;; The link watch

(defun corral-persist-test--up (id)
  "Put session ID in link state `up', as after a confirmed launch."
  (corral-persist--put id :link 'up :retry 0 :up-since (current-time)))

(ert-deftest corral-persist-test-watch-new-session ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist--watch)
    (should-not (link "p"))
    (should-not runs)
    (child "p" t)
    (corral-persist--watch)
    (should (eq (link "p") 'confirming))
    (should (equal (butlast (car runs))
                   '("remote-host" "tmux -L corral has-session -t corral-proj-aaaaaa")))))

(ert-deftest corral-persist-test-confirm-outcomes ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--watch)
    (answer 0)
    (should (eq (link "p") 'up)))
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--watch)
    (answer 255)
    (should (eq (link "p") 'unconfirmed))))

(ert-deftest corral-persist-test-confirm-retries-then-gives-up ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--watch)
    (dotimes (_ 5)
      (answer 1)
      (should (eq (link "p") 'confirming))
      (should (= (car (car timers)) 2))
      (fire))
    (answer 1)
    (should (eq (link "p") 'unconfirmed))
    (should-not timers)))

(ert-deftest corral-persist-test-confirming-child-gone ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--watch)
    (child "p" nil)
    (corral-persist--watch)
    (should-not (link "p"))
    (answer 255)
    (should-not (link "p"))))

(ert-deftest corral-persist-test-failed-launch-never-disconnected ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral--set-state "p" 'idle)
    (child "p" t)
    (corral-persist--watch)
    (answer 255)
    (child "p" nil)
    (dotimes (_ 3) (corral-persist--watch))
    (should (eq (corral-session-get "p" :state) 'idle))
    (should-not runs)))

(ert-deftest corral-persist-test-unconfirmed-is-not-watched ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist--put "p" :link 'unconfirmed)
    (child "p" t)
    (corral-persist--watch)
    (child "p" nil)
    (corral-persist--watch)
    (should (eq (link "p") 'unconfirmed))
    (should-not runs)))

(ert-deftest corral-persist-test-drop-shows-disconnected-and-checks ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist-test--up "p")
    (child "p" nil)
    (corral-persist--watch)
    (should (eq (link "p") 'down))
    (should (eq (corral-session-get "p" :state) 'disconnected))
    (should (= (length runs) 1))
    (corral-persist--watch)
    (should (= (length runs) 1))))

(ert-deftest corral-persist-test-reattach-outcomes ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist-test--up "p")
    (corral-persist--watch)
    (answer 0)
    (should (eq (link "p") 'attaching))
    (should (equal sent (list (concat "\C-u" "ssh -t remote-host 'tmux -L corral attach-session -t corral-proj-aaaaaa'"))))
    (should (eq (corral-session-get "p" :state) 'disconnected))
    (child "p" t)
    (corral-persist--watch)
    (should (eq (link "p") 'up))
    (should (eq (corral-session-get "p" :state) 'unknown))
    (should (= (hash-table-count corral-persist--timers) 0)))
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist-test--up "p")
    (corral-persist--watch)
    (answer 1)
    (should (eq (corral-session-get "p" :state) 'idle))
    (should (equal (file-entries) nil))
    (should-not (corral-session-get "p" :persist-name))
    (child "p" t)
    (corral-persist--watch)
    (should-not runs)))

(ert-deftest corral-persist-test-attach-without-child-goes-down ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist-test--up "p")
    (corral-persist--watch)
    (answer 0)
    (should (= (car (car timers)) 15))
    (fire)
    (should (eq (link "p") 'down))
    (should (= (car (car timers)) 2))))

(ert-deftest corral-persist-test-worked-timeline ()
  "Drop, five unreachable checks, then reattach: delays 2 5 10 30 60 60."
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--watch)
    (answer 0)
    (child "p" nil)
    (corral-persist--watch)
    (let (delays)
      (dotimes (_ 6)
        (answer 255)
        (push (car (car timers)) delays)
        (should (eq (corral-session-get "p" :state) 'disconnected))
        (fire))
      (should (equal (nreverse delays) '(2 5 10 30 60 60))))
    (answer 0)
    (child "p" t)
    (corral-persist--watch)
    (should (eq (link "p") 'up))
    (should (eq (corral-session-get "p" :state) 'unknown))))

(ert-deftest corral-persist-test-retry-index-restarts-after-steady-up ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (child "p" t)
    (corral-persist--put "p" :link 'up :retry 3
                         :up-since (time-subtract (current-time) 30))
    (corral-persist--watch)
    (should (= (corral-session-get "p" :retry) 3))
    (corral-persist--put "p" :up-since (time-subtract (current-time) 61))
    (corral-persist--watch)
    (should (= (corral-session-get "p" :retry) 0))))

(ert-deftest corral-persist-test-one-check-at-a-time ()
  (corral-persist-test--with-env
    (mk "p" "remote-host" "corral-proj-aaaaaa")
    (corral-persist--put "p" :link 'down)
    (corral-persist--retry "p")
    (corral-persist--retry "p")
    (should (= (length runs) 1))))

(ert-deftest corral-persist-test-kill-cancels-timer ()
  (corral-persist-test--with-env
    (let ((b (mk "p" "remote-host" "corral-proj-aaaaaa")))
      (corral-persist-test--up "p")
      (corral-persist--watch)
      (answer 255)
      (should (gethash "p" corral-persist--timers))
      (kill-buffer b)
      (should (= (hash-table-count corral-persist--timers) 0)))))

(ert-deftest corral-persist-test-unload-function-cleans-up ()
  (corral-persist-test--with-env
    (let ((corral-scrape-before-tick-hook (list #'corral-persist--watch))
          (corral-recover-interactive-hook (list #'corral-persist-offer))
          (corral-adopt-remote-function #'corral-persist--adopt-entry)
          (b (mk "p" "remote-host" "corral-proj-aaaaaa")))
      (corral-persist--schedule "p" 5 #'ignore)
      (corral-persist-unload-function)
      (should (= (hash-table-count corral-persist--timers) 0))
      (should-not (memq #'corral-persist--sync corral-session-change-hook))
      (should-not corral-scrape-before-tick-hook)
      (should-not corral-recover-interactive-hook)
      (should-not corral-adopt-remote-function)
      (should-not (memq #'corral-persist--on-kill
                        (buffer-local-value 'kill-buffer-hook b))))))

(ert-deftest corral-persist-test-invalid-intervals-fall-back ()
  (corral-persist-test--with-env
    (dolist (bad '(nil (2 x) (0 5)))
      (let ((corral-reattach-intervals bad))
        (setq messages nil)
        (should (equal (corral-persist--intervals) '(2 5 10 30 60)))
        (should (cl-some (lambda (m) (string-search "corral-reattach-intervals" m))
                         messages))))))

;;; Resolving a `~' directory

(defmacro corral-persist-test--with-home (&rest body)
  "Run BODY in `corral-persist-test--with-env' with the `~' resolver hooked.
`home' (ID DIR) registers a persisting session on remote-host at DIR."
  (declare (indent 0))
  `(corral-persist-test--with-env
     (let ((corral-session-change-hook
            (list #'corral-persist--sync #'corral-persist--resolve-home)))
       (cl-flet ((home (id dir)
                   (let* ((b (generate-new-buffer (format " *cpt-%s*" id)))
                          (p (start-process (format "cpt-%s" id) b "sleep" "60")))
                     (set-process-query-on-exit-flag p nil)
                     (push b bufs)
                     (corral--register
                      id b 'cpt nil "proj"
                      (list :host "remote-host" :directory dir :persist "tmux"
                            :persist-name (concat "corral-proj-" id)))
                     b)))
         ,@body))))

(ert-deftest corral-persist-test-home-resolved-once ()
  (corral-persist-test--with-home
    (let ((b (home "p" "/ssh:remote-host:~/proj/")))
      (should (= (length runs) 1))
      (should (equal (butlast (car runs)) '("remote-host" "cd ~/proj && pwd")))
      (funcall (nth 2 (car runs)) 0 "/home/me/proj")
      (should (equal (corral-session-get "p" :directory)
                     "/ssh:remote-host:/home/me/proj/"))
      (should (equal (process-get (get-buffer-process b) 'corral-directory)
                     "/ssh:remote-host:/home/me/proj/"))
      (should (equal (plist-get (car (file-entries)) :directory)
                     "/ssh:remote-host:/home/me/proj/"))
      (corral--set-state "p" 'idle)
      (should (= (length runs) 1)))))

(ert-deftest corral-persist-test-home-kept-on-failure ()
  (dolist (answer '((1 . "") (255 . "") (0 . "proj") (0 . "~/proj")
                    (0 . "/a\n/b")))
    (corral-persist-test--with-home
      (let ((b (home "p" "/ssh:remote-host:~/proj/")))
        (funcall (nth 2 (car runs)) (car answer) (cdr answer))
        (should (equal (corral-session-get "p" :directory)
                       "/ssh:remote-host:~/proj/"))
        (should (equal (process-get (get-buffer-process b) 'corral-directory)
                       "/ssh:remote-host:~/proj/"))
        (should (equal (plist-get (car (file-entries)) :directory)
                       "/ssh:remote-host:~/proj/"))
        (corral--set-state "p" 'idle)
        (should (= (length runs) 1))))))

(ert-deftest corral-persist-test-absolute-directory-not-resolved ()
  (corral-persist-test--with-home
    (home "p" "/ssh:remote-host:/home/me/proj/")
    (corral--set-state "p" 'idle)
    (should-not runs)))

(ert-deftest corral-persist-test-resolve-home-is-hooked ()
  (should (memq #'corral-persist--resolve-home
                (default-value 'corral-session-change-hook))))

(provide 'corral-persist-tests)
;;; corral-persist-tests.el ends here
