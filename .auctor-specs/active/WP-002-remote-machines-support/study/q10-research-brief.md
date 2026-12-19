# Q-10 research brief (handoff to a machine with web access)

Question (Q-10): Does herdr or another tool already handle coding-agent sessions on remote machines over ssh, and what should corral reuse or avoid?

The repo holds nothing on this: `docs/inspiration.md` covers only herdr's detection engine. The first pass had no web access. Do the research below, then write the answer into this file (replace "Findings"), set Q-10's row in `INDEX.md` to `closed` with `Closed` = the iteration and `Signal` = `expected` or `surprising`, and delete the Brief section.

## What corral already decided (do not re-open)
- A remote session is `ssh host ...` running in a LOCAL vterm; detection screen-scrapes the local buffer (study/mechanism.md).
- Files on the remote are reached through TRAMP, tuned (locks and vc off); no software on the remote.
- The remote helper (python or Emacs daemon over one ssh pipe) is a measured but unbuilt candidate (prototypes/PRT-01-ssh-mechanism-latency/OUTCOME.md).
- Bar: quality of experience; typing and file open/save must not feel laggy.

## What to look for
1. herdr (https://github.com/herdrdev/herdr, https://herdr.dev): any remote, ssh or multi-host feature, in the README, docs, issues and source. How it reaches a remote agent, how it detects state there, how it names sessions by host.
2. Emacs packages that run coding agents (Claude Code, Kiro, Codex, Gemini CLI, Aider, others) and say how they handle remote machines: ssh in a terminal buffer, TRAMP, a remote helper. Search MELPA, GitHub and Emacs forums for terms like "claude code emacs tramp", "agent-shell remote", "claude-code.el ssh", "vterm ssh agent", "eat ssh".
3. Other tools that supervise agent sessions across machines (tmux-based dashboards, agent multiplexers, VS Code Remote-SSH style helpers) and what mechanism they use.

## What to extract per tool
Name and link; how it reaches a remote machine; how it detects or shows session state remotely; what it requires on the remote; known problems (latency, disconnects, files); date and maintenance status; verdict for corral: reuse, adopt an idea, or avoid, and why.

## How to report
One line per tool in a table, then a few lines of consequences for corral's design. Ground every claim in a link; mark anything not verified as `inference`. Keep it to what changes a decision: if nothing found changes the PRT-01 verdict, say so.

## Findings
(not yet done)
