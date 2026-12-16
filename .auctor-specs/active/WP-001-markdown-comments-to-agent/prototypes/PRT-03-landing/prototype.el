;;; prototype.el --- PRT-03 THROWAWAY: what does a big paste look like  -*- lexical-binding: t; -*-

;; Run (throwaway Emacs, GUI): see run.sh.  Starts one fresh session per case in a
;; trusted dir, pastes ONLY (bracketed paste, never RET), saves the screen,
;; kills the session.  Never touches another Emacs or session.

(require 'cl-lib)
(package-initialize)
(require 'vterm)

(defvar prt3-dir (expand-file-name "~/Workspace/emacs_devel/corral/"))
(defvar prt3-out (expand-file-name "captures/" (file-name-directory load-file-name)))
(defvar prt3-harnesses
  '((claude "claude" "❯")
    (kiro "kiro-cli chat" "›")
    (agy "agy" "\\[IDLE\\]")))
(defvar prt3-sizes '(5 30 120))

(defun prt3--message (n)
  (mapconcat
   (lambda (i)
     (if (= i 1) "Review these comments:\n"
       (format "[%d] wp-012/plan.md:%d — comment text number %d %s"
               i (* i 3) i (if (= i n) "LANDMARK-LAST" (if (= i 2) "LANDMARK-FIRST" "filler filler filler")))))
   (number-sequence 1 n) "\n"))

(defun prt3--screen (buf)
  (with-current-buffer buf
    (buffer-substring-no-properties (max (point-min) (- (point-max) 12000)) (point-max))))

(defun prt3--wait (buf regex secs)
  (let ((end (+ (float-time) secs)) (found nil))
    (while (and (not found) (< (float-time) end))
      (accept-process-output (get-buffer-process buf) 0.3)
      (setq found (string-match-p regex (prt3--screen buf))))
    found))

(defun prt3--case (name cmd prompt-re n)
  (let* ((default-directory prt3-dir)
         (bufname (format "*prt3-%s-%d*" name n))
         (buf (progn (vterm bufname) (get-buffer bufname)))
         (file (format "%s%s-%d.txt" prt3-out name n)))
    (set-process-query-on-exit-flag (get-buffer-process buf) nil)
    (prt3--wait buf "\\$ \\|# " 8)
    (with-current-buffer buf (vterm-send-string (concat cmd "\n")))
    (if (not (prt3--wait buf prompt-re 90))
        (with-temp-file file (insert "NO IDLE PROMPT SEEN\n" (prt3--screen buf)))
      (sleep-for 3)
      (let* ((idle (prt3--screen buf)))
        (with-current-buffer buf (vterm-send-string (prt3--message n) t))
        (sleep-for 3)
        (accept-process-output (get-buffer-process buf) 1)
        (let* ((after (prt3--screen buf))
               (cursor (with-current-buffer buf
                         (- (save-excursion (vterm-reset-cursor-point)) (max (point-min) (- (point-max) 12000))))))
          (with-temp-file file
            (insert (format "case: %s %d lines\nfirst-landmark-on-screen: %s\nlast-landmark-on-screen: %s\ncursor-offset-in-screen: %s\n"
                            name n (and (string-match-p "LANDMARK-FIRST" after) t)
                            (and (string-match-p "LANDMARK-LAST" after) t) cursor))
            (insert "\n=== BEFORE PASTE ===\n" idle "\n=== AFTER PASTE ===\n" after "\n")))))
    (when (buffer-live-p buf) (let ((kill-buffer-query-functions nil)) (kill-buffer buf)))))

(defun prt3-run ()
  (condition-case e
      (dolist (h prt3-harnesses)
        (dolist (n prt3-sizes)
          (prt3--case (nth 0 h) (nth 1 h) (nth 2 h) n)))
    (error (with-temp-file (concat prt3-out "ERROR.txt") (insert (format "%S" e)))))
  (with-temp-file (concat prt3-out "DONE") (insert "done"))
  (kill-emacs))

(run-at-time 2 nil #'prt3-run)
