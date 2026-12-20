;;; prototype.el --- PRT-04 THROWAWAY: persistence templates  -*- lexical-binding: t; -*-

;; PROTOTYPE -- never tested, never merged into corral.  Loaded into an
;; isolated throwaway daemon (never the live Emacs).  Types the design's
;; launch/attach lines into a local vterm, samples corral's unchanged
;; classifiers and title, drops the link by killing the local ssh client,
;; and runs the exists/kill templates as background ssh calls.

(add-to-list 'load-path "/home/me/Workspace/emacs-devel/corral")
(add-to-list 'load-path (car (file-expand-wildcards "~/.emacs.d/elpa/vterm-*")))
(require 'cl-lib)
(require 'format-spec)
(require 'vterm)
(require 'corral)

(defvar prt-log-file nil)
(defvar prt-t0 (float-time))

(defun prt-log (fmt &rest args)
  (let ((line (format "%7.2f %s" (- (float-time) prt-t0) (apply #'format fmt args))))
    (when prt-log-file (write-region (concat line "\n") nil prt-log-file t 'silent))
    line))

;;;; The design's quoting and templates (F1, F3), inline

(defun prt-q (s)
  (if (string-match-p "\\`[A-Za-z0-9_./=:,+@%-]+\\'" s) s
    (concat "'" (replace-regexp-in-string "'" "'\\\\''" s t) "'")))

(defun prt-qdir (d)
  (if (string-match "\\`~\\(/\\|\\'\\)" d)
      (let ((r (substring d (match-end 0)))) (concat "~/" (if (string-empty-p r) "" (prt-q r))))
    (prt-q d)))

(defun prt-expand (tpl name cmd)
  (format-spec tpl (list (cons ?n name) (cons ?c (prt-q cmd)))))

(defun prt-launch-line (host dir tpl name cmd)
  (concat "ssh -t " host " "
          (prt-q (concat "cd " (prt-qdir dir) " && " (prt-expand tpl name cmd)))))

(defun prt-attach-line (host tpl name)
  (concat "ssh -t " host " " (prt-q (prt-expand tpl name ""))))

(defun prt-bg (host tpl name)
  "Run TPL for NAME on HOST as a background ssh; return the exit code."
  (let ((cmd (prt-expand tpl name "")))
    (with-temp-buffer
      (let ((code (call-process "ssh" nil t nil "-o" "BatchMode=yes" "-o" "ConnectTimeout=10"
                                host cmd)))
        (prt-log "  bg %s %S -> exit %s %s" host cmd code
                 (string-trim (replace-regexp-in-string "\\*\\*.*\n" "" (buffer-string))))
        code))))

;;;; vterm

(defun prt-pump (secs)
  (let ((end (+ (float-time) secs)))
    (while (< (float-time) end) (accept-process-output nil 0.01))))

(defun prt-spawn (name cmd)
  (let ((vterm-shell "/bin/bash --norc")
        (vterm-kill-buffer-on-exit nil)
        (default-directory (expand-file-name "~/")))
    (set-frame-size (selected-frame) 160 45)
    (let ((buf (get-buffer-create name)))
      (set-window-buffer (selected-window) buf)
      (with-current-buffer buf (vterm-mode))
      (prt-pump 0.8)
      (prt-type buf cmd)
      buf)))

(defun prt-type (buf line)
  (prt-log "  typed: %s" line)
  (with-current-buffer buf (vterm-send-string (concat line "\n"))))

(defun prt-title (buf) (buffer-local-value 'corral-vterm-title buf))

(defvar prt-classifier #'corral-claude--classify)

(defun prt-state (buf)
  (let ((corral-scrape-title (prt-title buf)))
    (funcall prt-classifier (corral--buffer-tail buf))))

(defun prt-bottom (buf n) (corral-scrape-bottom-non-empty-lines (corral--buffer-tail buf) n))

(defun prt-snap (buf label)
  (prt-log "SNAP %s state=%s title=%S\n%s\n---" label (prt-state buf) (prt-title buf)
           (prt-bottom buf 12)))

(defun prt-watch (buf secs &optional until)
  "Sample BUF every 0.2 s for SECS, logging (state title) changes.
Stop once the state is UNTIL after having differed, or UNTIL (a
function) returns non-nil.  Return the distinct states seen."
  (let ((end (+ (float-time) secs)) last seen left done)
    (while (and (not done) (< (float-time) end))
      (prt-pump 0.2)
      (let* ((st (prt-state buf)) (ti (prt-title buf)) (cur (cons st ti)))
        (unless (equal cur last)
          (prt-log "  %s title=%S" st ti)
          (push st seen) (setq last cur))
        (cond ((functionp until) (setq done (funcall until buf)))
              (until (if (eq st until) (setq done left) (setq left t))))))
    (delete-dups (nreverse seen))))

(defun prt-has (re) (lambda (buf) (string-match-p re (prt-bottom buf 20))))

;;;; Link (F7)

(defun prt-children (buf)
  (let* ((pid (process-id (get-buffer-process buf)))
         (f (format "/proc/%d/task/%d/children" pid pid)))
    (with-temp-buffer
      (insert-file-contents f)
      (mapcar #'string-to-number (split-string (buffer-string))))))

(defun prt-drop (buf)
  "Kill the local ssh client in BUF, as a dropped link would end it."
  (let ((kids (prt-children buf)))
    (prt-log "  children before drop: %S" kids)
    (dolist (k kids) (signal-process k 'KILL))
    (prt-pump 1.5)
    (prt-log "  children after drop: %S" (prt-children buf))))

(provide 'prototype)
;;; prototype.el ends here
