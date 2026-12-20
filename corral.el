;;; corral.el --- Side panel for coding-agent sessions -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Antonio Camas

;; Author: Antonio Camas
;; Version: 0.2.1
;; Package-Requires: ((emacs "29.1") (vterm "0.0.2"))
;; Keywords: tools, processes
;; URL: https://github.com/antoniocamas/corral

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

;; corral tracks coding-agent sessions (Claude Code, and later other
;; harnesses) running in vterm buffers, and shows them in a side
;; panel color-coded by state: working, blocked on your input, or
;; idle.  Inspired by studying herdr (https://herdr.dev), a similar
;; tool built as its own standalone terminal multiplexer -- corral
;; instead lives inside Emacs and relies on vterm already owning the
;; underlying processes, so it never needs to be one itself.
;;
;; Quickstart:
;;
;;   (require 'corral)
;;   M-x corral-show-panel
;;   M-x corral-launch-claude
;;
;; Review comments: with `corral-comments-mode' on, add a comment on a
;; region or a line of a file buffer, then send the pending ones to the
;; session that owns the file.  A file is owned by the session whose
;; directory contains it; where there is none, you assign one.  Sending
;; fills that session's prompt and never submits it: you read the
;; message and press RET yourself.  corral binds no key itself;
;; `corral-comments-map' is a prefix map for you to bind.
;;
;; Remote sessions: answer a launch command's directory prompt with a
;; TRAMP name such as /ssh:host:/path and the agent runs on that host
;; over ssh, in a local vterm.  On a host with a persistence tool
;; (tmux by default, see `corral-remote-hosts'), a dropped link shows
;; the session `disconnected' until it is reattached in the background,
;; and `corral-recover-sessions' reopens it after an Emacs restart.
;;
;; See examples/setup-corral.el.example for a short setup to copy: how
;; to install, register launch variants and bind keys.

;;; Code:

(require 'corral-core)
(require 'corral-vterm)
(require 'corral-panel)
(require 'corral-harness)
(require 'corral-remote)
(require 'corral-persist)
(require 'corral-claude)
(require 'corral-scrape)
(require 'corral-antigravity)
(require 'corral-kiro)
(require 'corral-comments)
(require 'corral-owner)
(require 'corral-send)
(require 'find-func)
(require 'lisp-mnt)

;;;###autoload
(defun corral-version ()
  "Show and return the version of corral, from the header of corral.el."
  (interactive)
  (let ((version (lm-version (find-library-name "corral"))))
    (message "corral %s" version)
    version))

(provide 'corral)
;;; corral.el ends here
