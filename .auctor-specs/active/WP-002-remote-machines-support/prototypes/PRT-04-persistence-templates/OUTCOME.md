# PRT-04 — persistence-templates

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-12-20 |
| Source | RESULTS.md, prototype.el, run.sh, t0-t5.el, log-t0.txt to log-t5.txt (hosts bash-host and tcsh-host; no git branch) |

## Question
Do the tmux and dtach launch, attach, exists and kill templates, typed from a local vterm over ssh, keep Claude and Kiro classifiable by corral's unchanged classifiers (title included), survive a dropped link and repaint on reattach, on a bash host (bash-host) and a tcsh host (tcsh-host)?

## Verdict
- tmux works on both hosts with this launch template: `tmux -L corral -f /dev/null new-session -A -s %n %c \; set-option prefix None \; set-option status off \; set-option mouse off \; set-option set-titles on \; set-option set-titles-string '#{pane_title}' \; set-option -s focus-events on`. Attach `tmux -L corral attach-session -t %n`, exists `tmux -L corral has-session -t %n` (0 live, 1 missing), kill `tmux -L corral kill-session -t %n`, all as designed.
- dtach is not shipped: after reattach Claude's state stays `working`, since dtach does not replay the terminal title (with `-r winch` the screen also stays blank).

## Learnings
- Without `set-titles`, tmux keeps the title from vterm; Claude then reads working only from screen text.
- Without `focus-events on`, Claude draws a tmux hint line on screen.
- While the link is down, the stale screen classifies as `working` (Claude) or `idle` (Kiro): skipping `disconnected` sessions in the tick is required.
- The typed ssh is a child of the vterm shell in `/proc/<pid>/task/<pid>/children`; `C-u` clears text at the bare shell; tcsh carries the nested quoting (`pane_start_command` = `kiro-cli chat`, path with a space).
- tmux 2.7 refuses `.` and `:` in session names; 3.6 turns `.` into `_` and refuses `:`.
- Kiro (current version on tcsh-host) now sets a terminal title (`◐ kiro: …`); the classifier needed no change.
- dtach needs `sh -c %c`: it execs its argument without a shell.

## Rejected
- dtach as a shipped tool: stale title, so a wrong state after every reattach. A later element could clear the recorded title on reattach (untested).
- The HLD's tmux template without `set-titles` and `focus-events`.

## Carry forward
- F4: settle with the verdict's templates; `corral-persist-tools` default entry.
- F5: retire; nothing replaces it.
- F3: tcsh quoting `verified — invocation`. F7: the child check and `C-u` `verified — invocation`; the tick skip confirmed necessary.
- `docs/architecture.md` (`corral-kiro.el` entry): Kiro now sets a title.
