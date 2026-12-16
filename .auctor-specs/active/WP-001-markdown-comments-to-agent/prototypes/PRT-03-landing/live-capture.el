;;; live-capture.el --- PRT-03 THROWAWAY: paste-only capture in the author's own test sessions  -*- lexical-binding: t; -*-
;; Authorised by the author for *kiro-trading* and *antigravity-danger-trading*.
;; Pastes only (bracketed paste, never RET), saves the screen, then clears the
;; draft with backspaces from a timer so the daemon is never blocked for long.

(require 'cl-lib)

(defun prt3l--message (n)
  (mapconcat
   (lambda (i)
     (if (= i 1) "Review these comments:\n"
       (format "[%d] wp-012/plan.md:%d — comment text number %d %s"
               i (* i 3) i (if (= i n) "LANDMARK-LAST" (if (= i 2) "LANDMARK-FIRST" "filler filler filler")))))
   (number-sequence 1 n) "\n"))

(defun prt3l--screen (buf)
  (with-current-buffer buf
    (buffer-substring-no-properties (max (point-min) (- (point-max) 12000)) (point-max))))

(defun prt3l-capture (bufname tag n out)
  "Paste an N line message into BUFNAME and write the screen to OUT.  Returns char count."
  (let* ((buf (get-buffer bufname))
         (msg (prt3l--message n))
         (before (prt3l--screen buf)))
    (with-current-buffer buf (vterm-send-string msg t))
    (sleep-for 2)
    (accept-process-output (get-buffer-process buf) 1)
    (let* ((after (prt3l--screen buf))
           (cursor (with-current-buffer buf
                     (- (save-excursion (vterm-reset-cursor-point)) (max (point-min) (- (point-max) 12000))))))
      (with-temp-file out
        (insert (format "case: %s %d lines (%d chars)\nfirst-landmark-on-screen: %s\nlast-landmark-on-screen: %s\ncursor-offset-in-screen: %s\n"
                        tag n (length msg) (and (string-match-p "LANDMARK-FIRST" after) t)
                        (and (string-match-p "LANDMARK-LAST" after) t) cursor))
        (insert "\n=== BEFORE PASTE ===\n" before "\n=== AFTER PASTE ===\n" after "\n")))
    (length msg)))

(defun prt3l-clear (bufname nchars)
  "Send NCHARS backspaces to BUFNAME from a timer, 150 per tick."
  (let ((left nchars) timer)
    (setq timer
          (run-with-timer
           0.2 0.2
           (lambda ()
             (if (or (<= left 0) (not (buffer-live-p (get-buffer bufname))))
                 (cancel-timer timer)
               (with-current-buffer bufname
                 (dotimes (_ (min 150 left)) (vterm-send-backspace)))
               (setq left (- left 150))))))))

(defun prt3l-capture-slow (bufname n)
  "Paste N lines into BUFNAME, return the prompt-area tail after 2, 6 and 12 seconds."
  (let* ((buf (get-buffer bufname)) (msg (prt3l--message n)) out)
    (with-current-buffer buf (vterm-send-string msg t))
    (dolist (w '(2 4 6))
      (sleep-for w)
      (accept-process-output (get-buffer-process buf) 0.5)
      (push (format "--- t+%ss\n%s" (+ w (if out 2 0) (if (cddr out) 4 0))
                    (with-current-buffer buf
                      (buffer-substring-no-properties (max (point-min) (- (point-max) 500)) (point-max))))
            out))
    (mapconcat #'identity (nreverse out) "\n")))

(defun prt3l-poll (bufname n secs)
  "Paste N lines into BUFNAME, then every second for SECS seconds record the prompt line.
Returns a list of (SECONDS . PROMPT-LINE)."
  (let* ((buf (get-buffer bufname)) (msg (prt3l--message n)) out)
    (with-current-buffer buf (vterm-send-string msg t))
    (dotimes (i secs)
      (sleep-for 1)
      (accept-process-output (get-buffer-process buf) 0.2)
      (let* ((scr (prt3l--screen buf))
             (lines (split-string scr "\n"))
             (hit (cl-find-if (lambda (l) (string-match-p "\\`>\\|\\[Pasted\\|LANDMARK" l)) (reverse lines))))
        (push (cons (1+ i) (and hit (substring hit 0 (min 70 (length hit))))) out)))
    (nreverse out)))
