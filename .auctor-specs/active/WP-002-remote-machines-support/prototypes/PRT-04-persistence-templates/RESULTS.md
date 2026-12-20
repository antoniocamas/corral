# PRT-04 results

Run 2026-12-20 in throwaway daemons (`run.sh tN.el`), local bash `--norc` in vterm, unchanged corral classifiers. Logs: `log-t0.txt` to `log-t5.txt`.

## tmux (F4)

| Check | bash-host (bash, tmux 3.6, Claude 2.1.353) | tcsh-host (tcsh, tmux 2.7, Kiro) | Run |
|---|---|---|---|
| `-L corral -f /dev/null`, `prefix None`, `status off`, `mouse off`, `set-titles`, `focus-events` accepted | yes | yes | t0 |
| `has-session`: live 0, missing 1, after `kill-session` 1 | yes | yes | t0, t2, t3 |
| Name with `.` or `:` | `.` turned into `_`, `:` refused | both refused | t0 |
| Title reaches vterm with the HLD template | **no** (title nil) | — | t1 A |
| Title reaches vterm with `set-titles on`, `set-titles-string '#{pane_title}'` | yes (`✳`/`◐` as without tmux) | yes (Kiro now sets one: `◐ kiro: …`) | t1 B, t2, t3 |
| States working, blocked, idle; Esc back to idle | yes | yes | t2, t3 |
| No status line or tmux hint on screen | yes, once `focus-events on` is set (else a "tmux focus-events off" hint line) | yes | t1, t2 |
| Nested-quoted command arrives as one word; directory with a space | yes | yes: `pane_start_command` = `kiro-cli chat`, path `/tmp/corral prt04` | t2, t3 |
| `/proc/<shell>/task/<shell>/children` holds the typed ssh; empty after the drop | yes | yes | t2, t3 |
| While dropped, the stale screen classifies as | `working` | `idle` | t2, t3 |
| `has-session` while dropped | 0 | 0 | t2, t3 |
| `C-u` clears text typed at the bare shell | — | yes (`bash-5.3$ garbage…` then `bash-5.3$`) | t3 |
| Reattach repaints at once, turn finished meanwhile, real state | yes, `idle` | yes, `idle` | t2, t3 |
| `kill-session` ends the harness and the local ssh | yes | yes | t2, t3 |

## dtach (F5), bash-host, Claude

| Check | `-r winch` (t4) | `-r ctrl_l` (t5) |
|---|---|---|
| Launch, title, working/idle | yes | yes |
| `%c` needs `sh -c` (dtach execs its argument without a shell) | yes | yes |
| `test -S` socket: 0 alive, 1 after kill | yes | yes |
| Kill with `pkill -f -- '-A [^ ]*<name>.sock'` | yes | yes |
| Screen after reattach | **blank**, never repainted | repainted |
| State after reattach (turn finished meanwhile) | `working` forever | `working` forever: the title stays at the last busy glyph, since dtach does not replay it |
