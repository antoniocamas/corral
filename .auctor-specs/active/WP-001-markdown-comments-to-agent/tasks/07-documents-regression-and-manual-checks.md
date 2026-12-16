# 07 — Documents, closing regression and manual checks

## Type
Feature (documents). Iteration 1. Absorbs: D2, D3 (Commentary), D4, D5, plus the migration of the author's personal config (below). Depends on: 01-06.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.8 and §4 (D1-D5); `design/interfaces/setup-corral.el.example`.
- `.agents/rules/live-session-safety.md`, `.agents/rules/testing.md`.
- Authoring: write for the reader who acts on it, one rule per sentence; state each fact once and point to its section; keep it as small as its job allows; match the neighbouring documents.
- The implementor must also discover, through the project'"'"'s documentation-routing rule, the guidelines covering the files touched.

## Description
Write the documents that need the finished feature: `AGENTS.md` Project Profile counts (D2); `corral.el` Commentary paragraph naming `corral-comments-map`, the ownership rules, never-submit, and replacing the dangling README reference with `examples/setup-corral.el.example` (D3); replace `examples/setup-corral.el.example` with the design'"'"'s short version (D4); confirm `examples/setup-corral-devel.el.example` carries the `package-desc-dir` fix (D5, already staged). Migrate the author's own config `~/.emacs.d/setup-files/setup-corral.el` (outside the repository) to the new shape, so the manual checks run against it: remove every stale line and every comment, keep the author's own variants and keys, and add the lines the WP proposes (`(corral-comments-mode 1)`, the `corral-configure` keys, the corrected `corral--sync-upgrade`), taking the new `examples/setup-corral.el.example` as the model. Then run the closing regression and the manual checks.

## Guidelines
1. D2 counts come from the real files after tasks 01-06.
2. D4: copy `design/interfaces/setup-corral.el.example`; the user copies and edits it, corral never reads it.
3. Migrate `~/.emacs.d/setup-files/setup-corral.el`: first copy it to `setup-corral.el.bak` beside it (so nothing is lost), read it whole, then rewrite it. Delete lines that are stale (superseded by the example, referring to removed or renamed functions, duplicating what `corral-configure` now does) and all comments. Keep the author's variants and bindings. Add the new lines from D4. Show the author the resulting diff before finishing; this file is theirs, not the repository's.
4. Run the manual plan only in throwaway sessions.

## Tests
Type: regression plus manual. No new ERT beyond a load check that `(require '"'"'corral)` loads all three new files.

## Manual Test Plan

0. Precondition: the migrated `~/.emacs.d/setup-files/setup-corral.el` is loaded in the Emacs used for the steps below (`load-file` it, or restart); `(featurep 'corral-comments)` is non-nil and `corral-comments-mode` is on.
1. In a real GUI window open a markdown file; add a comment on a region and one on a line. Result: bubble, note line and numbers read like `prototypes/PRT-02-overlay-look/shot-fringe-note-markdown.png`; `mouse-1`/`mouse-3` on a note, a region, and the edit and delete buttons work; the file text is unchanged.
2. Run `emacs -nw` on a file with a comment. Result: the note line alone shows the comment.
3. With a throwaway session in a symlinked directory, open the file through the other path. Result: it resolves to that session, both ways. With a TRAMP vterm session, a file on that host is owned; the same path locally is unowned.
4. `C-c C-SPC` from an owned file buffer. Result: its session is first in the real picker; assignment offer and assignments list read clearly and their buttons click.
5. In throwaway sessions for each of claude, kiro and antigravity: a draft in the prompt is refused and comments kept; an empty prompt is filled with a multi-line message, nothing submitted, comments cleared; sends of 3 and of 40 comments each land and clear. No keys into any live session.

## Definition of Done
- [x] Graduation: UC-001-14 (S4 onward): `document` — Commentary and example config written; all other graduations landed in tasks 01-06.
- [x] Documentation: `AGENTS.md` — counts match `ls *.el` and `wc -l`; `corral.el` Commentary; `examples/setup-corral.el.example` replaced; `examples/setup-corral-devel.el.example` has the fix; `docs/architecture.md` — the "Reload vs. persistence" section says comments and assignments are in memory and lost on `corral-reload-from-source`, and the setup-example bullet is replaced.
- [x] Tests: `skill: corral-test`; load check passes.
- [x] Regression: full ERT suite via `skill: corral-test` — the iteration closes only on a clean run.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Migration: `~/.emacs.d/setup-files/setup-corral.el` has no comments and no stale lines, keeps the author's variants and keys, contains the D4 lines, loads in a fresh `emacs -Q -l` without error, and the `.bak` copy exists; the author has seen the diff.
- [x] Manual Test Plan steps 1-5 done and observed.
