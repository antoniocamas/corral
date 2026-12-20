# PRT-01 — ssh-mechanism-latency

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-12-19 |
| Source | RESULTS.md, prototype.el, run.sh, helper.py, t0-t18.el (measurement scripts, host remote-host; no git branch) |

## Question
Which way of reaching a remote machine (remote-host) gives local-grade QoE for a Kiro session, and does the existing classifier work unchanged on it?

## Verdict
- Sessions: plain ssh in vterm. Typing was judged fine by the author; echo equals the network round trip (63-88 ms), which no mechanism measured beats. The Kiro classifier works unchanged.
- Files: TRAMP over ssh, with the tuning the ablation supports (locks off, vc off); nothing installed on the remote. Opens ~0.55 s, save ~1.8 s after a ~4 s first connect.
- A remote helper (python stdio or remote Emacs daemon) is the fastest option (~one round trip per operation, 60-140 ms) but needs a file-name handler that does not exist; it stays a candidate, unbuilt.

## Learnings
- The login shell (tcsh) is not what makes TRAMP slow; per-operation round trips are.
- A vterm running ssh keeps the local `default-directory`; the remote directory must be known at launch.
- Polling over ssh per scrape tick is not viable (1-5 s per call); scraping reads the stream vterm already receives.
- tmux is the only measured way a session survives a dropped link; plain ssh kills it; mosh orphans it.
- Submitting in Kiro needs `vterm-send-string "\r"`, not `vterm-send-key "<return>"`.

## Rejected
- mosh: no echo benefit (Kiro draws its own cursor), leaks remote processes when the client dies.
- rclone sftp mount: reads 3.5-5.6 s.
- gvfs sftp mount: find-file 2.4 s even with locks off.
- sshfs: good per-operation numbers but find-file ~0.85 s, a mount step outside Emacs and a local install.
- rsync mirror: ~2 s per sync, conflict risk, does not fit large trees.

## Carry forward
- Q-02, Q-04, Q-05, Q-06, Q-07: answered in study/mechanism.md.
- ACT-001: the three unresolved classifier findings (transient idle, paste placeholder, trust dialog).
- Design's mechanism element: ssh in vterm, remote directory passed at launch, TRAMP for files.
- Not measured, so inferred or open: Claude Code remotely, a real network outage, other hosts, the remote-only way to disable vc.
