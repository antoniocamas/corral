;; PRT-02 helper: renders fringe+note screenshots from a throwaway Emacs.
(defun shot (name)
  (with-temp-file (concat default-directory name ".png")
    (set-buffer-multibyte nil) (insert (x-export-frames nil 'png))))
(defun go ()
  (setq prt2-place 'margin) (prt2-place-cycle)
  (switch-to-buffer "sample.md") (delete-other-windows)
  (run-at-time 1 nil (lambda () (shot "shot-fringe-note-markdown") (switch-to-buffer "sample.py")))
  (run-at-time 2 nil (lambda () (shot "shot-fringe-note-python") (kill-emacs))))
