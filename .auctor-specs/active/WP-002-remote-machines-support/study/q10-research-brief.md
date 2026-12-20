# Q-10 — Prior art for remote agent sessions

Question: Does herdr or another tool already handle coding-agent sessions on remote machines over ssh, and what should corral reuse or avoid?

Web research. Claims are from the cited pages; `inference` marks the rest. Pages fetched by summarising agent: quotes from agent-shell's README are second-hand.

## Findings

| Tool | Reaches remote by | State remotely | Needs on remote | Known problems / status | Verdict for corral |
|---|---|---|---|---|---|
| [herdr](https://herdr.dev) + [herdr-core](https://github.com/herdrdev/herdr-core) | `hc machine add user@host`; `ssh box hc connect` speaks JSON-RPC over stdin/stdout; local core merges terminal lists | OSC 7501 reported by the program; "does not guess from screen text" | `hc` binary on remote (offers to copy it); systemd lingering for survival past logout | Retries lost links (2, 5, then every 10 min); must reattach after reconnect; reboot kills programs. Machine name is local (`--name`), terminals addressed `box/t3` | Avoid the architecture (remote install, contradicts "nothing on remote"). Adopt ideas: host label as prefix in names (`box/t3`); local alias, not remote hostname; ssh-stdio as transport matches the unbuilt helper candidate |
| [agent-shell](https://github.com/xenodium/agent-shell) (ACP, not a terminal) | TRAMP: "When `default-directory` is remote, the agent is started on the remote host via TRAMP" | ACP protocol, not scraping | agent found via `tramp-remote-path`, must speak ACP | Hang at "Loading..." with default TRAMP shell, "Method not found: initialize" from terminal echo ([#872](https://github.com/xenodium/agent-shell/issues/872)); no password prompts with direct async; multi-hop falls back | Avoid for sessions (TRAMP process over a pty has echo/hang issues; different model from vterm). Confirms PRT-01: TRAMP for files, not for the session |
| [agent-shell-tramp](https://github.com/junyi-hou/agent-shell-tramp) | TRAMP file handlers; path translation local↔TRAMP; remote transcripts stored locally | n/a | Emacs 29.1+, acp.el, TRAMP long-lived processes | 27 stars, 31 commits, one open issue | Idea only: translate remote paths ↔ TRAMP names at the boundary |
| [claude-code.el](https://github.com/stevemolitor/claude-code.el) | Nothing native; starts vterm/eat from a TRAMP `default-directory` | none remote | `claude` on `tramp-remote-path` or absolute `claude-code-program` | [#131](https://github.com/stevemolitor/claude-code.el/issues/131) open since 2026-03: `executable-find` misses remote path (fix [PR #148](https://github.com/stevemolitor/claude-code.el/pull/148) unreviewed); maintainer "not a tramp user"; [#5](https://github.com/stevemolitor/claude-code.el/issues/5) no native ssh | Avoid TRAMP-launched terminal. Lesson: binary path on remote is a per-host variant field (matches Q-08); remote `.profile`/`.bashrc` not sourced under TRAMP, ssh in vterm sidesteps it |
| [claudemacs](https://github.com/cpoile/claudemacs) | Local only (eat/ghostel); no TRAMP/ssh mention | n/a | n/a | n/a | Nothing to reuse |
| tmux-based multi-host dashboards: [cockpit](https://github.com/catid/cockpit), muxherd, [NTM](https://pkg.go.dev/github.com/shahbajlive/ntm), amux, tmux-ide, StarAgent, scmux, letee | Per search snippets only: ssh with connection reuse polling remote tmux; tmux on remote so sessions survive drops | tmux state / polling | tmux, key-based non-interactive ssh | Young projects; not read in depth (`inference` beyond the snippets); muxherd page unreadable (bot challenge) | Confirms tmux as the only drop-surviving layer (PRT-01). Polling ssh per tick is what PRT-01 measured as non-viable (1-5 s) unless multiplexed |

No Emacs package found that supervises state of agents on remote hosts; not exhaustive (one search per angle, no MELPA index query).

## Consequences for corral
- PRT-01 verdict unchanged: ssh in a local vterm for sessions, TRAMP for files, nothing on the remote. No tool found beats it under the "no remote software" constraint.
- Everyone who uses TRAMP to start the agent process hits PATH or pty problems (claude-code.el #131, agent-shell #872). Reinforces ssh-in-vterm.
- Variant field: remote binary path per host (Q-08).
- Naming: show a local alias as `host/session` style prefix (herdr), never derive it only from the remote hostname (Q-09).
- herdr's OSC 7501 status is the opposite approach (agent self-reports). Only usable if the remote agent emits it; Claude Code and Kiro do not today (`inference`). Keep scraping.
- Open and unverified: herdr `security.md`, agent-shell commit dates, whether the tmux dashboards survive real use.
