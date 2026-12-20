# PRT-03 — persistence-tool-alternatives

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | abstract |
| Closed | 2026-12-20 |
| Source | ALTERNATIVES.md (web research, README-level; nothing run against corral; telperion probe failed, remote state unknown) |

## Question
Is there a better remote persistence tool than tmux (learning cost, weight, old and modern hosts), and how are keybindings and per-host choice handled?

## Verdict
Shape D accepted: the persistence command is a per-host choice, default **tmux** launched isolated (no config file edited), fallback values `dtach` and `none` (plain ssh).

- Default launch (untested): `tmux -f /dev/null new-session -A -s %n %c \; set prefix None \; set status off \; set mouse off`.
- Registry `corral-persist-tools`: named templates, `%n` session name, `%c` harness command. Shipped: `tmux`, `dtach`, `none`; README documents each and its options.
- `corral-default-persist` = `tmux`.
- `corral-remote-hosts`: alist `(HOST . PLIST)`, HOST as typed in the TRAMP path, exact or regexp; PLIST keys `:persist` (registry name or inline template), `:command-prefix`, `:variant` (binary path, Q-08).
- User, port, keys, jump hosts stay in `~/.ssh/config`; corral stores no connection data.
- No probing of hosts (each ssh call costs about 1 s); the author states what each host has.

## Learnings
- Learning cost is near zero for every tool when corral launches and reattaches by name; it matters only when debugging by hand on the remote.
- Multiplexer prefix keys (tmux `C-b`, screen `C-a`) reach the tool because vterm forwards them; they would hide the harness's own `C-b`/`C-a`. Corral needs no multiplexer key, so prefix and detach keys are disabled in the launch command. Corral's own keys are `C-c`-prefixed Emacs keys and do not reach the remote.
- tmux and screen own scrollback and mouse; dtach, abduco, shpool and zmx leave them to vterm.
- Old hosts: dtach and abduco need only libc; tmux needs libevent and ncurses; Zellij gnu build needs glibc 2.17 or newer; Rust and Zig tools are risky on old systems.

## Rejected
- Zellij, dvtm: heavier UI, interference with scraping; dvtm orphaned in Debian.
- shpool, zmx as default: young, install risk on old hosts. Possible later registry entries.
- screen: kept as a possible registry entry only; not shipped.
- mosh (PRT-01), tmate, Eternal Terminal (relay or daemon on both ends), herdr (Q-10).
- Host probing at launch: costs a round trip per launch.

## Carry forward
- Design: the two options above and the `%n`/`%c` template; quoting for a tcsh remote login shell.
- Design or a small code prototype, unverified: tmux `prefix None`/`status off`/`mouse off` and `-f /dev/null` in vterm with Claude and Kiro; dtach flags (`-e`, `-r`), reattach repaint, whether vterm forwards `C-\`.
- Design: a missing tool on a host reads `idle` with ssh's error (PRT-02); decide whether to surface a clearer error.
- REQUIREMENTS §Non-behavioural ("tmux or similar"): settled by this verdict; Design cites PRT-03.
- UC-002 reconnect scenarios: tmux survival stays `verified — document` for Kiro only.
