# 03 — Ownership resolution and assignments

## Type
Feature. Iteration 1. Absorbs: F3, F4. Depends on: 01 (accessors), 02 (comments commands bound to the map).

## Mandatory Reading
- `DESIGN_PLAN.md` §3 F3, F4; HLD §2.5.
- `REQUIREMENTS.md` UC-001-06 to 10.
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md` (read before editing any `.el` file).
- The implementor must also discover, through the project's documentation-routing rule (CLAUDE.md "Context Discovery Guide"), the guidelines covering the specific files touched.

## Description
Create `corral-owner.el`: `corral-owner-default` (deepest live session whose real directory contains the file; ties own nothing; symlinks resolved), then assignments: whole folder or single file, `corral-owner-of-file`, `corral-owner-ensure` (offer at send time), `corral-comment-assign-owner`, `corral-comment-list-assignments` with its mode, change/remove, and pruning by `corral-session-change-hook` when a session closes. Add the `require` to `corral.el`.

## Guidelines
1. F3 first (pure resolution over a SESSIONS argument), then F4 on top.
2. Read sessions only through task 01'"'"'s accessors; never touch `corral--sessions` directly.
3. A new session reusing a closed one'"'"'s name inherits nothing.

## Tests
Type: unit (ERT), `test/corral-owner-tests.el`; fake sessions are plists on temp buffers whose `default-directory` is a temp tree; `completing-read` stubbed via `cl-letf`; no network host.
- UC-001-06-S1..S6 and UC-001-07-S1..S5 one test each, including a symlinked directory and a file under no session.
- UC-001-08-S1..S9, UC-001-09-S1..S5, UC-001-10-S1..S6 (prune by removing a session from the fake registry and calling the hook).

## Definition of Done
- [x] Graduation: UC-001-06..10: `test` — the tests above.
- [x] Documentation: `docs/architecture.md` (D1) — bullet for `corral-owner.el`; `corral.el` — `require` line. (`corral-owner.el` requires `corral-comments` directly and sets the keys and owner function at load: package-lint rejects `with-eval-after-load` in a package.)
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Symlink and TRAMP manual checks are in task 07'"'"'s Manual Test Plan.
