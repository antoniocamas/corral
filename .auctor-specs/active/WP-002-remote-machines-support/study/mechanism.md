# Mechanism: reaching a remote machine

Source for every claim: `prototypes/PRT-01-ssh-mechanism-latency/RESULTS.md` (OUTCOME.md there), measured on host remote-host with Kiro CLI 3.10.0. Claude Code was not measured remotely. Other hosts were not measured.

## Detection and typing (Q-04)
The Kiro classifier and prompt-state in corral work unchanged over ssh in vterm: idle, working and blocked all came out right, including the approval dialog. Kiro sets no terminal title, locally or remotely. Submit must use `vterm-send-string "\r"`. Three edge findings are open in ACT-001. Typing feel over ssh was tried by the author and judged fine.

## Directory and files (Q-02, Q-05)
A vterm buffer running ssh keeps the local `default-directory`; the remote directory must be passed at launch. File-to-session ownership via `file-in-directory-p` is lexical: same-host TRAMP file and directory match, a local directory against a remote file does not, and a different host does not. TRAMP needs the author's `tramp-shell-prompt-pattern` on remote-host (tcsh); without it the connection hangs. `project-current` on a non-git remote directory returns nil.

## Latency and cost (Q-06)
- Echo over ssh equals the round trip (63-88 ms); mosh and `vterm-timer-delay` change nothing.
- Classifier cost 0.85 ms per call; a separate `ssh host cmd` costs 1-5 s, so scraping must read the stream vterm already has, never poll the remote.
- TRAMP over ssh after a ~4 s first connect: open ~0.55 s and save ~1.8 s with locks and vc off; the remote shell, auto-save, backups and the cache setting made no measurable difference.
- Faster options exist but cost more: a remote helper or Emacs daemon gives one round trip per operation (60-140 ms) and needs a file-name handler that is not built; sshfs is fast per operation but needs a mount and a local install.

## Disconnects (Q-07)
Plain ssh kills the remote Kiro on drop. tmux keeps it alive: the turn completes while disconnected and reattach takes about 2 s with the state correct. mosh leaves orphaned server and Kiro processes when the client dies. A real network outage was not tested (a frozen client was).
