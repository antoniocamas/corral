;;; prototype.el --- PRT-01 THROWAWAY: ssh mechanism latency  -*- lexical-binding: t; -*-

;; PROTOTYPE -- never tested, never merged into corral.  Loaded into an
;; isolated throwaway daemon (never the live Emacs).  Helpers to spawn
;; a vterm running a command, wait for screen text, time echo round
;; trips, and sample corral's classifier while a Kiro turn runs.

(add-to-list 'load-path "~/path/to/corral")
(add-to-list 'load-path (car (file-expand-wildcards "~/.emacs.d/elpa/vterm-*")))
(require 'cl-lib)
(require 'vterm)
(require 'corral)

(defvar prt-log-file nil)

(defun prt-log (fmt &rest args)
  "Append a formatted line to `prt-log-file'."
  (let ((line (apply #'format fmt args)))
    (when prt-log-file
      (write-region (concat line "\n") nil prt-log-file t 'silent))
    line))

(defun prt-spawn (name cmd)
  "Spawn a vterm NAME running CMD in a 200x50 window; return the buffer."
  (let ((vterm-shell cmd)
        (vterm-kill-buffer-on-exit nil)
        (vterm-max-scrollback 2000))
    (set-frame-size (selected-frame) 200 50)
    (let ((buf (get-buffer-create name)))
      (set-window-buffer (selected-window) buf)
      (with-current-buffer buf (vterm-mode))
      buf)))

(defun prt-pump (secs)
  "Let process output and timers run for SECS."
  (let ((end (+ (float-time) secs)))
    (while (< (float-time) end)
      (accept-process-output nil 0.005))))

(defun prt-text (buf)
  (with-current-buffer buf (buffer-substring-no-properties (point-min) (point-max))))

(defun prt-wait (buf regexp timeout)
  "Seconds until REGEXP shows in BUF's text, or nil after TIMEOUT."
  (let ((t0 (float-time)))
    (catch 'done
      (while (< (- (float-time) t0) timeout)
        (accept-process-output nil 0.002)
        (when (string-match-p regexp (prt-text buf))
          (throw 'done (- (float-time) t0))))
      nil)))

(defun prt-wait-count (buf str n timeout)
  "Seconds until STR occurs at least N times in BUF, or nil."
  (let ((t0 (float-time)))
    (catch 'done
      (while (< (- (float-time) t0) timeout)
        (accept-process-output nil 0.002)
        (when (>= (cl-count-if #'identity
                               (let (acc (pos 0) (txt (prt-text buf)))
                                 (while (setq pos (string-search str txt pos))
                                   (push t acc) (setq pos (1+ pos)))
                                 acc))
                  n)
          (throw 'done (- (float-time) t0))))
      nil)))

(defun prt-echo-rtt (buf n)
  "Return list of N echo round trips (seconds): keystroke string to output."
  (cl-loop for i from 1 to n
           for tag = (format "PRT%d_%d" i (random 100000))
           collect (let ((t0 (float-time)))
                     (with-current-buffer buf
                       (vterm-send-string (format "echo %s\n" tag)))
                     ;; the typed command also contains the tag; the
                     ;; output is the tag alone at line start.
                     (let ((r (prt-wait-count buf tag 2 10)))
                       (prt-pump 0.05)
                       (if r (- (float-time) t0 0.05) -1)))))

(defun prt-count (buf ch)
  (let ((n 0) (txt (prt-text buf)))
    (dotimes (i (length txt)) (when (eq (aref txt i) ch) (cl-incf n)))
    n))

(defun prt-key-rtt (buf n)
  "Return list of N single-keystroke echo times (seconds).
Types one rare char at the prompt and waits for its count on screen to rise."
  (cl-loop for i from 1 to n
           for ch = (aref "QJXZKW" (mod i 6))
           collect (let* ((before (prt-count buf ch))
                          (t0 (float-time))
                          (res nil))
                     (with-current-buffer buf (vterm-send-string (string ch)))
                     (while (and (not res) (< (- (float-time) t0) 5))
                       (accept-process-output nil 0.002)
                       (when (> (prt-count buf ch) before)
                         (setq res (- (float-time) t0))))
                     (with-current-buffer buf (vterm-send-string "\C-h"))
                     (prt-pump 0.3)
                     (if res res -1))))

(defun prt-stats (xs)
  (let* ((s (sort (copy-sequence xs) #'<))
         (n (length s)))
    (format "n=%d min=%.0fms med=%.0fms p90=%.0fms max=%.0fms"
            n (* 1000 (car s)) (* 1000 (nth (/ n 2) s))
            (* 1000 (nth (min (1- n) (floor (* 0.9 n))) s))
            (* 1000 (car (last s))))))

(defun prt-classify-now (buf)
  "Run corral's Kiro classifier on BUF's tail with its title bound."
  (let ((corral-scrape-title (buffer-local-value 'corral-vterm-title buf)))
    (corral-kiro--classify (corral--buffer-tail buf))))

(defun prt-med (xs) (let ((s (sort (copy-sequence xs) #'<))) (nth (/ (length s) 2) s)))
(defun prt-keytest (buf n)
  "Return (BLOCK-MS-MED . ECHO-MS-MED) for N vterm-send-key presses."
  (let (blocks echoes)
    (dotimes (i n)
      (let* ((ch (aref "QJXZKW" (mod i 6))) (before (prt-count buf ch)) (t0 (float-time)) res)
        (with-current-buffer buf (vterm-send-key (string ch)))
        (push (- (float-time) t0) blocks)
        (while (and (not res) (< (- (float-time) t0) 5))
          (accept-process-output nil 0.001)
          (when (> (prt-count buf ch) before) (setq res (- (float-time) t0))))
        (push (or res 5) echoes)
        (with-current-buffer buf (vterm-send-key "<backspace>"))
        (prt-pump 0.3)))
    (format "key block med=%.0fms echo med=%.0fms (echo max=%.0fms)"
            (* 1000 (prt-med blocks)) (* 1000 (prt-med echoes)) (* 1000 (apply #'max echoes)))))
(defun prt-pastetest (buf)
  "Time a 2000-char bracketed paste: (SEND-BLOCK . LANDED)."
  (let* ((txt (concat "ZPASTE" (make-string 2000 ?x) "END"))
         (t0 (float-time)))
    (with-current-buffer buf (vterm-send-string txt t))
    (let ((blk (- (float-time) t0))
          (landed (prt-wait buf "ZPASTE" 5)))
      (with-current-buffer buf (vterm-send-string "\C-u"))
      (prt-pump 0.3)
      (format "paste2000 send-block=%.0fms landed-after-return=%s" (* 1000 blk)
              (and landed (format "%.0fms" (* 1000 landed)))))))

(provide 'prototype)
;;; prototype.el ends here
