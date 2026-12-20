;;; corral-send.el --- fill a session's prompt without submitting -*- lexical-binding: t; -*-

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

;; The only code that types into a session's prompt.  `corral-send--deliver'
;; checks the session and fills its prompt with a message in one synchronous
;; pass, then waits until the message shows up on the screen.  It never
;; submits: the reviewer reads the prompt and presses return.
;;
;; `corral-comment-send' builds the message from one session's pending
;; comments, hands it to `corral-send--deliver' and, only once it has
;; landed, removes those comments.
;;
;; Each entry names its file relative to the session's directory, or
;; as the session's machine sees it: a remote session gets the path on
;; its host, never a TRAMP name.  A remote file sent to a local session
;; carries the ssh command that reads it.  Building a message opens no
;; connection.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'corral-core)
(require 'corral-harness)
(require 'corral-vterm)
(require 'corral-scrape)
(require 'corral-comments)
(require 'corral-owner)
(require 'corral-remote)

(defvar corral-send--landing-timeout 20
  "Seconds `corral-send--await-landing' waits for the message to show.")

(defconst corral-send--landing-interval 0.3
  "Seconds between two looks at the screen while waiting for a landing.")

(defconst corral-send--placeholder-lines 8
  "Number of bottom non-empty lines searched for a collapsed paste.")

(defconst corral-send--text-margin 6
  "Lines added to the message length when searching for its full text.")

(defun corral-send--squeeze (text)
  "Return TEXT without any whitespace, so wrapping and indentation vanish."
  (replace-regexp-in-string "[[:space:] ]+" "" text))

(defun corral-send--line-count (message)
  "Return the number of lines of MESSAGE."
  (1+ (cl-count ?\n message)))

(defun corral-send--landed-p (tail message harness)
  "Return non-nil if MESSAGE shows in the prompt on screen TAIL.
Either its first and last non-empty lines both appear in full, or the
collapsed paste HARNESS draws for this many lines does.  Only the
bottom lines of TAIL are searched, and the placeholder must carry
the count of MESSAGE, so one left by an earlier paste does not count."
  (let* ((count (corral-send--line-count message))
         (lines (cl-remove-if (lambda (l) (string-empty-p (string-trim l)))
                              (split-string message "\n")))
         (placeholder (and (corral-harness-paste-placeholder harness)
                           (funcall (corral-harness-paste-placeholder harness)
                                    count))))
    (or (and placeholder
             (string-match-p
              placeholder
              (corral-scrape-bottom-non-empty-lines
               tail corral-send--placeholder-lines)))
        (and lines
             (let ((region (corral-send--squeeze
                            (corral-scrape-bottom-non-empty-lines
                             tail (+ count corral-send--text-margin)))))
               (and (string-search (corral-send--squeeze (car lines)) region)
                    (string-search
                     (corral-send--squeeze (car (last lines))) region)))))))

(defun corral-send--tail-and-offset (pane-id)
  "Return (TAIL . POINT-OFFSET) of session PANE-ID's screen now.
POINT-OFFSET is the cursor's offset in TAIL, or nil when it is outside.
Return nil when the session or its buffer is gone."
  (let* ((session (gethash pane-id corral--sessions))
         (buffer (plist-get session :buffer))
         (harness (and session (corral-harness-get (plist-get session :harness))))
         (chars (and harness (corral-harness-tail-chars harness))))
    (when (buffer-live-p buffer)
      (cons (corral--buffer-tail buffer chars)
            (corral--vterm-cursor-offset buffer chars)))))

(defun corral-send--await-landing (pane-id message)
  "Wait until MESSAGE shows in the prompt of session PANE-ID.
Look at the screen every `corral-send--landing-interval' seconds, up to
`corral-send--landing-timeout'.  Signal a `user-error', leaving the
reviewer to check the prompt, when it does not show in time or the
session goes away.  Return t when it shows."
  (let* ((session (gethash pane-id corral--sessions))
         (harness (corral-harness-get (plist-get session :harness)))
         (deadline (+ (float-time) corral-send--landing-timeout))
         (landed nil))
    (while (not landed)
      (let ((screen (corral-send--tail-and-offset pane-id)))
        (unless screen
          (user-error "The session closed before the message landed"))
        (if (corral-send--landed-p (car screen) message harness)
            (setq landed t)
          (unless (< (float-time) deadline)
            (user-error
             "The message did not land; check the prompt before sending again"))
          (accept-process-output
           (get-buffer-process (plist-get session :buffer))
           corral-send--landing-interval))))
    t))

(defun corral-send--deliver (pane-id message)
  "Fill the prompt of session PANE-ID with MESSAGE and never submit.
Refuse with a `user-error', typing nothing, when the session is gone,
is disconnected, is blocked on a question, or its prompt holds a draft
or is not visible.  Read the screen afresh, never the stored state.  Return
`filled' once MESSAGE shows in the prompt."
  (let* ((session (gethash pane-id corral--sessions))
         (buffer (plist-get session :buffer))
         (harness (and session (corral-harness-get (plist-get session :harness))))
         (prompt-state (and harness (corral-harness-prompt-state harness))))
    (unless (buffer-live-p buffer)
      (user-error "The session is gone"))
    (when (eq (plist-get session :state) 'disconnected)
      (user-error "The session is disconnected; wait for it to reattach"))
    (when (eq (corral-scrape-state-now pane-id) 'blocked)
      (user-error "The session is waiting on a question; retry once it is idle"))
    (unless prompt-state
      (user-error "Cannot tell whether this session's prompt is free"))
    (let* ((screen (corral-send--tail-and-offset pane-id))
           (state (and screen
                       (funcall prompt-state (car screen) (cdr screen)))))
      (pcase state
        ('empty nil)
        ('draft (user-error
                 "The prompt holds a draft; submit or clear it first"))
        (_ (user-error "The session's prompt is not visible"))))
    (corral--vterm-fill buffer message)
    (corral-send--await-landing pane-id message)
    'filled))

;;;; The message

(defconst corral-send--quote-length 20
  "Number of characters of a commented passage quoted in the message.")

(defun corral-send--clean (text)
  "Return TEXT with control characters other than newline and tab replaced.
They become U+FFFD, so a commented passage cannot carry a terminal
escape sequence into a prompt."
  (replace-regexp-in-string
   "[\u0000-\u0008\u000b-\u001f\u007f-\u009f]" "\ufffd" text))

(defun corral-send--read-instruction (file)
  "Return the instruction telling a local session to read remote FILE.
FILE is a real TRAMP name; the instruction runs cat on its host over
ssh with BatchMode, quoted for the remote shell."
  (format "use ssh -o BatchMode=yes %s %s to read the file %s"
          (corral-remote-quote
           (corral-remote-ssh-target
            (list :host (file-remote-p file 'host)
                  :user (file-remote-p file 'user))))
          (corral-remote-quote
           (concat "cat " (corral-remote-quote
                           (file-remote-p file 'localname))))
          file))

(defun corral-send--entry-path (file directory)
  "Return the path of FILE in a message for a session in DIRECTORY.
DIRECTORY is the session's real directory with a trailing slash, or
nil.  Inside DIRECTORY it is the path relative to it; outside, the
path as the session's machine sees it.  A remote FILE sent to a local
session gives the ssh command reading it instead.  No connection is
opened."
  (let* ((true (corral--real-name file))
         (local (or (file-remote-p true 'localname) true))
         (dir-local (and directory
                         (or (file-remote-p directory 'localname) directory))))
    (cond
     ((and (file-remote-p true) (not (and directory (file-remote-p directory))))
      (corral-send--read-instruction true))
     ((and directory (corral--same-machine-p true directory)
           (string-prefix-p dir-local local))
      (substring local (length dir-local)))
     ((file-remote-p true) local)
     (t (expand-file-name file)))))

(defun corral-send--lines (comment)
  "Return the line of COMMENT as a string, `A-B' for several lines."
  (let* ((ov (corral-comment-overlay comment))
         (first (corral-comment-line comment))
         (last (with-current-buffer (overlay-buffer ov)
                 (line-number-at-pos
                  (max (overlay-start ov) (1- (overlay-end ov))) t))))
    (if (> last first) (format "%d-%d" first last) (number-to-string first))))

(defun corral-send--quote (comment)
  "Return the start of COMMENT's passage, cut and marked when long."
  (let* ((first (car (split-string (corral-comment-quote comment) "\n")))
         (first (or first "")))
    (if (> (length first) corral-send--quote-length)
        (concat (substring first 0 corral-send--quote-length) "…")
      first)))

(defun corral-send--entry (comment directory)
  "Return the lines of COMMENT in the message for a session in DIRECTORY."
  (let ((text (replace-regexp-in-string
               "\n" "\n    " (corral-comment-text comment))))
    (corral-send--clean
     (format "[%d] %s:%s — %s\n    > %s"
             (corral-comments--number comment)
             (corral-send--entry-path
              (corral-comments--file comment) directory)
             (corral-send--lines comment)
             text
             (corral-send--quote comment)))))

(defun corral-send--message (comments directory)
  "Return the message carrying COMMENTS for a session in DIRECTORY.
A preamble, a blank line, then for each comment its number, path, line,
text and the start of its passage."
  (concat (if (cdr comments) "Review these comments:" "Review this comment:")
          "\n\n"
          (mapconcat (lambda (c) (corral-send--entry c directory))
                     comments "\n")))

;;;; Choosing what to send and to whom

(defun corral-send--pending-for (pane-id)
  "Return the comments to send to session PANE-ID, in numbering order.
They are the current ones on files PANE-ID owns; stale comments and
other sessions' or nobody's files stay pending."
  (cl-remove-if-not
   (lambda (c)
     (let ((file (corral-comments--file c)))
       (and file (not (corral-comment-stale c))
            (equal (corral-owner-of-file file) (cons 'owned pane-id)))))
   (corral-comments-all)))

(defun corral-send--read-pending-session ()
  "Ask for one of the sessions owning pending comments, or nil."
  (let ((candidates (cl-remove-if-not
                     (lambda (c) (corral-send--pending-for (cdr c)))
                     (corral-attention-candidates))))
    (unless candidates (user-error "No pending comments for any session"))
    (let ((choice (condition-case nil
                      (completing-read "Send to session: "
                                       (mapcar #'car candidates) nil t)
                    (quit nil))))
      (and choice (not (string-empty-p choice))
           (cdr (assoc choice candidates))))))

(defun corral-send--target ()
  "Return the pane-id of the session to send to, or nil when cancelled.
From a file buffer it is the file's owner, asked for when it has none
or a tie; from any other buffer, one of the sessions with pending
comments, asked for."
  (unless (corral-live-sessions)
    (user-error "No live corral session"))
  (if buffer-file-name
      (corral-owner-ensure buffer-file-name)
    (corral-send--read-pending-session)))

;;;###autoload
(defun corral-comment-send ()
  "Fill one session's pending comments into its prompt, without submitting.
From a file buffer the session is the file's owner, asked for when the
file has none; from another buffer you pick among the sessions that
have pending comments.  Only comments on files that session owns and
that are not stale are sent, as one message, and only to that session.
A session owns only files its machine can read (see
`corral-comment-assign-owner'); with none that can, this refuses and
keeps the comments.  Each file is named relative to the session's
directory, else by its path on the session's machine; a remote file
sent to a local session comes with the ssh command reading it.
Needs a live session whose prompt is empty and not blocked; refuses
and keeps every comment otherwise.  The comments are removed once the
message shows in the prompt.  Nothing is ever submitted."
  (interactive)
  (when-let* ((id (corral-send--target)))
    (let ((pending (corral-send--pending-for id))
          (name (corral-owner--session-name id)))
      (unless pending
        (user-error "No pending comments for %s" name))
      (corral-send--deliver
       id (corral-send--message pending (corral-session-directory id)))
      (mapc #'corral-comments-remove pending)
      (message "%d comment%s filled into %s"
               (length pending) (if (cdr pending) "s" "") name)
      id)))

(define-key corral-comments-map "s" #'corral-comment-send)

(provide 'corral-send)
;;; corral-send.el ends here
