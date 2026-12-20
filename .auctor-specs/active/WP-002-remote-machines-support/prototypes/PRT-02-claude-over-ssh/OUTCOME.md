# PRT-02 — claude-over-ssh

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-12-20 |
| Source | prototype.el, run.sh, t1.el, log-t1.txt (host telperion, Claude Code 2.1.353, bash; no git branch) |

## Question
With Claude Code on telperion launched as `ssh -t telperion 'cd <dir> && claude'` in a local vterm, does corral's unchanged Claude classifier report working, blocked and idle correctly, and does the terminal title survive ssh?

## Verdict
Yes. The unchanged `corral-claude--classify` gave idle at startup, working then idle for a short and a long streaming turn, blocked on a permission dialog, and idle after Esc. The OSC title passes through ssh (`◐`/`◑ topic` while busy, `✳ topic` idle) and drives working as locally.

## Learnings
- Version 2.1.353 needed no classifier change (written against 2.1.296); the footer again reads `esc to interrupt` mid-turn.
- When the remote harness ends (`/exit`), ssh closes, the local shell stays live, the session stays tracked and reads `idle` (title `""`). An unreachable host and a command not found on the remote also read `idle`, the buffer showing ssh's or the remote shell's own error.
- Startup to visible prompt about 2 s.

## Rejected
- tmux: not tried (not installed on telperion or locally; the author installs it only if it becomes a requirement).

## Carry forward
- UC-002-01-S1, UC-002-03-S1: the Claude rows become `verified — invocation`.
- UC-002-01-S5, UC-002-02-S3: the panel state is `idle`, not `working`.
- UC-002-09: an ended remote session reads `idle`, as a bare local shell does; whether that is acceptable is the author's call.
- Not covered: the folder-trust dialog (did not appear for the scratch dir), a real network drop, Antigravity remotely.
