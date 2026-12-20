;;; corral-persist.el --- remembered remote sessions and the link watch -*- lexical-binding: t; -*-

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

;; Keeps remote sessions on a host with a persistence tool (see
;; `corral-persist-tools') alive across a dropped link and an Emacs
;; restart.
;;
;; Every such session is remembered in `corral-remote-sessions-file',
;; rewritten when one opens, is renamed or is killed.  Closing Emacs
;; leaves the file as it is, so `corral-recover-sessions', called
;; interactively in the next Emacs, offers those sessions to reopen.
;; Killing a session's buffer ends the harness on its host.
;;
;; Before each scrape tick, the link watch reads whether the local
;; shell of each such session still has its ssh child.  When ssh is
;; gone the session shows `disconnected' and is reattached in the same
;; buffer, retrying at `corral-reattach-intervals'.  Every call to the
;; host runs in the background with BatchMode, so nothing waits on the
;; network and no password prompt can appear.
;;
;; A remote session launched at a `~' directory has it resolved once,
;; in the background, to the absolute path its host reports, so it can
;; own files there.  When that fails the directory stays at `~' and the
;; session owns files only by assignment.
;;
;; Core and harness never require this file: it observes
;; `corral-session-change-hook', `corral-scrape-before-tick-hook' and
;; `corral-recover-interactive-hook', and sets
;; `corral-adopt-remote-function'.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'corral-core)
(require 'corral-harness)
(require 'corral-remote)
(require 'corral-scrape)
(require 'corral-vterm)

(defcustom corral-remote-sessions-file
  (locate-user-emacs-file "corral-remote-sessions.eld")
  "File remembering the open remote sessions, for `corral-recover-sessions'.
Only sessions on a host whose persistence tool keeps the harness
alive are written here.  Bind it to another file in a test Emacs, or
that Emacs overwrites your remembered sessions."
  :type 'file
  :group 'corral)

(defconst corral-persist--default-intervals '(2 5 10 30 60)
  "Fallback for an invalid `corral-reattach-intervals'.")

(defcustom corral-reattach-intervals '(2 5 10 30 60)
  "Seconds between reattach attempts after a link drops.
The last value repeats.  The sequence starts over once a session has
stayed attached for a minute."
  :type '(repeat number)
  :group 'corral)

(defvar corral-persist-run-function #'corral-persist--run
  "Function running a command on a host in the background.
It is called with TARGET, an ssh destination, COMMAND, a remote shell
command, and CALLBACK, called later with the exit code and the
trimmed standard output.")

(defvar corral-persist-child-function #'corral-persist--children-p
  "Function of a process id, non-nil when that process has a child.")

(defvar corral-persist--remembered nil
  "Remembered remote sessions, a list of entry plists.")

(defvar corral-persist--loaded nil
  "Non-nil once `corral-remote-sessions-file' has been read.")

(defvar corral-persist--written nil
  "Text last read from or written to `corral-remote-sessions-file'.")

(defvar corral-persist--timers (make-hash-table :test 'equal)
  "Pane-id to the pending check or retry timer of that session.")

(defconst corral-persist--confirm-tries 5
  "Times a launch check is repeated before giving up on a session.")

(defconst corral-persist--confirm-delay 2
  "Seconds between launch checks.")

(defconst corral-persist--attach-timeout 15
  "Seconds a typed reattach has to start ssh before it counts as failed.")

(defconst corral-persist--steady 60
  "Seconds attached after which the reattach intervals start over.")

;;;; The sessions file

(defun corral-persist--valid-p (entry)
  "Return non-nil when ENTRY is a well-formed remembered session."
  (and (plistp entry)
       (stringp (plist-get entry :persist-name))
       (stringp (plist-get entry :host))
       (string-or-null-p (plist-get entry :user))
       (stringp (plist-get entry :directory))
       (let ((harness (plist-get entry :harness)))
         (and harness (symbolp harness)))
       (string-or-null-p (plist-get entry :variant))
       (stringp (plist-get entry :suffix))
       (let ((persist (plist-get entry :persist)))
         (or (stringp persist) (and (consp persist) (plistp persist))))))

(defun corral-persist--read ()
  "Return the entries of `corral-remote-sessions-file'.
A missing file has none.  An unreadable one is renamed with a `.bad'
suffix and has none; a malformed entry is dropped.  Both are
reported."
  (let ((file corral-remote-sessions-file))
    (when (file-exists-p file)
      (let ((data (condition-case nil
                      (with-temp-buffer
                        (insert-file-contents file)
                        (goto-char (point-min))
                        (let ((form (read (current-buffer))))
                          (if (proper-list-p form) form :bad)))
                    (error :bad))))
        (if (eq data :bad)
            (let ((bad (concat file ".bad")))
              (rename-file file bad t)
              (message "corral: %s is unreadable; moved to %s" file bad)
              nil)
          (cl-remove-if-not
           (lambda (entry)
             (or (corral-persist--valid-p entry)
                 (progn (message "corral: dropped a malformed entry from %s: %S"
                                 file entry)
                        nil)))
           data))))))

(defun corral-persist--text (entries)
  "Return the file text for ENTRIES."
  (let ((print-length nil) (print-level nil))
    (concat ";; corral remote sessions -*- lisp-data -*-\n("
            (mapconcat #'prin1-to-string entries "\n ")
            ")\n")))

(defun corral-persist--ensure-loaded ()
  "Read `corral-remote-sessions-file' unless it was read already."
  (unless corral-persist--loaded
    (setq corral-persist--remembered (corral-persist--read)
          corral-persist--written (corral-persist--text
                                   corral-persist--remembered)
          corral-persist--loaded t)))

(defun corral-persist--write ()
  "Write the remembered sessions when their text changed.
The file is replaced atomically and readable by its owner only."
  (let ((text (corral-persist--text corral-persist--remembered)))
    (unless (equal text corral-persist--written)
      (condition-case err
          (let* ((file (expand-file-name corral-remote-sessions-file))
                 (dir (file-name-directory file))
                 (coding-system-for-write 'utf-8-unix))
            (make-directory dir t)
            (let ((tmp (with-file-modes #o600
                         (make-temp-file (expand-file-name ".corral-sessions-" dir)
                                         nil nil text))))
              (set-file-modes tmp #o600)
              (rename-file tmp file t))
            (setq corral-persist--written text))
        (error (message "corral: could not write %s: %s"
                        corral-remote-sessions-file
                        (error-message-string err)))))))

(defun corral-persist--entry (session)
  "Return the remembered entry for SESSION, a session plist."
  (cl-loop for key in '(:persist-name :host :user :directory
                        :harness :variant :suffix :persist)
           append (list key (plist-get session key))))

(defun corral-persist--remote (entry)
  "Return the REMOTE plist of ENTRY for `corral--register'."
  (cl-loop for key in '(:host :user :directory :persist :persist-name)
           append (list key (plist-get entry key))))

(defun corral-persist--buffer-name (entry)
  "Return the buffer name of the session remembered by ENTRY."
  (corral--session-buffer-name (plist-get entry :harness)
                               (plist-get entry :variant)
                               (plist-get entry :suffix)
                               (plist-get entry :host)))

(defun corral-persist--find (name)
  "Return the tail of the remembered list whose head is entry NAME."
  (cl-member name corral-persist--remembered
             :key (lambda (entry) (plist-get entry :persist-name))
             :test #'equal))

(defun corral-persist--sync ()
  "Remember every live session on a persisting host and write the file.
An entry left by an earlier Emacs is kept.  Each such session's
buffer ends its harness when killed (see `corral-persist--on-kill')."
  (let ((sessions (cl-remove-if-not
                   (lambda (cell) (plist-get (cdr cell) :persist-name))
                   (corral-live-sessions))))
    (when sessions
      (corral-persist--ensure-loaded)
      (dolist (cell sessions)
        (let* ((entry (corral-persist--entry (cdr cell)))
               (tail (corral-persist--find (plist-get entry :persist-name))))
          (if tail
              (setcar tail entry)
            (setq corral-persist--remembered
                  (append corral-persist--remembered (list entry)))))
        (with-current-buffer (plist-get (cdr cell) :buffer)
          (add-hook 'kill-buffer-hook #'corral-persist--on-kill nil t)))
      (corral-persist--write))))

(defun corral-persist--forget (name)
  "Forget the remembered session NAME and write the file."
  (corral-persist--ensure-loaded)
  (when (corral-persist--find name)
    (setq corral-persist--remembered
          (cl-remove name corral-persist--remembered
                     :key (lambda (entry) (plist-get entry :persist-name))
                     :test #'equal))
    (corral-persist--write)))

;;;; Background commands on a host

(defun corral-persist--run (target command callback)
  "Run COMMAND on ssh destination TARGET in the background.
Call CALLBACK with the exit code and the trimmed standard output.
ssh runs with BatchMode, so it fails rather than prompt."
  (let* ((out (generate-new-buffer " *corral-persist*"))
         (err (generate-new-buffer " *corral-persist-stderr*"))
         (proc (make-process
                :name "corral-persist"
                :buffer out
                :stderr err
                :command (list "ssh" "-o" "BatchMode=yes" "-o" "ConnectTimeout=10"
                               target command)
                :connection-type 'pipe
                :noquery t
                :sentinel
                (lambda (p _event)
                  (unless (process-live-p p)
                    (let ((code (process-exit-status p))
                          (text (with-current-buffer out
                                  (string-trim (buffer-string)))))
                      (kill-buffer out)
                      (when (buffer-live-p err)
                        (let ((ep (get-buffer-process err)))
                          (when ep (delete-process ep)))
                        (kill-buffer err))
                      (funcall callback code text)))))))
    (let ((ep (get-buffer-process err)))
      (when ep (set-process-query-on-exit-flag ep nil)))
    (process-send-eof proc)
    proc))

(defun corral-persist--tool (session)
  "Return the template plist keeping SESSION alive, or nil.
A tool no longer in `corral-persist-tools' is reported and gives nil."
  (condition-case err
      (corral-remote-persist-resolve (plist-get session :persist)
                                     (plist-get session :host))
    (user-error (message "corral: %s" (error-message-string err)) nil)))

;;;; Ending a session

(defun corral-persist--on-kill ()
  "End the current buffer's remote session on its host and forget it.
Run from the buffer's `kill-buffer-hook', so exiting Emacs, which
kills no buffer one by one, keeps every remembered session."
  (let* ((id corral--pane-id)
         (proc (get-buffer-process (current-buffer)))
         (session (or (and id (gethash id corral--sessions))
                      (and proc (corral--process-remote proc))))
         (name (plist-get session :persist-name))
         (host (plist-get session :host)))
    (when id (corral-persist--cancel id))
    (when name
      (corral-persist--forget name)
      (let ((tool (corral-persist--tool session)))
        (when tool
          (funcall corral-persist-run-function
                   (corral-remote-ssh-target session)
                   (corral-remote-expand (plist-get tool :kill) name "")
                   (lambda (code _out)
                     (unless (eql code 0)
                       (message "corral: could not end %s on %s (exit %s); \
it may still be running there" name host code)))))))))

;;;; Resolving a `~' directory

(defun corral-persist--home-p (session)
  "Return non-nil when SESSION's stored directory starts with `~'."
  (let ((dir (plist-get session :directory)))
    (and dir (string-prefix-p "~" (or (file-remote-p dir 'localname) "")))))

(defun corral-persist--resolved (pane-id dir code out)
  "Store OUT as the directory of PANE-ID when CODE is 0 and OUT absolute.
DIR is the `~' directory the command ran in; a session whose directory
changed since is left alone."
  (let ((session (gethash pane-id corral--sessions)))
    (when (and session (eql code 0)
               (equal (plist-get session :directory) dir)
               (string-match-p "\\`/[^\n]*\\'" out))
      (let ((resolved (concat (file-remote-p dir) (file-name-as-directory out)))
            (proc (get-buffer-process (plist-get session :buffer))))
        (corral-persist--put pane-id :directory resolved)
        (when proc (process-put proc 'corral-directory resolved))
        (corral-persist--sync)))))

(defun corral-persist--resolve-home (&rest _)
  "Resolve once, in the background, each remote session directory at `~'.
Only its host can expand `~', and ownership needs the real directory.
On failure the directory stays as is.  Run from
`corral-session-change-hook'."
  (pcase-dolist (`(,pane-id . ,session) (corral-live-sessions))
    (when (and (plist-get session :host)
               (not (plist-get session :resolving))
               (corral-persist--home-p session))
      (let ((dir (plist-get session :directory)))
        (corral-persist--put pane-id :resolving t)
        (funcall corral-persist-run-function
                 (corral-remote-ssh-target session)
                 (format "cd %s && pwd"
                         (corral-remote--cd-word
                          (directory-file-name (file-remote-p dir 'localname))))
                 (lambda (code out)
                   (corral-persist--resolved pane-id dir code out)))))))

;;;; Recovery after a restart and adoption

(defun corral-persist--live-names ()
  "Return the persistent names of the live sessions."
  (delq nil (mapcar (lambda (cell) (plist-get (cdr cell) :persist-name))
                    (corral-live-sessions))))

(defun corral-persist--reopen (entry tool)
  "Open a new buffer reattaching to the session of ENTRY kept by TOOL."
  (let* ((name (plist-get entry :persist-name))
         (harness (plist-get entry :harness)))
    (cond
     ((member name (corral-persist--live-names))
      (message "corral: %s is already open" name))
     ((not (corral-harness-get harness))
      (message "corral: no harness `%s' is loaded; %s stays listed"
               harness name))
     (t
      (let ((pane-id (corral--spawn-session
                      (generate-new-buffer-name (corral-persist--buffer-name entry))
                      (expand-file-name "~/")
                      harness
                      (plist-get entry :variant)
                      (plist-get entry :suffix)
                      (corral-remote-attach-command entry tool name)
                      (corral-persist--remote entry))))
        (pop-to-buffer (corral-session-get pane-id :buffer)))))))

(defun corral-persist--recover (entry)
  "Check that the session of ENTRY still runs, then reopen it.
The check runs in the background; its outcome is reported."
  (let ((name (plist-get entry :persist-name))
        (host (plist-get entry :host))
        (tool (corral-persist--tool entry)))
    (if (not tool)
        (message "corral: %s has no persistence tool to reattach with; \
it stays listed" name)
      (message "Checking %s on %s..." name host)
      (funcall corral-persist-run-function
               (corral-remote-ssh-target entry)
               (corral-remote-expand (plist-get tool :exists) name "")
               (lambda (code _out)
                 (pcase code
                   (0 (corral-persist--reopen entry tool))
                   (255 (message "corral: %s is unreachable; %s stays listed"
                                 host name))
                   (_ (message "corral: %s no longer exists on %s" name host)
                      (corral-persist--forget name))))))))

(defun corral-persist-offer ()
  "Offer to reopen a remembered remote session that has no buffer.
Each is listed by its buffer name and remote directory.  The picked
one is checked on its host in the background and, when it still
runs, reattached in a new buffer."
  (corral-persist--ensure-loaded)
  (let* ((live (corral-persist--live-names))
         (candidates nil))
    (dolist (entry corral-persist--remembered)
      (unless (member (plist-get entry :persist-name) live)
        (let ((label (format "%s  %s" (corral-persist--buffer-name entry)
                             (or (file-remote-p (plist-get entry :directory)
                                                'localname)
                                 (plist-get entry :directory)))))
          (when (assoc label candidates)
            (setq label (format "%s [%s]" label (plist-get entry :persist-name))))
          (push (cons label entry) candidates))))
    (setq candidates (nreverse candidates))
    (if (null candidates)
        (message "No remote session to recover")
      (let ((choice (condition-case nil
                        (completing-read "Recover remote session: "
                                         candidates nil t)
                      (quit nil))))
        (if (assoc choice candidates)
            (corral-persist--recover (cdr (assoc choice candidates)))
          (message "No remote session to recover"))))))

(defun corral-persist--adopt-entry (host base-name)
  "Return the REMOTE plist remembered for buffer BASE-NAME on HOST, or nil.
BASE-NAME is the buffer name without its stars and `@HOST'.  An entry
whose session is not open is preferred."
  (corral-persist--ensure-loaded)
  (let* ((live (corral-persist--live-names))
         (matches (cl-remove-if-not
                   (lambda (entry)
                     (and (equal (plist-get entry :host) host)
                          (equal (car (corral--split-host
                                       (corral-persist--buffer-name entry)))
                                 base-name)))
                   corral-persist--remembered))
         (entry (or (cl-find-if-not
                     (lambda (e) (member (plist-get e :persist-name) live))
                     matches)
                    (car matches))))
    (and entry (corral-persist--remote entry))))

;;;; The link watch

(defun corral-persist--children-p (pid)
  "Return non-nil when process PID has a child, read from /proc."
  (let ((file (format "/proc/%d/task/%d/children" pid pid)))
    (and (file-readable-p file)
         (with-temp-buffer
           (insert-file-contents-literally file)
           (string-match-p "[0-9]" (buffer-string))))))

(defun corral-persist--put (pane-id &rest pairs)
  "Set the runtime keys and values PAIRS on session PANE-ID."
  (let ((session (gethash pane-id corral--sessions)))
    (when session
      (while pairs
        (setq session (plist-put session (pop pairs) (pop pairs))))
      (puthash pane-id session corral--sessions))))

(defun corral-persist--cancel (pane-id)
  "Cancel the pending timer of session PANE-ID, if any."
  (let ((timer (gethash pane-id corral-persist--timers)))
    (when timer
      (cancel-timer timer)
      (remhash pane-id corral-persist--timers))))

(defun corral-persist--schedule (pane-id delay function)
  "Call FUNCTION with PANE-ID after DELAY seconds, replacing its timer."
  (corral-persist--cancel pane-id)
  (puthash pane-id
           (run-at-time delay nil
                        (lambda ()
                          (remhash pane-id corral-persist--timers)
                          (funcall function pane-id)))
           corral-persist--timers))

(defun corral-persist--intervals ()
  "Return `corral-reattach-intervals', or the default when it is invalid."
  (let ((intervals corral-reattach-intervals))
    (if (and (consp intervals) (proper-list-p intervals)
             (cl-every (lambda (n) (and (numberp n) (> n 0))) intervals))
        intervals
      (message "corral: `corral-reattach-intervals' must be a list of \
positive numbers; using %S" corral-persist--default-intervals)
      corral-persist--default-intervals)))

(defun corral-persist--next-delay (pane-id)
  "Return the next reattach delay of session PANE-ID and advance it."
  (let* ((intervals (corral-persist--intervals))
         (index (or (corral-session-get pane-id :retry) 0)))
    (corral-persist--put pane-id :retry (1+ index))
    (nth (min index (1- (length intervals))) intervals)))

(defun corral-persist--child-p (session)
  "Return non-nil when the local shell of SESSION has a child."
  (let ((proc (get-buffer-process (plist-get session :buffer))))
    (and proc (process-id proc)
         (funcall corral-persist-child-function (process-id proc)))))

(defun corral-persist--check (pane-id kind)
  "Run the `:exists' check of session PANE-ID in the background.
KIND is `confirm' after a launch or `reattach' after a drop.  At most
one check per session runs at a time."
  (let* ((session (gethash pane-id corral--sessions))
         (tool (and session (corral-persist--tool session))))
    (cond
     ((not session))
     ((not tool) (corral-persist--put pane-id :link 'unconfirmed))
     ((not (plist-get session :checking))
      (corral-persist--put pane-id :checking t)
      (funcall corral-persist-run-function
               (corral-remote-ssh-target session)
               (corral-remote-expand (plist-get tool :exists)
                                     (plist-get session :persist-name) "")
               (lambda (code _out)
                 (corral-persist--put pane-id :checking nil)
                 (corral-persist--checked pane-id kind code)))))))

(defun corral-persist--confirm-again (pane-id)
  "Repeat the launch check of session PANE-ID while it is confirming."
  (when (eq (corral-session-get pane-id :link) 'confirming)
    (corral-persist--check pane-id 'confirm)))

(defun corral-persist--retry (pane-id)
  "Check session PANE-ID again while its link is down."
  (when (eq (corral-session-get pane-id :link) 'down)
    (corral-persist--check pane-id 'reattach)))

(defun corral-persist--attach-timed-out (pane-id)
  "Give up on a reattach of PANE-ID that started no ssh, and retry later."
  (let ((session (gethash pane-id corral--sessions)))
    (when (and session (eq (plist-get session :link) 'attaching)
               (not (corral-persist--child-p session)))
      (corral-persist--put pane-id :link 'down)
      (corral-persist--schedule pane-id (corral-persist--next-delay pane-id)
                                #'corral-persist--retry))))

(defun corral-persist--attach (pane-id session tool)
  "Type the reattach of SESSION PANE-ID, kept by TOOL, into its buffer."
  (corral-persist--put pane-id :link 'attaching)
  (corral--vterm-send-command
   (plist-get session :buffer)
   (concat "\C-u" (corral-remote-attach-command
                   session tool (plist-get session :persist-name))))
  (corral-persist--schedule pane-id corral-persist--attach-timeout
                            #'corral-persist--attach-timed-out))

(defun corral-persist--ended (pane-id session)
  "Mark SESSION, PANE-ID, as ended on its host: idle, forgotten, unwatched."
  (let ((name (plist-get session :persist-name))
        (proc (get-buffer-process (plist-get session :buffer))))
    (corral-persist--cancel pane-id)
    (corral-persist--put pane-id :link 'ended :persist-name nil)
    (when proc (process-put proc 'corral-persist-name nil))
    (corral-persist--forget name)
    (corral--set-state pane-id 'idle)))

(defun corral-persist--checked (pane-id kind code)
  "Act on exit CODE of the KIND check of session PANE-ID.
A result that no longer matches the session's link is ignored."
  (let ((session (gethash pane-id corral--sessions)))
    (when (and session (buffer-live-p (plist-get session :buffer)))
      (pcase (list kind (plist-get session :link) code)
        (`(confirm confirming 0)
         (corral-persist--put pane-id :link 'up :retry 0
                              :up-since (current-time)))
        (`(confirm confirming 255)
         (corral-persist--put pane-id :link 'unconfirmed))
        (`(confirm confirming ,_)
         (let ((tries (or (plist-get session :retry) 0)))
           (if (and (< tries corral-persist--confirm-tries)
                    (corral-persist--child-p session))
               (progn
                 (corral-persist--put pane-id :retry (1+ tries))
                 (corral-persist--schedule pane-id corral-persist--confirm-delay
                                           #'corral-persist--confirm-again))
             (corral-persist--put pane-id :link 'unconfirmed))))
        (`(reattach down 0)
         (let ((tool (corral-persist--tool session)))
           (if tool
               (corral-persist--attach pane-id session tool)
             (corral-persist--put pane-id :link 'unconfirmed))))
        (`(reattach down 255)
         (corral-persist--schedule pane-id (corral-persist--next-delay pane-id)
                                   #'corral-persist--retry))
        (`(reattach down ,_)
         (corral-persist--ended pane-id session))))))

(defun corral-persist--watch-session (pane-id session)
  "Advance the link of SESSION, PANE-ID, by whether its ssh child lives."
  (pcase (list (plist-get session :link) (and (corral-persist--child-p session) t))
    ('(nil t)
     (corral-persist--put pane-id :link 'confirming :retry 0)
     (corral-persist--check pane-id 'confirm))
    ('(confirming nil)
     (corral-persist--cancel pane-id)
     (corral-persist--put pane-id :link nil))
    ('(up t)
     (when (time-less-p (time-add (plist-get session :up-since)
                                  corral-persist--steady)
                        (current-time))
       (corral-persist--put pane-id :retry 0)))
    ('(up nil)
     (corral-persist--put pane-id :link 'down)
     (corral--set-state pane-id 'disconnected)
     (corral-persist--check pane-id 'reattach))
    ('(attaching t)
     (corral-persist--cancel pane-id)
     (corral-persist--put pane-id :link 'up :up-since (current-time))
     (corral--set-state pane-id 'unknown))))

(defun corral-persist--watch ()
  "Watch the link of every live session on a persisting host.
Run from `corral-scrape-before-tick-hook'.  It reads /proc only; any
call to a host runs in the background."
  (pcase-dolist (`(,pane-id . ,session) (corral-live-sessions))
    (when (plist-get session :persist-name)
      (condition-case err
          (corral-persist--watch-session pane-id session)
        (error (message "corral: link watch of %s failed: %s"
                        pane-id (error-message-string err)))))))

(defun corral-persist-unload-function ()
  "Cancel every timer and remove every hook of corral-persist.
Called by `unload-feature', which runs `corral-reload-from-source'."
  (maphash (lambda (_id timer) (cancel-timer timer)) corral-persist--timers)
  (clrhash corral-persist--timers)
  (remove-hook 'corral-session-change-hook #'corral-persist--sync)
  (remove-hook 'corral-session-change-hook #'corral-persist--resolve-home)
  (remove-hook 'corral-scrape-before-tick-hook #'corral-persist--watch)
  (remove-hook 'corral-recover-interactive-hook #'corral-persist-offer)
  (when (eq corral-adopt-remote-function #'corral-persist--adopt-entry)
    (setq corral-adopt-remote-function nil))
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (remove-hook 'kill-buffer-hook #'corral-persist--on-kill t)))
  nil)

(add-hook 'corral-session-change-hook #'corral-persist--sync)
(add-hook 'corral-session-change-hook #'corral-persist--resolve-home)
(add-hook 'corral-scrape-before-tick-hook #'corral-persist--watch)
(add-hook 'corral-recover-interactive-hook #'corral-persist-offer)
(setq corral-adopt-remote-function #'corral-persist--adopt-entry)

(provide 'corral-persist)
;;; corral-persist.el ends here
