# 02 — Comments: store, overlays, commands, anchoring

## Type
Feature. Iteration 1. Absorbs: F1, F2. Depends on: none (task 01 not required).

## Mandatory Reading
- `DESIGN_PLAN.md` §2 (HLD, GUI section) and §3 F1, F2.
- `REQUIREMENTS.md` UC-001-01 to 05, UC-001-14 (S1-S3), UC-001-15; `requirements/examples/mockups.md`.
- `prototypes/PRT-01-overlay-comments/OUTCOME.md`, `prototypes/PRT-02-overlay-look/OUTCOME.md` (prototype code is throwaway, do not copy).
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md` (read before editing any `.el` file).
- The implementor must also discover, through the project's documentation-routing rule (CLAUDE.md "Context Discovery Guide"), the guidelines covering the specific files touched.

## Description
Create `corral-comments.el`: the `corral-comment` struct, overlay rendering (fringe bubble, note line, numbers), add/edit/delete/next/previous/list commands, `corral-comments-mode` with its prefix map, public `corral-comments-all` and `corral-comments-remove`; plus anchoring: stored quote and line hint, revalidation hook after revert, stale marking, `corral-comment-reanchor`, `corral-comment-next-stale`. Add the `require` to `corral.el`. Comments are in memory only; the file is never modified.

## Guidelines
1. Read F1 then F2 LLD; follow their Approach and Impacted Units exactly (names are the interface other tasks call).
2. Struct and store first; then render; then commands and mode; then the list mode.
3. Add anchoring on top: the hook installed and removed by the mode function.
4. Docstrings state what each command does, needs and never does (UC-001-14-S1 to S3).

## Tests
Type: unit (ERT), `test/corral-comments-tests.el`, temp files via `find-file-noselect`, `read-string` bypassed by the TEXT argument.
- Add, edit, delete, empty text, numbering across two buffers and gap closing, kill drops comments, file bytes identical after every action.
- Modes: markdown, text, python, elisp, c, json, plus a mode defined in the test (no per-mode list).
- Refusals in `*scratch*`, a `shell-mode` buffer, a dired buffer, a `vterm`-named non-file buffer.
- Next/previous including the end; help: docstrings present for every `corral-comment-*` command.
- F2: rewrite file on disk then `revert-buffer`: insert above, moved paragraph, two copies at known lines, rewritten away, unrelated edit; re-anchor on region and on line with `completing-read` stubbed; none case; next-stale; hook runs after revert in a mode-resetting buffer.

## Definition of Done
- [x] Graduation: UC-001-01..05, UC-001-15, UC-001-14-S1..S3: `test` — the tests above; UC-001-14 remaining scenarios: `document` — docstrings and the Commentary written in task 07.
- [x] Documentation: `docs/architecture.md` (D1) — new bullet for `corral-comments.el`; `corral.el` — `require` line (Commentary is task 07).
- [x] Tests: `skill: corral-test`; new tests pass.
- [x] Regression: full ERT suite via `skill: corral-test`.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Visual and mouse checks are in task 07'"'"'s Manual Test Plan.
