;;; prototype.el --- PRT-01 THROWAWAY prototype: overlay comments  -*- lexical-binding: t; -*-

;;; Commentary:
;; Throwaway prototype.  Not tested, not for the project.
;; Run: emacs -Q -l prototype.el sample.md sample2.md

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'tabulated-list)

(defface corral-proto-region
  '((t :background "#fff3b0" :extend t))
  "Face for commented regions.")

(defface corral-proto-note
  '((t :foreground "#7a4b00" :background "#ffe8a3" :box t :extend t))
  "Face for the inline comment text.")

(defvar corral-proto--all nil "All comment overlays, any buffer.")

(defun corral-proto--live ()
  "Return live comment overlays, pruning dead ones."
  (setq corral-proto--all
        (cl-remove-if-not #'overlay-buffer corral-proto--all)))

(defun corral-proto--render (ov)
  "Refresh the visuals of overlay OV."
  (let ((n (cl-position ov (corral-proto--live))))
    (overlay-put ov 'face 'corral-proto-region)
    (overlay-put ov 'before-string
                 (propertize (format "[%d]" (1+ (or n 0)))
                             'face '(:foreground "red" :weight bold)))
    (overlay-put ov 'after-string
                 (propertize (format "\n  ▶ %s\n" (overlay-get ov 'text))
                             'face 'corral-proto-note))))

(defun corral-proto--rerender-all ()
  "Renumber all markers."
  (mapc #'corral-proto--render (corral-proto--live)))

(defun corral-proto--at-point ()
  "Return the comment overlay at point."
  (or (cl-find-if (lambda (o) (overlay-get o 'corral-proto))
                  (overlays-at (point)))
      (user-error "No comment here")))

(defun corral-proto-add (text)
  "Comment on the active region or current line with TEXT."
  (interactive "sComment: ")
  (let* ((beg (if (use-region-p) (region-beginning) (line-beginning-position)))
         (end (if (use-region-p) (region-end) (line-end-position)))
         (ov (make-overlay beg end nil t nil)))
    (deactivate-mark)
    (overlay-put ov 'corral-proto t)
    (overlay-put ov 'text text)
    (push ov corral-proto--all)
    (setq corral-proto--all (nreverse (corral-proto--live)))
    (corral-proto--rerender-all)))

(defun corral-proto-edit ()
  "Edit the comment at point."
  (interactive)
  (let ((ov (corral-proto--at-point)))
    (overlay-put ov 'text
                 (read-string "Comment: " (overlay-get ov 'text)))
    (corral-proto--rerender-all)))

(defun corral-proto-delete ()
  "Delete the comment at point."
  (interactive)
  (delete-overlay (corral-proto--at-point))
  (corral-proto--rerender-all))

(defun corral-proto-next ()
  "Jump to the next comment in this buffer."
  (interactive)
  (let ((nxt (cl-find-if (lambda (o) (> (overlay-start o) (point)))
                         (sort (cl-remove-if-not
                                (lambda (o) (eq (overlay-buffer o)
                                                (current-buffer)))
                                (corral-proto--live))
                               (lambda (a b) (< (overlay-start a)
                                                (overlay-start b)))))))
    (if nxt (goto-char (overlay-start nxt)) (user-error "No more comments"))))

(defun corral-proto--format (ov)
  "Format overlay OV as text for the agent prompt."
  (with-current-buffer (overlay-buffer ov)
    (format "%s:%d: %s\n> %s"
            (file-name-nondirectory (or buffer-file-name (buffer-name)))
            (line-number-at-pos (overlay-start ov))
            (overlay-get ov 'text)
            (string-replace "\n" "\n> "
                            (buffer-substring-no-properties
                             (overlay-start ov) (overlay-end ov))))))

(defun corral-proto-send ()
  "Fake-send all comments (all files) to a chosen session."
  (interactive)
  (let ((ovs (corral-proto--live)))
    (unless ovs (user-error "No comments"))
    (let ((target (completing-read "Send to session: "
                                   '("claude:corral [idle]"
                                     "claude:auctor [working]"
                                     "claude:docs [blocked]")
                                   nil t)))
      (with-current-buffer (get-buffer-create "*PRT-01 prompt preview*")
        (erase-buffer)
        (insert (format "To: %s\n\nPlease address these review comments:\n\n"
                        target))
        (dolist (o ovs) (insert (corral-proto--format o) "\n\n"))
        (goto-char (point-min))
        (pop-to-buffer (current-buffer))))))

(defun corral-proto-list ()
  "List all pending comments across buffers."
  (interactive)
  (with-current-buffer (get-buffer-create "*PRT-01 comments*")
    (tabulated-list-mode)
    (setq tabulated-list-format [("#" 3 t) ("File" 14 t) ("Line" 5 t)
                                 ("Comment" 40 nil)])
    (setq tabulated-list-entries
          (let ((i 0))
            (mapcar (lambda (o)
                      (setq i (1+ i))
                      (list o (vector (number-to-string i)
                                      (buffer-name (overlay-buffer o))
                                      (number-to-string
                                       (with-current-buffer (overlay-buffer o)
                                         (line-number-at-pos
                                          (overlay-start o))))
                                      (overlay-get o 'text))))
                    (corral-proto--live))))
    (tabulated-list-init-header)
    (tabulated-list-print)
    (display-buffer (current-buffer))))

(defvar corral-proto-mode-map (make-sparse-keymap)
  "Keymap of `corral-proto-mode'.")

(dolist (b '(("C-c C-a" . corral-proto-add)
             ("C-c C-e" . corral-proto-edit)
             ("C-c C-d" . corral-proto-delete)
             ("C-c C-n" . corral-proto-next)
             ("C-c C-l" . corral-proto-list)
             ("C-c C-s" . nil)
             ("C-c M-s" . corral-proto-send)))
  (define-key corral-proto-mode-map (kbd (car b)) (cdr b)))

(define-minor-mode corral-proto-mode
  "PRT-01 prototype: review comments on a markdown buffer."
  :lighter " Cmt" :keymap corral-proto-mode-map)

(defun corral-proto--maybe-enable ()
  "Enable the mode in file buffers visiting markdown."
  (when (and buffer-file-name (string-match-p "\\.md\\'" buffer-file-name))
    (corral-proto-mode 1)))

(add-hook 'find-file-hook #'corral-proto--maybe-enable)
(dolist (b (buffer-list))
  (with-current-buffer b (corral-proto--maybe-enable)))
(message "PRT-01 loaded: C-c C-a add | C-c C-e edit | C-c C-d delete | C-c C-n next | C-c C-l list | C-c M-s send")

;;; prototype.el ends here
