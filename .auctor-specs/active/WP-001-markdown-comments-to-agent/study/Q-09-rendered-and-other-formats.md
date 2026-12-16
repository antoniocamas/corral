# Q-09 — Rendered markdown and other formats

Searched: batch experiments (second run 2026-11-15, Emacs 31.1, `emacs -Q --batch`: python, elisp, c, json, text, org and a user-defined derived mode, each visited from a real file, fontified), batch experiment, `emacs -Q --batch` with the installed `markdown-mode` 20260301.139 on a small `.md` file (overlay on the word `emphasis`, between `*` markers); shr rendering of equivalent HTML. Nothing touched a live Emacs.

## Observed

| Setup | Result |
|---|---|
| `markdown-mode`, overlay on `emphasis` (offsets 16–24) | Overlay text is exactly `emphasis`. |
| `markdown-hide-markup` on (`markdown-toggle-markup-hiding`), fontified | Overlay alive at 16–24, unchanged. The `*` characters get an `invisible` property (`markdown-markup`); buffer text is unchanged. |
| `markdown-view-mode` | Overlay alive at 16–24, same text; buffer read-only. |
| shr render of the HTML into another buffer | Buffer text is `Some\nemphasis\nhere`; no source offsets are kept. |

All *grounded* (observed).

Source code and other modes (2026-11-15, `emacs -Q --batch`, file visited, mode set, fontified, overlay on the first 6 characters, plus an `after-string`):

| Mode (file) | Visits file | Overlay text intact | Buffer modified | `C-c M-c` bound |
|---|---|---|---|---|
| python-mode (`scheduler.py`) | yes | yes | no | no |
| emacs-lisp-mode (`corral.el`) | yes | yes | no | no |
| c-mode (`main.c`) | yes | yes | no | no |
| js-json-mode (`config.json`) | yes | yes | no | no |
| text-mode (`notes.txt`) | yes | yes | no | no |
| org-mode (`a.org`) | yes | yes | no | no |
| user-defined `xyz-mode` (`rules.xyz`) | yes | yes | no | no |
| shell-mode / dired-mode / special-mode (non-file) | `buffer-file-name` is nil | n/a | n/a | no |

All *grounded* (observed). Not tested: markdown-mode's behaviour inside other modes' embedded code blocks; real shell/magit/vterm buffers (only the mode functions in a temp buffer).

## Consequences

- Any rendering that keeps the markdown source in the same buffer (markup hiding, `markdown-view-mode`) keeps overlays and source offsets intact. The feature works there unchanged.
- A render into a separate buffer (shr/eww-style) loses the source offsets. Comments there would need a quote-based mapping back to the source file. Not tested beyond that the offsets are not preserved.
- Overlays work the same in every mode tried, including source code and a mode corral has never heard of; `buffer-file-name` is the only test needed to separate file buffers from shells, dired and special buffers. *grounded*, for the modes in the table. A mode that lies about `buffer-file-name` is not tested.
- Design guidance: store file, quote and line with each comment, independent of the displaying mode.
