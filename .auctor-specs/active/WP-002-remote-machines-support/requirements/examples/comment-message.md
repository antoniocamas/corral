# Comment message entries by file and session location

Source form: `corral-send--entry` (`corral-send.el`), `[N] PATH:LINE — TEXT` then `    > QUOTE`. Rule for the instruction: author decision, 2026-12-20 (UC-002-07).

Worked by hand, `not yet run`; implementation verifies.

| File | Session | Entry's first line |
|---|---|---|
| `/home/me/web/a.md` | local, in `/home/me/web` | `[1] a.md:4 — Fix the title` (today, unchanged) |
| `/ssh:remote-host:/home/me/proj/docs/a.md` | `remote-host`, in `/home/me/proj` | `[1] docs/a.md:12 — Clarify` (UC-002-06-S1) |
| `/ssh:remote-host:/home/me/other/b.md` | `remote-host`, in `/home/me/proj` | `[1] /home/me/other/b.md:3 — Typo` (UC-002-06-S2) |
| `/ssh:tcsh-host:/workspace/proj/NOTES.md` | local | `[1] use ssh -o BatchMode=yes tcsh-host 'cat /workspace/proj/NOTES.md' to read the file /ssh:tcsh-host:/workspace/proj/NOTES.md:1 — Comment 1` (UC-002-07-S1) |
| `/ssh:tcsh-host:/workspace/my dir/x.md` | local | `[1] use ssh -o BatchMode=yes tcsh-host 'cat '\''/workspace/my dir/x.md'\''' to read the file /ssh:tcsh-host:/workspace/my dir/x.md:1 — …` — the path quoted for the remote shell (`not yet run`, quoting rule open for design, as in launch-command.md) |
