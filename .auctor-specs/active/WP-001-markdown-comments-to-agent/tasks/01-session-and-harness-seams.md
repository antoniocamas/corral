# 01 — Session accessors and harness prompt-state slot

## Type
Refactor. Iteration 1. Absorbs: R1, R2. Depends on: none.

## Mandatory Reading
- `DESIGN_PLAN.md` §2 (HLD) and §3 R1, R2.
- `.agents/rules/harness-design.md` (detection only), `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md`.
- The implementor must also discover, through the project's documentation-routing rule, the guidelines covering the specific files touched.

## Description
Open two seams the new files read, changing no behaviour. R1: rename `corral--attention-live-sessions` to `corral-live-sessions` (update its one caller), add `corral-session-get` and `corral-session-directory` in `corral-core.el`. R2: add optional slots `prompt-state` and `paste-placeholder` (default nil) to `corral-harness`.

## Guidelines
1. Read R1 and R2 LLD (Approach, Impacted Units).
2. R1: rename, then add the two accessors; directory is `file-truename` of the live buffer'"'"'s `default-directory`, trailing slash, nil when gone; never stored.
3. R2: add the two slots to the struct with accessors; a comment says detection only; no existing constructor call changes.
4. Add the tests below; run the existing tests unchanged first to prove nothing moved.

## Tests
Type: unit (ERT), `test/corral-core-tests.el`, `test/corral-harness-tests.el`.
- Session reached through a symlinked directory returns the real path with trailing slash.
- Killed buffer: `corral-session-directory` and `corral-session-get` return nil; `corral-live-sessions` omits it.
- Harness built without the new slots reads nil for both; built with a function returns it.
- All existing core, harness, scrape and panel tests pass unchanged.

## Definition of Done
- [x] Graduation: UC-001-06-S1 and UC-001-13-S1 (enabled by this task): `test` — the tests above.
- [x] Documentation: `docs/architecture.md` (D1) — `corral-core.el` bullet names `corral-live-sessions`, `corral-session-get`, `corral-session-directory`; `corral-harness.el` bullet names the `prompt-state` slot.
- [x] Tests: `skill: corral-test`; new tests pass.
- [x] Regression: full ERT suite via `skill: corral-test`, existing tests unchanged.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
