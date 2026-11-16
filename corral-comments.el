;;; corral-comments.el --- review comments on file buffers -*- lexical-binding: t; -*-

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

;; Review comments kept in memory over any buffer that visits a file.
;; A comment is an overlay over a region or a line, with a text, drawn
;; as a fringe marker and a note line under the passage.  The file is
;; never modified.  Numbers are global across buffers and are the
;; position in the list, so deleting a comment closes the gap.
;;
;; When the file changes on disk, a comment follows its passage: the
;; quote taken when it was made is searched for again, and a comment
;; whose passage is gone is kept as stale until re-anchored or deleted.
;;
;; This file knows nothing about sessions; other files read comments
;; through `corral-comments-all' and `corral-comments-remove'.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'tabulated-list)

(defgroup corral-comments nil
  "Review comments over file buffers."
  :group 'corral)

(defcustom corral-comments-bubble "💬"
  "String drawn before a comment's number in its note and in the list.
Set it to a plain character where the emoji does not draw."
  :type 'string
  :group 'corral-comments)

(defface corral-comment-line
  '((((background light)) :background "#eef4ff" :extend t)
    (((background dark)) :background "#1d2a3f" :extend t))
  "Face of a commented whole line or multi-line region."
  :group 'corral-comments)

(defface corral-comment-region
  '((((background light)) :background "#dbe8ff" :underline "#3b6fd4")
    (((background dark)) :background "#2c4470" :underline "#6fa0ff"))
  "Face of a commented passage inside one line."
  :group 'corral-comments)

(defface corral-comment-note
  '((((background light)) :foreground "#1a5fd0" :slant italic)
    (((background dark)) :foreground "#6fb0ff" :slant italic))
  "Face of the note line under a comment."
  :group 'corral-comments)

(defface corral-comment-marker
  '((((background light)) :foreground "#1a5fd0" :weight bold)
    (((background dark)) :foreground "#6fb0ff" :weight bold))
  "Face of the fringe marker and the number of a comment."
  :group 'corral-comments)

(defface corral-comment-stale
  '((((background light)) :foreground "#b45500" :slant italic)
    (((background dark)) :foreground "#ffb060" :slant italic))
  "Face of a stale comment: its passage no longer exists."
  :group 'corral-comments)

(defvar corral-comments-owner-function nil
  "Nil or a function of one argument, a file name, returning a string.
The comment list shows the string in its owner column.  Another file
sets it, so this one never depends on ownership.")

(cl-defstruct corral-comment
  overlay text quote line stale)

(defvar corral-comments--list nil
  "Every comment, in creation order.  Dead ones are dropped on read.")

(defun corral-comments-all ()
  "Return the live comments of every buffer, in numbering order."
  (setq corral-comments--list
        (cl-remove-if-not
         (lambda (c) (overlay-buffer (corral-comment-overlay c)))
         corral-comments--list)))

(defun corral-comments--number (comment)
  "Return the number of COMMENT: its place in the live list."
  (1+ (or (cl-position comment (corral-comments-all)) 0)))

(defun corral-comments--buffer (comment)
  "Return the buffer COMMENT is in, or nil."
  (overlay-buffer (corral-comment-overlay comment)))

(defun corral-comments--file (comment)
  "Return the file name of the buffer COMMENT is in."
  (when-let* ((buf (corral-comments--buffer comment)))
    (buffer-file-name buf)))

(defun corral-comments--ensure-file ()
  "Signal a `user-error' unless the current buffer visits a file."
  (unless buffer-file-name
    (user-error "Comments need a buffer visiting a file")))

(defun corral-comments--in-buffer (&optional buffer)
  "Return the live comments of BUFFER (default current), in numbering order."
  (let ((buf (or buffer (current-buffer))))
    (cl-remove-if-not (lambda (c) (eq (corral-comments--buffer c) buf))
                      (corral-comments-all))))

(defun corral-comments--sorted (comments)
  "Return COMMENTS sorted by the start of their overlay."
  (sort (copy-sequence comments)
        (lambda (a b) (< (overlay-start (corral-comment-overlay a))
                         (overlay-start (corral-comment-overlay b))))))

;;;; Rendering

(defun corral-comments--width (buffer)
  "Return the columns available to a note in BUFFER."
  (let ((win (if (eq (window-buffer (selected-window)) buffer)
                 (selected-window)
               (get-buffer-window buffer))))
    (if win (window-body-width win) 80)))

(defun corral-comments--indent (pos)
  "Return the indentation of the line holding POS."
  (save-excursion (goto-char pos) (current-indentation)))

(defun corral-comments--inline-p (ov)
  "Return non-nil when OV covers part of one line only."
  (with-current-buffer (overlay-buffer ov)
    (save-excursion
      (let ((beg (overlay-start ov)) (end (overlay-end ov)))
        (goto-char beg)
        (and (< beg end)
             (<= end (line-end-position))
             (or (> beg (line-beginning-position))
                 (< end (line-end-position))))))))

(defun corral-comments--menu (comment)
  "Return the popup menu keymap for COMMENT."
  (let ((map (make-sparse-keymap
              (format "Comment %d" (corral-comments--number comment)))))
    (define-key map [corral-next]
                `(menu-item "Next comment"
                            ,(lambda () (interactive) (corral-comment-next))))
    (when (corral-comment-stale comment)
      (define-key map [corral-reanchor]
                  `(menu-item "Re-anchor"
                              ,(lambda () (interactive)
                                 (corral-comment-reanchor comment)))))
    (define-key map [corral-delete]
                `(menu-item "Delete comment"
                            ,(lambda () (interactive)
                               (corral-comment-delete comment))))
    (define-key map [corral-edit]
                `(menu-item "Edit comment"
                            ,(lambda () (interactive)
                               (corral-comment-edit comment))))
    map))

(defun corral-comments--click-map (comment)
  "Return the keymap carried by the marker and note of COMMENT."
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1]
                (lambda (e) (interactive "e")
                  (select-window (posn-window (event-start e)))
                  (corral-comment-edit comment)))
    (define-key map [mouse-3]
                (lambda (e) (interactive "e")
                  (select-window (posn-window (event-start e)))
                  (popup-menu (corral-comments--menu comment) e)))
    map))

(defun corral-comments--render (comment)
  "Draw COMMENT: its tint, fringe marker and note line."
  (let* ((ov (corral-comment-overlay comment))
         (buf (overlay-buffer ov)))
    (when buf
      (let* ((n (corral-comments--number comment))
             (text (corral-comment-text comment))
             (stale (corral-comment-stale comment))
             (indent (make-string
                      (corral-comments--indent (overlay-start ov)) ?\s))
             (map (corral-comments--click-map comment))
             (help (format "Comment %d: %s\nmouse-1 edit, mouse-3 menu" n text))
             (face (if stale 'corral-comment-stale 'corral-comment-note))
             (head (format "%s┕ %s%d %s" indent
                           (if stale "⚠" corral-comments-bubble) n
                           (if stale "stale: old text gone — " "")))
             (room (max 8 (- (corral-comments--width buf)
                             (string-width head) 2)))
             (first (car (split-string text "\n")))
             (shown (truncate-string-to-width
                     first room nil nil
                     (if (or (string-match-p "\n" text)
                             (> (string-width first) room))
                         "…" nil))))
        (overlay-put ov 'face (if (corral-comments--inline-p ov)
                                  'corral-comment-region
                                'corral-comment-line))
        (overlay-put ov 'before-string
                     (propertize " " 'display
                                 `(left-fringe right-triangle
                                               ,(if stale
                                                    'corral-comment-stale
                                                  'corral-comment-marker))
                                 'keymap map 'help-echo help))
        (overlay-put ov 'after-string
                     (propertize (concat "\n" head shown)
                                 'face face 'keymap map
                                 'mouse-face 'highlight 'help-echo help))))))

(defun corral-comments--rerender ()
  "Redraw every live comment, since numbers and widths may have changed."
  (mapc #'corral-comments--render (corral-comments-all)))

;;;; Creating, finding and removing

(defun corral-comments--make (beg end text)
  "Create a comment on BEG..END with TEXT in the current buffer."
  (let* ((ov (make-overlay beg end nil t nil))
         (comment (make-corral-comment
                   :overlay ov :text text
                   :quote (buffer-substring-no-properties beg end)
                   :line (line-number-at-pos beg t))))
    (overlay-put ov 'corral-comment comment)
    (setq corral-comments--list
          (append (corral-comments-all) (list comment)))
    comment))

(defun corral-comments-remove (comment)
  "Delete COMMENT, its overlay and its marks, and renumber the others.
The file is not touched."
  (delete-overlay (corral-comment-overlay comment))
  (setq corral-comments--list (delq comment corral-comments--list))
  (corral-comments--rerender))

(defun corral-comments--at-point ()
  "Return the comment at point, asking when several meet this line."
  (corral-comments--ensure-file)
  (let ((found (cl-remove-if-not
                (lambda (c) (memq (corral-comment-overlay c)
                                  (overlays-in (line-beginning-position)
                                               (line-end-position))))
                (corral-comments--in-buffer))))
    (cond
     ((null found) (user-error "No comment at point"))
     ((null (cdr found)) (car found))
     (t (let* ((cands (mapcar (lambda (c)
                                (cons (format "%d: %s"
                                              (corral-comments--number c)
                                              (corral-comment-text c))
                                      c))
                              found))
               (pick (completing-read "Comment: " cands nil t)))
          (cdr (assoc pick cands)))))))

;;;; Commands

;;;###autoload
(defun corral-comment-add (&optional text)
  "Comment the active region, or the current line, with TEXT.
Read TEXT from the minibuffer when called interactively.  Needs a
buffer visiting a file.  An empty TEXT creates nothing.  Never modifies
the file and never sends anything to an agent."
  (interactive)
  (corral-comments--ensure-file)
  (let* ((text (or text (read-string "Comment: ")))
         (reg (use-region-p))
         (beg (if reg (region-beginning) (line-beginning-position)))
         (end (if reg (region-end) (line-end-position))))
    (when reg (deactivate-mark))
    (unless (string-empty-p (string-trim text))
      (prog1 (corral-comments--make beg end text)
        (corral-comments--rerender)))))

;;;###autoload
(defun corral-comment-edit (&optional comment text)
  "Edit COMMENT, by default the comment at point, replacing it with TEXT.
Read TEXT from the minibuffer, pre-filled with the current text, when
nil.  An empty TEXT deletes the comment.  Needs a buffer visiting a
file.  Never modifies the file."
  (interactive)
  (let* ((comment (or comment (corral-comments--at-point)))
         (text (or text (read-string "Comment: "
                                     (corral-comment-text comment)))))
    (if (string-empty-p (string-trim text))
        (corral-comments-remove comment)
      (setf (corral-comment-text comment) text)
      (corral-comments--rerender))))

;;;###autoload
(defun corral-comment-delete (&optional comment)
  "Delete COMMENT, by default the comment at point.
Needs a buffer visiting a file.  There is no confirmation and no undo.
Never modifies the file."
  (interactive)
  (corral-comments-remove (or comment (corral-comments--at-point))))

(defun corral-comments--goto (comment)
  "Move point to the start of COMMENT's overlay, in its buffer."
  (goto-char (overlay-start (corral-comment-overlay comment))))

;;;###autoload
(defun corral-comment-next ()
  "Move point to the next comment of this buffer.
Needs a buffer visiting a file.  Signal a `user-error' at the last one."
  (interactive)
  (corral-comments--ensure-file)
  (let ((next (cl-find-if
               (lambda (c) (> (overlay-start (corral-comment-overlay c))
                              (line-end-position)))
               (corral-comments--sorted (corral-comments--in-buffer)))))
    (if next (corral-comments--goto next)
      (user-error "No further comment"))))

;;;###autoload
(defun corral-comment-previous ()
  "Move point to the previous comment of this buffer.
Needs a buffer visiting a file.  Signal a `user-error' at the first one."
  (interactive)
  (corral-comments--ensure-file)
  (let ((prev (cl-find-if
               (lambda (c) (< (overlay-start (corral-comment-overlay c))
                              (line-beginning-position)))
               (reverse (corral-comments--sorted
                         (corral-comments--in-buffer))))))
    (if prev (corral-comments--goto prev)
      (user-error "No previous comment"))))

;;;; Anchoring

(defun corral-comments--find-quote (buffer quote line)
  "Return (BEG . END) of QUOTE in BUFFER nearest to line LINE, or nil.
Search literally.  Of several matches take the one whose line is closest
to LINE, the earlier one on a tie."
  (when (> (length quote) 0)
    (with-current-buffer buffer
      (save-excursion
        (save-restriction
          (widen)
          (goto-char (point-min))
          (let (best best-dist)
            (while (search-forward quote nil t)
              (let* ((beg (match-beginning 0))
                     (dist (abs (- (line-number-at-pos beg t) line))))
                (when (or (null best-dist) (< dist best-dist))
                  (setq best (cons beg (match-end 0)) best-dist dist))
                (goto-char (1+ beg))))
            best))))))

(defun corral-comments--text-of (ov)
  "Return the buffer text under overlay OV."
  (with-current-buffer (overlay-buffer ov)
    (buffer-substring-no-properties (overlay-start ov) (overlay-end ov))))

(defun corral-comments--refresh-line (comment)
  "Store the current line of COMMENT's overlay in COMMENT."
  (let ((ov (corral-comment-overlay comment)))
    (setf (corral-comment-line comment)
          (with-current-buffer (overlay-buffer ov)
            (line-number-at-pos (overlay-start ov) t)))))

(defun corral-comments--revalidate ()
  "Re-find the passage of every comment of the current buffer.
Run after a revert.  A comment whose quote is still under its overlay
only refreshes its line; one whose quote is found elsewhere moves
there; one whose quote is gone becomes stale at its old line."
  (when (cl-some (lambda (c) (eq (corral-comments--buffer c) (current-buffer)))
                 corral-comments--list)
    (dolist (c (corral-comments--in-buffer))
      (let* ((ov (corral-comment-overlay c))
             (quote (corral-comment-quote c)))
        (if (equal (corral-comments--text-of ov) quote)
            (progn (setf (corral-comment-stale c) nil)
                   (corral-comments--refresh-line c))
          (let ((hit (corral-comments--find-quote
                      (current-buffer) quote (corral-comment-line c))))
            (if hit
                (progn (move-overlay ov (car hit) (cdr hit))
                       (setf (corral-comment-stale c) nil)
                       (corral-comments--refresh-line c))
              (save-excursion
                (save-restriction
                  (widen)
                  (goto-char (point-min))
                  (forward-line (1- (corral-comment-line c)))
                  (move-overlay ov (line-beginning-position)
                                (line-end-position))))
              (setf (corral-comment-stale c) t))))))
    (corral-comments--rerender)))

(defun corral-comments--stale-in-buffer ()
  "Return the stale comments of the current buffer, in numbering order."
  (cl-remove-if-not #'corral-comment-stale (corral-comments--in-buffer)))

;;;###autoload
(defun corral-comment-reanchor (&optional comment)
  "Attach a stale COMMENT to the active region, or else the current line.
COMMENT defaults to the only stale comment of this buffer, or one picked
from a list showing number, old quote and text.  It keeps its number and
text and stops being stale.  Needs a buffer visiting a file.  Never
modifies the file."
  (interactive)
  (corral-comments--ensure-file)
  (let ((stale (corral-comments--stale-in-buffer)))
    (if (and (null comment) (null stale))
        (message "No stale comment")
      (let* ((comment
              (or comment
                  (if (null (cdr stale)) (car stale)
                    (let* ((cands (mapcar
                                   (lambda (c)
                                     (cons (format "%d: %s — %s"
                                                   (corral-comments--number c)
                                                   (corral-comment-quote c)
                                                   (corral-comment-text c))
                                           c))
                                   stale))
                           (pick (completing-read "Re-anchor: " cands nil t)))
                      (cdr (assoc pick cands))))))
             (reg (use-region-p))
             (beg (if reg (region-beginning) (line-beginning-position)))
             (end (if reg (region-end) (line-end-position))))
        (when reg (deactivate-mark))
        (move-overlay (corral-comment-overlay comment) beg end)
        (setf (corral-comment-quote comment)
              (buffer-substring-no-properties beg end)
              (corral-comment-stale comment) nil)
        (corral-comments--refresh-line comment)
        (corral-comments--rerender)
        comment))))

;;;###autoload
(defun corral-comment-next-stale ()
  "Move point to the next stale comment of this buffer and show its old text.
Wrap to the first one after the last.  Needs a buffer visiting a file."
  (interactive)
  (corral-comments--ensure-file)
  (let* ((stale (corral-comments--sorted (corral-comments--stale-in-buffer)))
         (next (or (cl-find-if
                    (lambda (c) (> (overlay-start (corral-comment-overlay c))
                                   (point)))
                    stale)
                   (car stale))))
    (unless next (user-error "No stale comment"))
    (corral-comments--goto next)
    (message "Stale comment %d: %s" (corral-comments--number next)
             (corral-comment-quote next))))

;;;; The list

(defun corral-comments-print-list (refresh legend)
  "Print `tabulated-list-entries' with the key LEGEND below the rows.
LEGEND is a list of (KEYS . DESCRIPTION) strings.  REFRESH is the
command that rebuilds the list; `revert-buffer' runs it, so the legend
survives a refresh."
  (tabulated-list-init-header)
  (tabulated-list-print)
  (setq-local revert-buffer-function (lambda (&rest _) (funcall refresh)))
  (let ((inhibit-read-only t))
    (save-excursion
      (goto-char (point-max))
      (insert (propertize
               (concat "\n"
                       (mapconcat (lambda (e) (format "%-9s %s" (car e) (cdr e)))
                                  legend "\n")
                       "\n")
               'face 'shadow)))))

(defvar corral-comments-list-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map tabulated-list-mode-map)
    (define-key map (kbd "RET") #'corral-comments-list-jump)
    (define-key map "e" #'corral-comments-list-edit)
    (define-key map "d" #'corral-comments-list-delete)
    (define-key map [mouse-1] #'corral-comments-list-jump)
    map)
  "Keymap of `corral-comments-list-mode'.")

(define-derived-mode corral-comments-list-mode tabulated-list-mode
  "Corral-comments"
  "Major mode listing every comment.
\\<corral-comments-list-mode-map>\\[corral-comments-list-jump] jumps to the comment on the row."
  (setq tabulated-list-format
        [("" 6 nil) ("" 4 nil) ("File" 16 t) ("Line" 5 t)
         ("Owner" 12 t) ("Comment" 0 nil)]))

(defun corral-comments-button (label help action)
  "Return LABEL as a button showing HELP and calling ACTION when pushed."
  (make-text-button label nil
                    'action (lambda (_button) (funcall action))
                    'help-echo help
                    'follow-link t))

(defun corral-comments--list-buttons (comment)
  "Return the edit and delete buttons of COMMENT."
  (concat
   (corral-comments-button
    "✎" "Edit this comment"
    (lambda ()
      (corral-comment-edit comment) (corral-comment-list)))
   " "
   (corral-comments-button
    "✕" "Delete this comment"
    (lambda ()
      (corral-comment-delete comment) (corral-comment-list)))))

(defun corral-comments--list-entry (comment)
  "Return the tabulated-list entry of COMMENT."
  (let* ((stale (corral-comment-stale comment))
         (file (or (corral-comments--file comment) ""))
         (owner (and corral-comments-owner-function
                     (funcall corral-comments-owner-function file))))
    (list comment
          (vector
           (propertize (format "%s%d" (if stale "⚠" corral-comments-bubble)
                               (corral-comments--number comment))
                       'face (if stale 'corral-comment-stale
                               'corral-comment-marker))
           (corral-comments--list-buttons comment)
           (file-name-nondirectory file)
           (number-to-string (corral-comment-line comment))
           (propertize (or owner "") 'face 'shadow)
           (propertize (concat (if stale "stale · " "")
                               (corral-comment-text comment))
                       'face (if stale 'corral-comment-stale
                               'corral-comment-note))))))

;;;###autoload
(defun corral-comment-list ()
  "List every comment of every buffer; RET or a click jumps to one.
The list shows number, file, line, owner and text, in numbering order.
It only reads comments; it never modifies a file."
  (interactive)
  (with-current-buffer (get-buffer-create "*corral-comments*")
    (corral-comments-list-mode)
    (setq tabulated-list-entries
          (mapcar #'corral-comments--list-entry (corral-comments-all)))
    (corral-comments-print-list
     #'corral-comment-list
     '(("RET" . "jump to the comment")
       ("e" . "edit the comment")
       ("d" . "delete the comment")
       ("g" . "refresh")
       ("q" . "close")))
    (display-buffer (current-buffer))))

(defun corral-comments-list-edit ()
  "Edit the comment on the current row of the list."
  (interactive)
  (corral-comment-edit
   (or (tabulated-list-get-id) (user-error "No comment on this line")))
  (corral-comment-list))

(defun corral-comments-list-delete ()
  "Delete the comment on the current row of the list."
  (interactive)
  (corral-comment-delete
   (or (tabulated-list-get-id) (user-error "No comment on this line")))
  (corral-comment-list))

(defun corral-comments-list-jump (&optional event)
  "Show the comment on the current row of the list.
EVENT, when a mouse event, first moves point to the clicked row."
  (interactive (list last-nonmenu-event))
  (when (mouse-event-p event) (mouse-set-point event))
  (let ((comment (tabulated-list-get-id)))
    (when (and comment (corral-comments--buffer comment))
      (pop-to-buffer (corral-comments--buffer comment))
      (corral-comments--goto comment))))

;;;; Mode

(defvar corral-comments-map
  (let ((map (make-sparse-keymap)))
    (define-key map "a" #'corral-comment-add)
    (define-key map "e" #'corral-comment-edit)
    (define-key map "d" #'corral-comment-delete)
    (define-key map "n" #'corral-comment-next)
    (define-key map "p" #'corral-comment-previous)
    (define-key map "l" #'corral-comment-list)
    (define-key map "r" #'corral-comment-reanchor)
    (define-key map "S" #'corral-comment-next-stale)
    map)
  "Prefix keymap of the comment commands.
Bind it to a key of your own, for example
\(global-set-key (kbd \"C-c c\") corral-comments-map).")

(defun corral-comments--on-kill ()
  "Drop the comments of the buffer being killed and redraw the others."
  (let ((mine (corral-comments--in-buffer)))
    (when mine
      (dolist (c mine) (delete-overlay (corral-comment-overlay c)))
      (setq corral-comments--list
            (cl-set-difference corral-comments--list mine))
      (corral-comments--rerender))))

(defun corral-comments--context-menu (menu _click)
  "Add \"Add comment\" to context MENU when a region is selected."
  (when (and buffer-file-name (use-region-p))
    (define-key-after menu [corral-comment-add]
      '(menu-item "Add comment" corral-comment-add)))
  menu)

;;;###autoload
(define-minor-mode corral-comments-mode
  "Review comments over the text of any file buffer.

A comment marks the active region, or the current line, with a text
shown right under it; the file is never changed.  Comments live in
memory only and go away with their buffer.  When a file changes on disk
each comment follows its passage; one whose passage is gone is kept as
stale until re-anchored or deleted.

This mode binds no key.  Bind `corral-comments-map' yourself; its
commands are:

\\{corral-comments-map}
A selected region also offers \"Add comment\" in the context menu; a click
on a note edits it and a right click opens its menu."
  :global t
  :lighter nil
  (if corral-comments-mode
      (progn
        (add-hook 'kill-buffer-hook #'corral-comments--on-kill)
        (add-hook 'after-revert-hook #'corral-comments--revalidate)
        (add-hook 'window-size-change-functions
                  #'corral-comments--on-resize)
        (add-hook 'context-menu-functions #'corral-comments--context-menu))
    (remove-hook 'kill-buffer-hook #'corral-comments--on-kill)
    (remove-hook 'after-revert-hook #'corral-comments--revalidate)
    (remove-hook 'window-size-change-functions #'corral-comments--on-resize)
    (remove-hook 'context-menu-functions #'corral-comments--context-menu)))

(defun corral-comments--on-resize (_frame)
  "Redraw the notes after a window changed size."
  (when corral-comments--list (corral-comments--rerender)))

(provide 'corral-comments)
;;; corral-comments.el ends here
