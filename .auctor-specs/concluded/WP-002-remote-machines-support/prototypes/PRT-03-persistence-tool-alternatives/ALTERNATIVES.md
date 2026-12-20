# PRT-03 — alternatives to tmux for keeping a remote harness alive

Web research (one search per angle, README-level, 2026-12-20) plus `command -v` on the local machine. The remote (bash-host) probe failed (`Host key verification failed` from this session), so remote state is `unverified`; PRT-02 recorded tmux absent there. Everything not marked otherwise is `unverified` against corral.

## What corral needs from the tool

Only: run `harness` under a named session on the remote; `ssh -t host <tool attach-or-create name harness>` from the local vterm; survive link drop; reattach shows correct screen. Windows, panes, tabs are unused. Corral scrapes the vterm screen and the OSC title, so the tool must not alter what the harness draws.

## Candidates

| Tool | Kind | Learning cost for author | Effect on scraping | Install on old host | Install on modern host | Spread / health |
|---|---|---|---|---|---|---|
| **tmux** | full multiplexer | Zero if corral hides it (`tmux new -A -s N cmd`, status off); else prefix key (C-b) and copy-mode surprises. Scrollback and mouse owned by tmux, not vterm | Redraws via its own terminal model; status bar and title passthrough need options (`set-titles`, `allow-passthrough`). Classifier verified via status line for Kiro (PRT-01) | Needs libevent + ncurses; build from source or `--enable-static` gists exist; not on bash-host | In every distro repo | Ubiquitous; actively maintained |
| **GNU screen** | full multiplexer | Same as tmux, older idioms (C-a). `screen -dRR name cmd` | Same class of risk as tmux; older terminal model, weaker truecolor/OSC handling (`unverified`) | Present on many old boxes; **installed locally** (`/usr/bin/screen`); bash-host unknown | Repos, often preinstalled | Very spread, slow maintenance (`unverified`) |
| **dtach** | pure detach, no UI | Minimal: `dtach -A sock cmd`, detach key C-\ ; nothing else to learn | Raw byte pass-through, no status bar, no redraw of its own. Reattach redraw only by sending SIGWINCH/C-l, so the screen after reattach may be blank until the harness repaints (`unverified`) | Tiny C, no deps beyond libc; builds in seconds | Debian 0.9-8 (2025); in most repos | Old, stable, low churn |
| **abduco** | pure detach, no UI | Same as dtach (`abduco -A name cmd`) | Same pass-through | Tiny C, trivial build | Debian 0.6-1 re-entered 2026; not in every distro | Suckless-style, sparse releases |
| **shpool** | persistence service (Rust) | `shpool attach name`; ssh-config `RemoteCommand` flow documented. One client per session | Keeps an in-memory VT render to repaint on reattach, so screen restores correctly; native scrollback preserved | Rust binary; glibc floor and daemon/systemd needs `unverified` | cargo / some packagers | Young, active |
| **zmx** | persistence (Zig) | `zmx attach name`; `zmx run` without attaching; prints scrollback as text | Same idea as shpool | Brew/mise/Nix or build with Zig 0.15; poor fit for old hosts | Brew/mise/Nix | Very young |
| **zellij** | full multiplexer (Rust) | Largest: own UI, modes, layouts. Worst fit for "invisible" use | Draws its own UI frame inside the terminal; heaviest scraping interference | gnu build needs glibc ≥ 2.17; static musl build lacks the terminal feature | Binaries, cargo, repos | Popular, active |
| **dvtm** | tiling multiplexer on dtach/abduco | Needs its own keys | UI frame | Tiny | Debian orphaned (2025) | Dying |
| **mosh** | roaming transport | none | n/a | n/a | n/a | Already rejected: PRT-01 (orphans harness, no echo gain) |
| **None (plain ssh)** | do nothing | none | none | n/a | n/a | Harness dies on drop (PRT-01); matches vision "persistence not required" |

Not candidates: tmate (relay service), Eternal Terminal (needs a daemon on both ends), herdr (self-reporting, rejected in Q-10).

## Answers to the author's questions

- **Modern alternatives?** shpool and zmx are the modern ones, and both do only persistence, the one job corral wants. Zellij is modern but it is a bigger multiplexer, not a smaller tmux.
- **Must the author learn them?** Only if they type into the multiplexer layer. Corral launches and reattaches by name, so the user sees the harness and never the tool. Learning cost then drops to near zero for every candidate; it matters only when debugging by hand on the remote. dtach/abduco/shpool/zmx have 1-2 commands; tmux/screen have a prefix-key system; zellij has modes.
- **Value of a less-spread tool?** Small gain, real cost. Gain: no UI, no scrollback or title interference, lighter. Cost: absent from remote repos (the author installs it on every host), single maintainers, young projects can change CLI, and the next person debugging a remote finds tmux, not shpool. dtach is the exception: tiny, old, stable, packaged.
- **Old and modern hosts?** Best: dtach/abduco (C, libc only, source builds in seconds, no root needed), then tmux (two library deps, static build recipes exist), screen (often already there). Worst: Rust/Zig tools on old glibc or non-x86; zellij gnu build needs glibc ≥ 2.17.

## Shapes for Design

- **A. tmux, hidden.** `ssh -t host 'tmux new -A -s corral-N harness'`, status bar off. Most proven (PRT-01 measured it with Kiro). Deps and install on each host are the author's.
- **B. Pure-detach (dtach or abduco).** Smallest remote footprint and no scraping interference; risk is repaint on reattach and a detached-while-drawing screen. Needs a code prototype to settle.
- **C. Persistence service (shpool).** Cleanest behaviour (VT restore, native scrollback), highest install risk on old hosts.
- **D. Tool-agnostic launch.** The variant's launch template takes a per-host `persist-command` (tmux, dtach, none). Design avoids choosing one tool now. Costs one config field, which Q-08 (per-host binary path) already motivates.

## Recommendation

**D, with tmux as first supported value and plain ssh as default.** Persistence is not a user requirement (VISION §2), tmux is the only tool actually measured against the harnesses, and the per-host field absorbs the old-host problem: use whatever the host has. Try **dtach** next as the lightweight second value, since it is the only alternative that is tiny, old-host safe and packaged.

Would change it: a code prototype showing dtach reattach repaints a Claude or Kiro screen correctly and the classifier reads it, which would make B the default. Or the author deciding the remote must carry no libraries, which favours dtach.

## Sources

- [shpool README](https://github.com/shell-pool/shpool) — persistence only, VT render, one client, ssh-config flow
- [zmx](https://github.com/neurosnap/zmx) — Zig 0.15 build, brew/mise/nix
- [Zellij installation](https://zellij.dev/documentation/installation) — glibc ≥ 2.17, musl build without terminal
- [tmux wiki: Installing](https://github.com/tmux/tmux/wiki/Installing) — libevent, ncurses, `--enable-static`
- Debian trackers: [abduco](https://tracker.debian.org/pkg/abduco), [dtach](https://tracker.debian.org/pkg/dtach), [dvtm](https://tracker.debian.org/pkg/dvtm)
- [Session-management comparison (dev.to)](https://dev.to/tumf/session-management-in-parallel-in-search-of-a-tmux-alternative-only-to-find-tmux-is-the-best-2hfk) — memory benchmark, single post
