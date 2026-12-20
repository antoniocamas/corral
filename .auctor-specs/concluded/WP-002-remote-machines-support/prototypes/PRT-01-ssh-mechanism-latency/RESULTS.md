# PRT-01 — measured results (host remote-host, Kiro CLI 3.10.0, Linux, tcsh login shell, Emacs 31.1)

All runs in throwaway Emacs daemons (run.sh), never the live Emacs. Experiment scripts: t0, t2, t3, t4, t6, t7, t9, t10, t11, t12, t13, t14 (.el).
Network round trip to remote-host: 63-77 ms (ping), the floor for any echo.

## Latency (Q-06)
- Local vterm: keystroke visible ~1-3 ms; command line ~100 ms (vterm redraw throttle).
- ssh in vterm: keystroke echo median 71-88 ms (= RTT); command line ~77 ms.
- `vterm-send-key` (interactive typing) blocks Emacs 0 ms. `vterm-send-string` blocks up to `vterm-timer-delay` (0.1 s) per call: ~65 ms for a 2000-char bracketed paste over ssh, 18 ms locally. `vterm-timer-delay` 0.1/0.03/0.01 changes remote echo time not at all.
- Each separate `ssh host cmd` call: 2.4-5.5 s plain, ~1.0 s over ControlMaster (remote tcsh startup dominates). Polling `tmux capture-pane` per scrape tick is therefore not viable; scraping must read the stream vterm already receives.
- Classifier cost: 0.85 ms per call on the tail.

## Detection over ssh in vterm (Q-04)
- corral-kiro--classify and --prompt-state work unchanged: idle -> working (150-190 ms after submit) -> idle at turn end; empty/draft prompt states correct.
- Blocked works: tool turn went working -> blocked when the approval dialog drew (~10.8 s), Esc -> idle ("Cancelled").
- Kiro sets no terminal title (corral-vterm-title stays nil), same as local.
- Kiro startup to visible prompt: 5.4-7.0 s.
- Gap (also local, by reading the classifier): the "Trust, continue / Don't trust, exit" folder dialog classifies as idle, not blocked.
- Submit: `vterm-send-key "<return>"` did NOT submit in Kiro; `vterm-send-string "\r"` did.
- Seen once, not reproduced: a transient `idle` between `working` and the approval dialog. Unresolved whether it is real or my loop.

## tmux (Q-07)
- Classifier works through tmux's status bar line.
- Plain ssh drop mid-turn: remote Kiro killed.
- tmux drop mid-turn: session and Kiro survive, turn completes while disconnected; reattach ~2 s, state idle, prompt empty.

## TRAMP / directory (Q-02, Q-05)
- Default TRAMP hangs on remote-host (tcsh prompt not matched); the author's `tramp-shell-prompt-pattern` in ~/.emacs.d/setup-files/setup-tramp.el fixes it.
- With it: first connect 6.1 s; then directory-files ~0.8 s, read 2 KB file ~2.3 s; cached file-exists 0 ms.
- A vterm buffer running ssh keeps the LOCAL `default-directory` after a remote `cd` (tcsh emits no directory sequence): the remote cwd must be known at launch.
- `file-in-directory-p` is lexical: same-host TRAMP file/dir -> t; local dir vs remote file -> nil; other host -> nil.
- `project-current` on the remote dir returned nil (no .git there), 1.3 s.

## Not measured
Claude Code remotely (not installed on remote-host); remote Emacs daemon option; keystroke/typing feel under real use; long-lived idle drift; local Kiro startup baseline.

## Side effects on remote-host
Kiro trust saved for /tmp/corral-prt01-scratch in ~/.kiro/workspace-roots/*/permissions.yaml (dir removed, entry remains); ~0.5 credits total in test turns; one test turn cancelled with Esc, nothing executed.

## mosh 1.4.0 (client local, mosh-server on remote-host)
- Typing echo: no better than ssh. Raw tcsh shell: 73-78 ms in predict=never/adaptive/always (mosh draws NO prediction when the remote shell is tcsh with an rprompt; with bash it predicts: 0 ms, underlined).
- Inside Kiro: no local prediction either (Kiro draws its own reverse-video block cursor, so mosh cannot predict the echo): 72-87 ms, same as ssh. Verified in a bare pty, outside Emacs/vterm.
- Launch to visible Kiro prompt: 5.6 s mosh vs 6.2 s ssh; `mosh host -- sh -c '...'` bypasses the tcsh login shell for the command.
- Detection under mosh: classifier, prompt-state and cursor-offset (1185) identical to ssh.
- Frozen client 15 s mid-turn (SIGSTOP/SIGCONT, not a real outage): both mosh and ssh resync in 0.11 s; the panel's view is stale `working` meanwhile in both. A real outage / roaming test was not possible without breaking the network.
- Leak: killing the local mosh-client leaves the remote mosh-server AND the Kiro under it running (orphans); plain ssh kills Kiro on drop. Closing a corral buffer would orphan remote sessions unless corral also tears down the remote.
- mosh has no scrollback (vterm only sees the screen; the scrape already only needs the bottom).
- Unconfirmed in both transports: a 5-line bracketed paste leaves prompt-state `draft` but the `N lines` placeholder regexp from corral-kiro--paste-placeholder did not match within 10 s (corral/Kiro mismatch, not a transport issue). Ctrl-U does not clear Kiro's draft.

## File access per mechanism (t15.el; fresh batch Emacs per variant, remote-host, ms; RTT 63-77)
Dir: /work/project. Single runs, not averaged.

| Operation | tramp ssh | tramp sshx | tramp ssh + remote-shell /bin/sh | tramp scp | gvfs sftp mount |
|---|---|---|---|---|---|
| connect (first access) | 4141 | 4651 | 4302 | 4347 | 174 (mount done beforehand) |
| directory-files | 662 | 933 | 782 | 695 | 179 |
| read small file, first | 1847 | 2082 | 1661 | 2529 | 284 |
| read small file, next | 304 | 327 | 292 | 489 | 338 |
| read 535 KB | 365 | 395 | 344 | 1633 | 1306 |
| find-file-noselect (defaults) | 1270 / 761 | 921 / 565 | 835 / 551 | 974 / 1686 | 5145 / 5447 |
| 20 uncached file-exists-p | 7291 | 4026 | 3810 | 4034 | 2381 |
| recursive listing (subdir) | 1258 | 325 | 330 | 427 | 949 |
| save small file | 1946 | 1468 | 1396 | 1655 | 909 |

Tweaks (create-lockfiles nil, vc-handled-backends nil, no auto-save, remote-file-name-inhibit-locks):
- tramp ssh + /bin/sh: find-file 505 / 469 ms, save 792 ms.
- gvfs: find-file 2419 / 2637 ms (still slow; lock files were half of it; the rest is unexplained).

Reading:
- Remote shell (tcsh vs /bin/sh) is NOT the main cost: ssh vs ssh+/bin/sh differ by ~10-20%.
- The ~4 s first connect is the same for every TRAMP method; gvfs paid it at mount time.
- Warm TRAMP per-op cost is 0.3-0.8 s, i.e. several round trips per op; find-file drops to ~0.5 s with locks/vc off.
- gvfs gives ~0.2-0.3 s per op on the fuse path, but Emacs find-file on it is slower than TRAMP by default.
- sshfs and rclone not installed locally and no sudo: not measured. A remote helper (VS Code-style server) and a mirror (rsync) were not measured.

## More file-access mechanisms (same dir; ms)
rclone 1.76.1 sftp mount (user-space binary, no cache, no root): connect 1260, directory-files 230, read small 3.5-5.6 s, read 535 KB 3351, find-file 3.5-3.9 s, save 2.7-3.5 s. Worse than TRAMP and gvfs; discarded. (Uncached file-exists 1-4 ms is the dir cache, not a real answer.)

Remote helper (t16.el + helper.py: python3 3.7 already on remote-host, persistent `ssh host exec python3` over stdio, JSON lines; the VS Code-server shape, ceiling of what a helper could give):
- first request incl. ssh connect 2543; each later request is one round trip: ls 63, stat 59-93, read small 67-172, write 59, delete 59.
- find-file emulation (stat + read) 138; recursive count of subdir done server-side in ONE request 59 (TRAMP: 325-1258).
- 20 sequential stats 1859 (about 93 each: 63 RTT + the client's 50 ms accept-process-output poll granularity).
- 535 KB read: reply arrived in 243 ms but my regexp parser overflowed (prototype bug); transfer time is credible, not a clean measurement.
- Needs python3 (or equivalent) on the remote: present on remote-host via a site-managed install python 3.7.17; Emacs 31.1, node 22, go, gcc also on remote-host. Not checked on other hosts.

Not measured yet: sshfs (installed on remote-host only, not locally; no sudo), rsync mirror, remote Emacs daemon as the helper, helper integrated with Emacs file handlers (find-file / project / vc through it).

## sshfs (mount remote-host:/ with reconnect,ServerAliveInterval=15; same dir; ms)
Defaults: connect 177, directory-files 125, read small 126-164, read 535 KB 459, find-file 2468 / 2386, 20 uncached file-exists 1188, recursive listing 284, save 803.
Tweaked (no lockfiles/vc/auto-save): read small 119, find-file 854 / 833, save 356.
Best per-op numbers of the file-access options except the helper; find-file still 0.85 s with defaults of Emacs minus locks/vc (the rest is unexplained). Mount is a separate step outside Emacs; mount dies if ssh dies (reconnect option set, not tested).

## rsync mirror (rsync -az over ssh; repo repo-a: 7443 files, 98 MB with .git, 46 MB without; ms)
- Initial pull: 5841 (no .git, 4086 files), 8764 (with .git, 7443 files).
- Resync with nothing changed: 2535 (the scan alone). One file pulled: 1937. One small file pushed: 2078.
- Local reads and find-file are local speed afterwards (not re-measured). The cost is a ~2 s sync per save/refresh, plus the initial pull, plus conflict handling for files changed on both sides (not tried).
- Does not fit a 1.8 GB / 20k-file tree like the project tree as a whole; only per-repo.

## Remote Emacs daemon as helper (t17.el; `emacs -Q --daemon=prt01` on remote-host, persistent `ssh remote-host exec sh`, one `emacsclient -e` per request; ms)
- First call incl. ssh connect 1784. Daemon RSS 35 MB, started and killed by the test (none left running).
- Later requests: ls 67, read small 69-71, find-file emulation (attributes + read) 67, 20 existence checks in ONE call 64 (20 separate calls 1423 = 71 each), recursive count of subdir 76, write 82, delete 63. All = one RTT (63-77) plus ~0-10 ms.
- 535 KB read 643 (elisp string printing and transfer).
- Same shape as the python stdio helper (t16), with arbitrary Emacs Lisp available server-side: batching and server-side filtering come for free; nothing to write on the remote beyond Emacs 31.1, which remote-host has . The helper still needs Emacs-side file-name handler integration to be used by find-file/project/vc: not built, not measured.

## TRAMP tuning ablation (t18.el; /ssh:remote-host:, each setting alone vs baseline, 2-3 runs each; ms)
ff1 = first find-file after connect (includes one-time costs), ff2/ff3 = next two files, exists = 20 repeated file-exists-p over 10 names, save = open+edit+save-buffer of a new file.

| Setting alone | ff1 | ff2 | ff3 | exists | save |
|---|---|---|---|---|---|
| baseline (3 runs) | 2937-4234 | 727-814 | 670-686 | 2017-2287 | 2591-3127 |
| remote-shell /bin/sh | 2626-2876 | 707-750 | 615-638 | 1854-2027 | 2555-3356 |
| remote-file-name-inhibit-locks | 2726-2790 | 672-699 | 658-677 | 1822-1973 | 1895-2168 |
| inhibit-auto-save(-visited) | 2816-2820 | 655-821 | 603-1147 | 1994-2323 | 2857-3185 |
| vc-handled-backends nil | 2180-2371 | 544-565 | 491-493 | 1932-2038 | 2233-2339 |
| remote-file-name-inhibit-cache 600 | 2998-3235 | 650-698 | 650-730 | 1976-2280 | 2731-3028 |
| make-backup-files nil | 3002-3057 | 681-692 | 618-739 | 2179-2457 | 2979-3353 |
| sh+locks+autosave+cache+nobackup | 3139-3912 | 742-773 | 717-754 | 1954-2093 | 1922-2091 |
| vc nil + locks (3 runs) | 2381-2776 | 547-672 | 527-972 | 2166-4331 | 1760-2136 |

Reading:
- Two settings matter: locks off (save about -800 ms, to ~2.0 s) and vc off (every open about -200 ms, i.e. 750 -> 550; first open about -700). Together: opens ~550 ms, save ~1.8 s.
- No measurable effect, within noise: remote-shell /bin/sh, auto-save inhibit, backups off, inhibit-cache 600. (Earlier "tcsh is not the cause" finding stands.)
- The 20 repeated existence checks stay ~2 s in every configuration, including the cache one: the cache did not remove those round trips in this test.
- vc-handled-backends nil is global, so it also disables vc on local files; the same effect through a remote-only setting (e.g. vc-ignore-dir-regexp) was not tested.
- Absolute numbers here are higher than in t15 (ff1 includes one-time costs on first open; save includes a new-file open). Compare rows within this table only.
