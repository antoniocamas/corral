;;; corral-owner.el --- which session owns a file -*- lexical-binding: t; -*-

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

;; Decides which live session a file belongs to.  By default a file
;; belongs to the deepest session on the same machine (same user and
;; host, any TRAMP method) whose real directory contains it; sessions
;; tied in one folder own nothing under it.  The reviewer can assign a
;; file or a whole folder to a session; the most specific assignment
;; wins and beats the default.  Assignments live in memory and end
;; when their session closes.
;;
;; A session is offered for a file only when its machine can read it:
;; a session on the file's machine, or a local session for a remote
;; file.  A local file never goes to a remote session, nor a file to a
;; session on another host.  Remote names are compared as written,
;; so ownership opens no connection.
;;
;; Ownership is computed from the sessions live at the moment of the
;; call and is never stored, except for the assignments themselves.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'tabulated-list)
(require 'corral-core)
(require 'corral-comments)

(defvar corral-owner--assignments nil
  "Alist of (PATH . PANE-ID) of real paths assigned to sessions.
A PATH ending in a slash is a folder, any other is one file.")

;;;; Default ownership

(defun corral-owner--local-name (name)
  "Return the local part of NAME, NAME itself when it is local."
  (or (file-remote-p name 'localname) name))

(defun corral-owner-default (file &optional sessions)
  "Return the default owner of FILE among SESSIONS.
SESSIONS is an alist of (PANE-ID . SESSION), by default the live ones.
The result is (owned . PANE-ID) for the one deepest session on FILE's
machine (see `corral--same-machine-p') whose real directory contains
FILE, (tied . PANE-IDS) when several share that deepest directory, or
\(none).  A tie never falls to a shallower session.  Nothing is
stored."
  (let* ((true (corral--real-name file))
         (local (corral-owner--local-name true))
         (hits (cl-loop for (id . session) in (or sessions
                                                  (corral-live-sessions))
                        for dir = (corral-session-directory-of session)
                        when (and dir (corral--same-machine-p dir true)
                                  (string-prefix-p
                                   (corral-owner--local-name dir) local))
                        collect (cons id (corral-owner--local-name dir))))
         (deepest (cl-loop for h in hits maximize (length (cdr h))))
         (best (cl-remove-if-not (lambda (h) (= (length (cdr h)) deepest))
                                 hits)))
    (cond ((null hits) (list 'none))
          ((null (cdr best)) (cons 'owned (car (car best))))
          (t (cons 'tied (mapcar #'car best))))))

;;;; Assignments

(defun corral-owner--live-ids (sessions)
  "Return the pane-ids of SESSIONS, by default the live sessions."
  (mapcar #'car (or sessions (corral-live-sessions))))

(defun corral-owner-of-file (file &optional sessions assignments)
  "Return the owner of FILE as (owned . PANE-ID), (tied . IDS) or (none).
The most specific assignment in ASSIGNMENTS (default
`corral-owner--assignments') whose session is live in SESSIONS wins,
a file beating its folder and a folder its parent; with none, the
default ownership of `corral-owner-default' applies."
  (let* ((true (corral--real-name file))
         (live (corral-owner--live-ids sessions))
         (best nil))
    (dolist (a (or assignments corral-owner--assignments))
      (let ((path (car a)))
        (when (and (member (cdr a) live)
                   (if (string-suffix-p "/" path)
                       (string-prefix-p path true)
                     (string= path true))
                   (or (null best) (> (length path) (length (car best)))))
          (setq best a))))
    (if best (cons 'owned (cdr best))
      (corral-owner-default file sessions))))

(defun corral-owner--levels (file)
  "Return the paths at which FILE can be assigned, most specific first.
That is FILE itself, then each ancestor directory up to the root."
  (let* ((true (corral--real-name file))
         (levels (list true))
         (dir (file-name-directory true)))
    (while dir
      (push dir levels)
      (let ((parent (file-name-directory (directory-file-name dir))))
        (setq dir (and parent (not (equal parent dir)) parent))))
    (nreverse levels)))

(defun corral-owner--assign (path pane-id)
  "Store the assignment of PATH to PANE-ID, replacing any for PATH."
  (setq corral-owner--assignments
        (cons (cons path pane-id)
              (cl-remove path corral-owner--assignments
                         :key #'car :test #'equal))))

(defun corral-owner--session-name (pane-id)
  "Return the buffer name of session PANE-ID, or PANE-ID itself."
  (let ((buf (corral-session-get pane-id :buffer)))
    (if (buffer-live-p buf) (buffer-name buf) pane-id)))

(defun corral-owner--can-read-p (path pane-id)
  "Return non-nil when session PANE-ID's machine can read PATH.
A session reads files on its own machine; a local session also reads
a remote PATH, which it is told how to fetch over ssh."
  (let ((dir (corral-session-directory pane-id)))
    (and dir
         (or (corral--same-machine-p dir path)
             (and (file-remote-p path) (not (file-remote-p dir)))))))

(defun corral-owner--unreadable (path)
  "Signal a `user-error' saying why no live session can read PATH."
  (let ((live (corral-live-sessions)))
    (cond
     ((not (file-remote-p path))
      (user-error "A remote session cannot read a local file"))
     ((and (= (length live) 1)
           (let ((host (plist-get (cdar live) :host)))
             (and host (not (string= host (file-remote-p path 'host))))))
      (user-error "A session on %s cannot read a file on %s"
                  (plist-get (cdar live) :host) (file-remote-p path 'host)))
     (t (user-error "No live session can read %s" path)))))

(defun corral-owner--read-session (&optional prompt path)
  "Ask for a live session with PROMPT and return its pane-id, or nil.
With PATH, offer only the sessions that can read it (see
`corral-owner--can-read-p'), and signal a `user-error' with the reason
when none can."
  (let ((candidates (corral-attention-candidates)))
    (unless candidates (user-error "No live corral session"))
    (when path
      (setq candidates (cl-remove-if-not
                        (lambda (c) (corral-owner--can-read-p path (cdr c)))
                        candidates))
      (unless candidates (corral-owner--unreadable path)))
    (let* ((completion-extra-properties
            (list :annotation-function
                  (lambda (name)
                    (let ((state (corral-session-get
                                  (cdr (assoc name candidates)) :state)))
                      (if state (format "  %s" state) "")))))
           (choice (condition-case nil
                       (completing-read (or prompt "Session: ")
                                        (mapcar #'car candidates) nil t)
                     (quit nil))))
      (and choice (not (string-empty-p choice))
           (cdr (assoc choice candidates))))))

(defun corral-owner--read-level (file)
  "Ask at which level of FILE to assign and return the path, or nil."
  (let* ((levels (corral-owner--levels file))
         (named (mapcar (lambda (p) (cons (abbreviate-file-name p) p)) levels))
         (choice (condition-case nil
                     (completing-read "Assign level: " named nil t)
                   (quit nil))))
    (and choice (not (string-empty-p choice))
         (cdr (assoc choice named)))))

(defun corral-owner--offer (file)
  "Ask for a level of FILE and a session, store the assignment, return the id.
Return nil, storing nothing, when either question is cancelled."
  (let* ((level (corral-owner--read-level file))
         (id (and level (corral-owner--read-session
                         (format "Assign %s to session: "
                                 (abbreviate-file-name level))
                         level))))
    (when id
      (corral-owner--assign level id)
      id)))

(defun corral-owner-ensure (file)
  "Return the pane-id owning FILE, asking the reviewer when it has none.
When FILE has no owner or a tie, offer the levels and the live
sessions, store the choice and return the session.  Return nil when
the offer is cancelled."
  (let ((owner (corral-owner-of-file file)))
    (if (eq (car owner) 'owned) (cdr owner)
      (corral-owner--offer file))))

;;;###autoload
(defun corral-comment-assign-owner ()
  "Assign this file, or a folder above it, to a live session.
Pick a level, then a session.  Only sessions that can read the file
are offered: those on its machine (same user and host), and local
sessions for a remote file, which are told how to read it over ssh.
A local file cannot go to a remote session, nor a file to a session
on another host; with no such session this refuses and says why.
Needs a buffer visiting a file.  Sends nothing.  The most specific
assignment wins and it ends when the session closes."
  (interactive)
  (unless buffer-file-name
    (user-error "Assigning needs a buffer visiting a file"))
  (let ((id (corral-owner--offer buffer-file-name)))
    (when id
      (message "Assigned to %s" (corral-owner--session-name id)))
    id))

;;;; List of assignments

(defvar corral-owner-assignments-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map tabulated-list-mode-map)
    (define-key map "e" #'corral-owner-change-at-point)
    (define-key map (kbd "RET") #'corral-owner-change-at-point)
    (define-key map "d" #'corral-owner-remove-at-point)
    (define-key map "k" #'corral-owner-remove-at-point)
    map)
  "Keymap of `corral-owner-assignments-mode'.")

(define-derived-mode corral-owner-assignments-mode tabulated-list-mode
  "Corral-assignments"
  "Major mode listing the assignments of files and folders to sessions."
  (setq tabulated-list-format
        [("" 4 nil) ("Path" 50 t) ("Session" 24 t) ("Kind" 6 t)]))

(defun corral-owner--change (path)
  "Ask for a session and assign PATH to it, then refresh the list."
  (when-let* ((id (corral-owner--read-session "Change to session: " path)))
    (corral-owner--assign path id))
  (corral-comment-list-assignments))

(defun corral-owner--remove (path)
  "Remove the assignment of PATH, then refresh the list."
  (setq corral-owner--assignments
        (cl-remove path corral-owner--assignments :key #'car :test #'equal))
  (corral-comment-list-assignments))

(defun corral-owner-change-at-point ()
  "Assign the path on the current row to another session."
  (interactive)
  (corral-owner--change
   (or (tabulated-list-get-id) (user-error "No assignment on this line"))))

(defun corral-owner-remove-at-point ()
  "Remove the assignment on the current row."
  (interactive)
  (corral-owner--remove
   (or (tabulated-list-get-id) (user-error "No assignment on this line"))))

(defun corral-owner--list-entry (assignment)
  "Return the tabulated-list entry of ASSIGNMENT, a (PATH . PANE-ID)."
  (let ((path (car assignment)))
    (list path
          (vector
           (concat
            (corral-comments-button
             "✎" "Assign this path to another session"
             (lambda () (corral-owner--change path)))
            " "
            (corral-comments-button
             "✕" "Remove this assignment"
             (lambda () (corral-owner--remove path))))
           (abbreviate-file-name path)
           (corral-owner--session-name (cdr assignment))
           (if (string-suffix-p "/" path) "folder" "file")))))

;;;###autoload
(defun corral-comment-list-assignments ()
  "List the assignments of files and folders to sessions.
Each row has a button to change its session and one to remove it;
on the row, `e' or RET changes it and `d' or `k' removes it.
Closing no session.  Say so, and show nothing, when there are none."
  (interactive)
  (corral-owner--prune)
  (if (null corral-owner--assignments)
      (progn
        (when-let* ((buf (get-buffer "*corral-assignments*")))
          (kill-buffer buf))
        (message "No assignments"))
    (with-current-buffer (get-buffer-create "*corral-assignments*")
      (corral-owner-assignments-mode)
      (setq tabulated-list-entries
            (mapcar #'corral-owner--list-entry corral-owner--assignments))
      (corral-comments-print-list
       #'corral-comment-list-assignments
       '(("e, RET" . "change the session of this path")
         ("d, k" . "remove this assignment")
         ("g" . "refresh")
         ("q" . "close")))
      (display-buffer (current-buffer)))))

;;;; Closing sessions

(defun corral-owner--prune (&rest _)
  "Drop every assignment whose session is no longer live."
  (let ((live (corral-owner--live-ids nil)))
    (setq corral-owner--assignments
          (cl-remove-if-not (lambda (a) (member (cdr a) live))
                            corral-owner--assignments))))

(add-hook 'corral-session-change-hook #'corral-owner--prune)

;;;; Wiring into comments

(defun corral-owner--label (file)
  "Return the name of the session owning FILE, for the comments list."
  (let ((owner (corral-owner-of-file file)))
    (pcase (car owner)
      ('owned (corral-owner--session-name (cdr owner)))
      ('tied "tied")
      (_ "none"))))

(defun corral-owner--preferred ()
  "Return the pane-id owning the current buffer's file, or nil.
Nil for a buffer without a file, a file nobody owns and a tied folder."
  (when buffer-file-name
    (let ((owner (corral-owner-of-file buffer-file-name)))
      (and (eq (car owner) 'owned) (cdr owner)))))

(define-key corral-comments-map "o" #'corral-comment-assign-owner)
(define-key corral-comments-map "O" #'corral-comment-list-assignments)
(setq corral-comments-owner-function #'corral-owner--label)
(setq corral-attention-preferred-function #'corral-owner--preferred)

(provide 'corral-owner)
;;; corral-owner.el ends here
