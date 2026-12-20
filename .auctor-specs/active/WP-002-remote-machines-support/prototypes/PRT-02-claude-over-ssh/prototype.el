;;; prototype.el --- PRT-02 THROWAWAY: Claude over ssh  -*- lexical-binding: t; -*-

;; PROTOTYPE -- never tested, never merged into corral.  Loaded into an
;; isolated throwaway daemon (never the live Emacs).  Spawns a vterm,
;; types a command, and samples corral's unchanged Claude classifier
;; and the recorded terminal title, logging every transition.

(add-to-list 'load-path "/home/antonio.camas.maestre/Workspace/emacs-devel/corral")
(add-to-list 'load-path (car (file-expand-wildcards "~/.emacs.d/elpa/vterm-*")))
(require 'cl-lib)
(require 'vterm)
(require 'corral)
(require 'corral-claude)

(defvar prt-log-file nil)
(defvar prt-t0 (float-time))

(defun prt-log (fmt &rest args)
  (let ((line (format "%7.2f %s" (- (float-time) prt-t0) (apply #'format fmt args))))
    (when prt-log-file (write-region (concat line "\n") nil prt-log-file t 'silent))
    line))

(defun prt-spawn (name cmd)
  "Spawn vterm NAME (local bash) and type CMD into it, as corral does."
  (let ((vterm-shell "/bin/bash --norc")
        (vterm-kill-buffer-on-exit nil)
        (vterm-max-scrollback 2000))
    (set-frame-size (selected-frame) 160 45)
    (let ((buf (get-buffer-create name)))
      (set-window-buffer (selected-window) buf)
      (with-current-buffer buf (vterm-mode))
      (prt-pump 0.8)
      (with-current-buffer buf (vterm-send-string (concat cmd "\n")))
      buf)))

(defun prt-pump (secs)
  (let ((end (+ (float-time) secs)))
    (while (< (float-time) end) (accept-process-output nil 0.01))))

(defun prt-title (buf) (buffer-local-value 'corral-vterm-title buf))

(defun prt-state (buf)
  (let ((corral-scrape-title (prt-title buf)))
    (corral-claude--classify (corral--buffer-tail buf))))

(defun prt-snap (buf label)
  "Log the bottom of BUF's screen under LABEL."
  (prt-log "SNAP %s state=%s title=%S\n%s\n---" label (prt-state buf) (prt-title buf)
           (corral-scrape-bottom-non-empty-lines (corral--buffer-tail buf) 14)))

(defun prt-watch (buf secs &optional until)
  "Sample BUF every 0.2 s for SECS, logging (state title) changes.
Stop early once the state equals UNTIL after having differed from it,
or, when UNTIL is a function, once it returns non-nil.  Return the
list of distinct (STATE . TITLE) seen, in order."
  (let ((end (+ (float-time) secs)) last seen left done)
    (while (and (not done) (< (float-time) end))
      (prt-pump 0.2)
      (let* ((st (prt-state buf)) (ti (prt-title buf)) (cur (cons st ti)))
        (unless (equal cur last)
          (prt-log "  %s title=%S" st ti)
          (push cur seen) (setq last cur))
        (cond ((functionp until) (setq done (funcall until buf)))
              (until (if (eq st until) (setq done left) (setq left t))))))
    (nreverse seen)))

(defun prt-screen-has (re) (lambda (buf) (string-match-p re (corral--buffer-tail buf))))

(provide 'prototype)
;;; prototype.el ends here
