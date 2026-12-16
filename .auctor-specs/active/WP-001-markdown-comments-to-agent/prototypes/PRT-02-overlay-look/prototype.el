;;; prototype.el --- PRT-02 THROWAWAY: how comments look  -*- lexical-binding: t; -*-

;;; Commentary:
;; THROWAWAY prototype, never tested, never copied into the project.
;; Run (throwaway Emacs, not your live one):
;;   emacs -Q -l prototype.el sample.md sample.py
;; Keys: m = cycle marker place (margin / fringe / in the note line)
;;       C-c c a add | e edit | d delete | n/p next/prev | l list
;;       s cycle style (A antigravity-like, B PRT-01 yellow) | x make stale
;; Mouse: mouse-1 on bubble or note = edit; mouse-3 = menu; on a
;; selected region mouse-3 = "Add comment".

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'tabulated-list)

(defgroup prt2 nil "PRT-02." :group 'tools)

(defface prt2-line
  '((((background light)) :background "#eef4ff" :extend t)
    (((background dark)) :background "#1d2a3f" :extend t))
  "Commented line or region.")
(defface prt2-region
  '((((background light)) :background "#dbe8ff" :underline "#3b6fd4")
    (((background dark)) :background "#2c4470" :underline "#6fa0ff"))
  "Commented text inside a line.")
(defface prt2-note
  '((((background light)) :foreground "#1a5fd0" :slant italic)
    (((background dark)) :foreground "#6fb0ff" :slant italic))
  "Inline note.")
(defface prt2-bubble
  '((((background light)) :foreground "#1a5fd0" :weight bold)
    (((background dark)) :foreground "#6fb0ff" :weight bold))
  "Margin bubble and number.")
(defface prt2-stale
  '((((background light)) :foreground "#b45500" :slant italic)
    (((background dark)) :foreground "#ffb060" :slant italic))
  "Stale comment.")
(defface prt2-style-b-region
  '((t :background "#fff3b0" :foreground "#222222"))
  "Style B region.")
(defface prt2-style-b-note
  '((t :foreground "#7a4b00" :background "#ffe8a3" :box t))
  "Style B note.")

(defvar prt2--all nil "Comment overlays in creation order.")
(defvar prt2-place 'margin
  "Marker place: margin, fringe, or note (number inside the note line).")
(defvar prt2-style 'a "Look: `a' or `b'.")

(defun prt2--live ()
  (setq prt2--all (cl-remove-if-not #'overlay-buffer prt2--all)))

(defun prt2--number (ov) (1+ (or (cl-position ov (prt2--live)) 0)))

(defun prt2--line-indent (pos)
  (save-excursion
    (goto-char pos)
    (current-indentation)))

(defun prt2--truncate (text width)
  (let ((one (car (split-string text "\n"))))
    (if (> (string-width one) width)
        (concat (truncate-string-to-width one (max 8 (- width 1))) "…")
      one)))

(defun prt2--menu (ov)
  (let ((map (make-sparse-keymap)))
    (define-key map [prt2-edit]
                `(menu-item "Edit comment" (lambda () (interactive) (prt2--edit ,ov))))
    (define-key map [prt2-del]
                `(menu-item "Delete comment" (lambda () (interactive) (prt2--delete ,ov))))
    (define-key map [prt2-stale]
                `(menu-item "Mark stale (demo)" (lambda () (interactive) (prt2--toggle-stale ,ov))))
    map))

(defun prt2--click-keymap (ov)
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1]
                (lambda (e) (interactive "e")
                  (select-window (posn-window (event-start e)))
                  (prt2--edit ov)))
    (define-key map [mouse-3]
                (lambda (e) (interactive "e")
                  (select-window (posn-window (event-start e)))
                  (let ((cmd (x-popup-menu e (prt2--menu ov))))
                    (when cmd (call-interactively (lookup-key (prt2--menu ov) (vconcat cmd)))))))
    map))

(defun prt2--render (ov)
  (with-current-buffer (overlay-buffer ov) (prt2--render-1 ov)))

(defun prt2--render-1 (ov)
  (let* ((n (prt2--number ov))
         (text (overlay-get ov 'text))
         (stale (overlay-get ov 'stale))
         (beg (overlay-start ov))
         (win (get-buffer-window (overlay-buffer ov)))
         (width (if win (- (window-body-width win) (if (eq prt2-place (quote margin)) 14 22)) 70))
         (indent (make-string (prt2--line-indent beg) ?\s))
         (km (prt2--click-keymap ov))
         (help (format "Comment %d: %s\nmouse-1 edit, mouse-3 menu" n text)))
    (if (eq prt2-style 'b)
        (progn
          (overlay-put ov 'face 'prt2-style-b-region)
          (overlay-put ov 'before-string
                       (propertize (format "[%d]" n) 'face '(:foreground "red" :weight bold)))
          (overlay-put ov 'after-string
                       (propertize (format "\n  ▶ %s%s\n" (if stale "STALE " "") text)
                                   'face 'prt2-style-b-note
                                   'keymap km 'mouse-face 'highlight 'help-echo help)))
      (let ((icon (propertize (format "%s%d" (if stale "⚠" "💬") n)
                              'face (if stale 'prt2-stale 'prt2-bubble)
                              'keymap km 'mouse-face 'highlight 'help-echo help)))
        (overlay-put ov 'face (if (overlay-get ov 'inline) 'prt2-region 'prt2-line))
        (overlay-put ov 'before-string
                     (pcase prt2-place
                       ('margin (propertize " " 'display `((margin left-margin) ,icon)))
                       ('fringe (propertize " " 'display
                                            `(left-fringe right-triangle
                                                          ,(if stale 'prt2-stale 'prt2-bubble))
                                            'keymap km 'help-echo help))
                       (_ nil)))
        (overlay-put ov 'after-string
                     (propertize (format "\n%s┕ %s%s%s" indent
                                         (if (eq prt2-place 'margin) "" (concat icon " "))
                                         (if stale "stale: old text gone — " "")
                                         (prt2--truncate text width))
                                 'face (if stale 'prt2-stale 'prt2-note)
                                 'keymap km 'mouse-face 'highlight 'help-echo help))))))

(defun prt2--rerender ()
  (mapc #'prt2--render (prt2--live)))

(defun prt2--at-point ()
  (or (cl-find-if (lambda (o) (overlay-get o 'prt2))
                  (overlays-in (line-beginning-position) (1+ (line-end-position))))
      (user-error "No comment here")))

(defun prt2--make (beg end text &optional inline)
  (let ((ov (make-overlay beg end nil t nil)))
    (overlay-put ov 'prt2 t)
    (overlay-put ov 'text text)
    (overlay-put ov 'inline inline)
    (setq prt2--all (append (prt2--live) (list ov)))
    ov))

(defun prt2-add (text)
  "Comment the region or line with TEXT."
  (interactive "sComment: ")
  (let* ((reg (use-region-p))
         (beg (if reg (region-beginning) (line-beginning-position)))
         (end (if reg (region-end) (line-end-position)))
         (inline (and reg (<= (count-lines beg end) 1)
                      (> beg (save-excursion (goto-char beg) (line-beginning-position))))))
    (deactivate-mark)
    (prt2--make beg end text inline)
    (prt2--rerender)))

(defun prt2--edit (ov)
  (overlay-put ov 'text (read-string "Comment: " (overlay-get ov 'text)))
  (prt2--rerender))
(defun prt2-edit () (interactive) (prt2--edit (prt2--at-point)))
(defun prt2--delete (ov) (delete-overlay ov) (prt2--rerender))
(defun prt2-delete () (interactive) (prt2--delete (prt2--at-point)))
(defun prt2--toggle-stale (ov)
  (overlay-put ov 'stale (not (overlay-get ov 'stale))) (prt2--rerender))
(defun prt2-stale () (interactive) (prt2--toggle-stale (prt2--at-point)))

(defun prt2-place-cycle ()
  "Cycle the marker place: margin, fringe, note."
  (interactive)
  (setq prt2-place (pcase prt2-place ('margin 'fringe) ('fringe 'note) (_ 'margin)))
  (dolist (b (buffer-list))
    (with-current-buffer b
      (when (cl-some (lambda (o) (eq (overlay-buffer o) b)) prt2--all)
        (setq left-margin-width (if (eq prt2-place 'margin) 5 0))
        (dolist (w (get-buffer-window-list b))
          (set-window-margins w (if (eq prt2-place 'margin) 5 0) 0)))))
  (prt2--rerender)
  (message "PRT-02 marker place: %s" prt2-place))

(defun prt2-style-cycle ()
  "Switch between look A (antigravity-like) and B (yellow, PRT-01)."
  (interactive)
  (setq prt2-style (if (eq prt2-style 'a) 'b 'a))
  (prt2--rerender)
  (message "PRT-02 style %s" prt2-style))

(defun prt2-next ()
  (interactive)
  (let ((nxt (cl-find-if (lambda (o) (and (eq (overlay-buffer o) (current-buffer))
                                          (> (overlay-start o) (line-end-position))))
                         (sort (copy-sequence (prt2--live))
                               (lambda (a b) (< (overlay-start a) (overlay-start b)))))))
    (if nxt (goto-char (overlay-start nxt)) (user-error "No further comment"))))
(defun prt2-prev ()
  (interactive)
  (let ((p (cl-find-if (lambda (o) (and (eq (overlay-buffer o) (current-buffer))
                                        (< (overlay-start o) (line-beginning-position))))
                       (sort (copy-sequence (prt2--live))
                             (lambda (a b) (> (overlay-start a) (overlay-start b)))))))
    (if p (goto-char (overlay-start p)) (user-error "No previous comment"))))

(defun prt2--list-buttons (ov)
  (let ((e (make-sparse-keymap)) (d (make-sparse-keymap)))
    (define-key e [mouse-1] (lambda () (interactive) (prt2--edit ov) (prt2-list)))
    (define-key d [mouse-1] (lambda () (interactive) (prt2--delete ov) (prt2-list)))
    (concat (propertize "✎" 'keymap e 'mouse-face 'highlight 'help-echo "Edit this comment")
            " "
            (propertize "✕" 'keymap d 'mouse-face 'highlight 'help-echo "Delete this comment"))))

(defun prt2-list ()
  "List comments across buffers; RET or mouse-1 jumps."
  (interactive)
  (with-current-buffer (get-buffer-create "*PRT-02 comments*")
    (prt2-list-mode)
    (setq tabulated-list-format [("" 5 nil) ("" 4 nil) ("File" 14 t) ("Line" 5 t) ("Owner" 10 t) ("Comment" 0 nil)])
    (setq tabulated-list-entries
          (mapcar (lambda (o)
                    (let ((st (overlay-get o 'stale))
                          (file (buffer-name (overlay-buffer o))))
                      (list o (vector
                               (propertize (format "%s%d" (if st "⚠" "💬") (prt2--number o))
                                           'face (if st 'prt2-stale 'prt2-bubble))
                               (prt2--list-buttons o)
                               file
                               (number-to-string (with-current-buffer (overlay-buffer o)
                                                   (line-number-at-pos (overlay-start o))))
                               (propertize (if (string-suffix-p ".py" file) "trading" "auctor") 'face 'shadow)
                               (propertize (concat (if st "stale · " "") (overlay-get o 'text))
                                           'face (if st 'prt2-stale 'prt2-note))))))
                  (prt2--live)))
    (tabulated-list-init-header)
    (tabulated-list-print)
    (display-buffer (current-buffer))))

(defun prt2-list-jump (&optional event)
  (interactive (list last-nonmenu-event))
  (when (mouse-event-p event) (mouse-set-point event))
  (let ((ov (tabulated-list-get-id)))
    (when (and ov (overlay-buffer ov))
      (pop-to-buffer (overlay-buffer ov))
      (goto-char (overlay-start ov)))))

(defvar prt2-list-mode-map
  (let ((m (make-sparse-keymap)))
    (set-keymap-parent m tabulated-list-mode-map)
    (define-key m (kbd "RET") #'prt2-list-jump)
    (define-key m [mouse-1] #'prt2-list-jump)
    m))
(define-derived-mode prt2-list-mode tabulated-list-mode "PRT2-list" "PRT-02 list.")

(defvar prt2-map
  (let ((m (make-sparse-keymap)))
    (dolist (b '(("a" . prt2-add) ("e" . prt2-edit) ("d" . prt2-delete)
                 ("n" . prt2-next) ("p" . prt2-prev) ("l" . prt2-list)
                 ("s" . prt2-style-cycle) ("m" . prt2-place-cycle) ("x" . prt2-stale)))
      (define-key m (kbd (car b)) (cdr b)))
    m))

(defun prt2--context-menu (menu click)
  (when (use-region-p)
    (define-key-after menu [prt2-add]
      '(menu-item "Add comment" prt2-add)))
  menu)

(define-minor-mode prt2-mode
  "PRT-02 look prototype."
  :global t
  :lighter " Cmt"
  :keymap (let ((m (make-sparse-keymap))) (define-key m (kbd "C-c c") prt2-map) m)
  (if prt2-mode
      (add-hook 'context-menu-functions #'prt2--context-menu)
    (remove-hook 'context-menu-functions #'prt2--context-menu)))

(defun prt2--setup-buffer ()
  (setq left-margin-width 5)
  (display-line-numbers-mode 1)
  (set-window-margins (selected-window) 5 0))

(defun prt2--demo ()
  "Pre-populate sample.md and sample.py."
  (let ((md (find-buffer-visiting (expand-file-name "sample.md" default-directory)))
        (py (find-buffer-visiting (expand-file-name "sample.py" default-directory))))
    (when md
      (with-current-buffer md
        (prt2--setup-buffer)
        (goto-char (point-min)) (search-forward "Extract the retry predicate from the scheduler.")
        (prt2--make (line-beginning-position) (line-end-position) "why three retries? the scheduler may not distinguish retrying from failed here at all")
        (search-forward "Add the badge")
        (prt2--make (match-beginning 0) (line-end-position) "split this step: card layout vs. badge colour")
        (goto-char (point-min)) (search-forward "retrying from failed")
        (prt2--make (match-beginning 0) (match-end 0) "define both words" t)
        (goto-char (point-min)) (search-forward "The scheduler may not")
        (let ((ov (prt2--make (line-beginning-position) (line-end-position) "this paragraph was rewritten away")))
          (overlay-put ov 'stale t))))
    (when py
      (with-current-buffer py
        (prt2--setup-buffer)
        (goto-char (point-min)) (search-forward "DEFAULT_LOG_FORMAT")
        (prt2--make (line-beginning-position) (line-end-position) "this code now is more complicated. Probably it should live in a constant at module level and be shared with the evaluation step instead of here")
        (goto-char (point-min)) (search-forward "for attempt")
        (prt2--make (line-beginning-position) (save-excursion (forward-line 5) (line-end-position)) "extract this loop into _run_with_retries")))
    (prt2--rerender)))

(prt2-mode 1)
(add-hook 'window-size-change-functions (lambda (_) (prt2--rerender)))
(run-at-time 0.3 nil #'prt2--demo)
(message "PRT-02: C-c c a/e/d/n/p/l, s = switch style, x = stale; mouse-1/3 on a bubble or note")

;;; prototype.el ends here
