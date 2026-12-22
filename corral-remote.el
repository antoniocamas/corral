;;; corral-remote.el --- remote hosts, persistence tools and the ssh command -*- lexical-binding: t; -*-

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

;; A remote session is a local vterm whose shell runs
;; ssh -t HOST "cd DIR && COMMAND", quoted for the remote shell.  This
;; file builds that line from the TRAMP directory the launch prompt was
;; answered with.  It has no state and opens no connection.
;;
;; A persistence tool keeps the harness running on the host when the
;; link drops or Emacs closes, so the session can be reattached.
;; `corral-persist-tools' describes each tool by four command
;; templates, `corral-remote-hosts' picks one per host and
;; `corral-default-persist' covers every other host.  Connection
;; details (user, port, keys, jump hosts) belong in ~/.ssh/config.

;;; Code:

(require 'cl-lib)
(require 'format-spec)
(require 'corral-core)

(defcustom corral-persist-tools
  '(("tmux"
     :launch "tmux -L corral -f /dev/null start-server \\; set-option -g history-limit 50000 \\; new-session -A -s %n %c \\; set-option prefix None \\; set-option status off \\; set-option mouse off \\; set-option set-titles on \\; set-option set-titles-string '#{pane_title}' \\; set-option -s focus-events on \\; bind-key -n S-PPage copy-mode -eu"
     :attach "tmux -L corral attach-session -t %n"
     :exists "tmux -L corral has-session -t %n"
     :kill "tmux -L corral kill-session -t %n")
    ("none"))
  "Alist of (NAME . PLIST) describing how a remote harness is kept alive.
PLIST holds four shell command templates run on the host:

  `:launch'  start the harness inside the tool, typed in the session;
  `:attach'  reattach to it, typed in the session;
  `:exists'  exit 0 when it is still running, 1 when it is not;
  `:kill'    end it, run when the session's buffer is killed.

In each, %n is the session's persistent name in the tool and %c the
harness command as one shell word.  An entry with no `:launch' keeps
nothing alive: its sessions end with the link and are not remembered.
An entry with a `:launch' must have the other three.

The `tmux' entry runs a separate tmux server (socket `corral') with no
configuration file, no prefix key, status bar or mouse, the harness's
terminal title passed through and focus events on, so your own tmux
setup is untouched and nothing of tmux shows.

tmux, not Emacs, holds a remote session's scrollback: vterm only
receives a repaint of the visible screen.  The entry keeps 50000 lines
and binds Shift-PageUp, with no prefix, to tmux's copy mode, one page
up.  PageUp and PageDown then move in it, and PageDown past the bottom
leaves it."
  :type '(alist :key-type string :value-type plist)
  :group 'corral)

(defcustom corral-default-persist "tmux"
  "Name in `corral-persist-tools' used for a host with no `:persist'."
  :type 'string
  :group 'corral)

(defcustom corral-remote-hosts nil
  "Alist of (HOST . PLIST) of per-host settings.
HOST is the host as written in the TRAMP name.  An entry whose HOST is
equal to the host wins; otherwise the first entry whose HOST, read as
a regexp, matches the whole host.  PLIST key `:persist' is a name in
`corral-persist-tools' or an inline plist of the same shape; with no
entry or no `:persist', `corral-default-persist' applies.  Connection
details stay in ~/.ssh/config."
  :type '(alist :key-type string :value-type plist)
  :group 'corral)

(defconst corral-remote--methods '("ssh" "sshx" "scp" "scpx" "rsync")
  "TRAMP methods whose host a remote session can reach with ssh.")

(defun corral-remote--host-entry (host)
  "Return the `corral-remote-hosts' entry for HOST, or nil."
  (or (assoc host corral-remote-hosts #'string=)
      (cl-find-if (lambda (entry)
                    (string-match-p (concat "\\`\\(?:" (car entry) "\\)\\'")
                                    host))
                  corral-remote-hosts)))

(defun corral-remote-persist-resolve (spec &optional host)
  "Return the template plist of persistence SPEC, or nil for none.
SPEC is a name in `corral-persist-tools' or an inline plist.  A plist
with no `:launch' keeps nothing alive and gives nil.  Signal a
`user-error', naming HOST when given, for an unknown name or for a
`:launch' without `:attach', `:exists' or `:kill'."
  (let ((plist (if (stringp spec)
                   (let ((entry (assoc spec corral-persist-tools)))
                     (unless entry
                       (user-error "Unknown persistence tool `%s'%s" spec
                                   (if host (format " for %s" host) "")))
                     (cdr entry))
                 spec)))
    (when (plist-get plist :launch)
      (dolist (key '(:attach :exists :kill))
        (unless (plist-get plist key)
          (user-error "Persistence tool %s has `:launch' but no `%s'"
                      (if (stringp spec) (format "`%s'" spec) "entry")
                      key)))
      plist)))

(defun corral-remote-persist-for (host)
  "Return (SPEC . PLIST) for the persistence tool of HOST, or nil.
SPEC is what `corral-remote-hosts' (or `corral-default-persist') says
for HOST, a name or an inline plist; PLIST is its templates, see
`corral-remote-persist-resolve'.  Nil when HOST keeps nothing alive."
  (let* ((settings (cdr (corral-remote--host-entry host)))
         (spec (or (plist-get settings :persist) corral-default-persist))
         (plist (corral-remote-persist-resolve spec host)))
    (and plist (cons spec plist))))

(defun corral-remote-quote (word)
  "Return WORD quoted as one word for a POSIX or tcsh shell.
A WORD made only of letters, digits and `_./=:,+@%-' is returned
unchanged; any other is put in single quotes, each single quote
inside it closed, escaped with a backslash and reopened.  Signal a
`user-error' for a WORD holding a newline, which tcsh cannot carry
inside quotes."
  (cond ((string-search "\n" word)
         (user-error "Cannot pass a newline to a remote shell: %S" word))
        ((string-match-p "\\`[A-Za-z0-9_./=:,+@%-]+\\'" word) word)
        (t (concat "'" (string-replace "'" "'\\''" word) "'"))))

(defun corral-remote-expand (template name command)
  "Return TEMPLATE with %n replaced by NAME and %c by COMMAND.
COMMAND is quoted with `corral-remote-quote', so it reaches the tool
as one word; %% gives a literal %."
  (format-spec template `((?n . ,name) (?c . ,(corral-remote-quote command)))))

(defun corral-remote-new-name (suffix)
  "Return a new persistent session name for session SUFFIX.
It is `corral-', SUFFIX with every character other than a letter, a
digit, `_' or `-' turned into `-' and cut to 24 characters, then `-'
and 6 random hex digits.  It never holds `.' or `:', which tmux
refuses."
  (let ((clean (replace-regexp-in-string "[^A-Za-z0-9_-]" "-" suffix)))
    (format "corral-%s-%06x"
            (substring clean 0 (min 24 (length clean)))
            (random #x1000000))))

(defun corral-remote-target (dir)
  "Return the remote target of directory DIR, or nil when DIR is local.
The target is the plist (:host H :user U :directory D :localname L):
H, U and L come from DIR's TRAMP name, D is DIR with a trailing slash
and L has none unless it is `/'.  Nothing is expanded and no
connection is opened, so a `~' stays as typed.  Signal a `user-error'
for a name with several hops, a host with a port, or a method ssh
cannot reach."
  (when (file-remote-p dir)
    (let ((method (file-remote-p dir 'method))
          (host (file-remote-p dir 'host))
          (localname (file-remote-p dir 'localname)))
      (when (file-remote-p dir 'hop)
        (user-error "Cannot launch through several hops (%s); \
set a ProxyJump in ~/.ssh/config instead" dir))
      (when (string-search "#" host)
        (user-error "Cannot launch on a host with a port (%s); \
set the Port in ~/.ssh/config instead" host))
      (unless (member method corral-remote--methods)
        (user-error "Cannot launch over TRAMP method `%s'; use one of: %s"
                    method (string-join corral-remote--methods ", ")))
      (list :host host
            :user (file-remote-p dir 'user)
            :directory (file-name-as-directory dir)
            :localname (if (equal localname "/")
                           localname
                         (directory-file-name localname))))))

(defun corral-remote-ssh-target (target)
  "Return the ssh destination of TARGET, `USER@HOST' or `HOST'.
TARGET is a plist with `:host' and `:user', such as a session's."
  (let ((user (plist-get target :user)))
    (if user
        (concat user "@" (plist-get target :host))
      (plist-get target :host))))

(defun corral-remote--cd-word (localname)
  "Return LOCALNAME quoted for `cd', a leading `~' or `~user' kept bare."
  (if (string-match "\\`\\(~[^/]*\\)\\(?:/\\(.*\\)\\)?\\'" localname)
      (let ((home (match-string 1 localname))
            (rest (match-string 2 localname)))
        (cond ((null rest) home)
              ((string-empty-p rest) (concat home "/"))
              (t (concat home "/" (corral-remote-quote rest)))))
    (corral-remote-quote localname)))

(defun corral-remote--ssh-line (target remote-command)
  "Return the line typing ssh to TARGET running REMOTE-COMMAND."
  (format "ssh -t %s %s"
          (corral-remote-quote (corral-remote-ssh-target target))
          (corral-remote-quote remote-command)))

(defun corral-remote-command (target command persist name)
  "Return the line to type for running COMMAND at TARGET.
TARGET is a `corral-remote-target' plist.  With PERSIST, the template
plist of the host's persistence tool, COMMAND runs inside it under
the persistent NAME; with PERSIST nil it runs as is."
  (corral-remote--ssh-line
   target
   (format "cd %s && %s"
           (corral-remote--cd-word (plist-get target :localname))
           (if persist
               (corral-remote-expand (plist-get persist :launch) name command)
             command))))

(defun corral-remote-attach-command (target persist name)
  "Return the line to type for reattaching to NAME at TARGET.
TARGET is a plist with `:host' and `:user'; PERSIST is the template
plist of the tool keeping NAME alive."
  (corral-remote--ssh-line
   target (corral-remote-expand (plist-get persist :attach) name "")))

(provide 'corral-remote)
;;; corral-remote.el ends here
