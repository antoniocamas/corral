# 01 — One place for real names and the session directory

## Type
Refactor. Iteration 1. Absorbs: R1. Depends on: none.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.2 (why remote names are compared lexically), §2.6 (R1 row), §3 "R1 — One place
  for real names and the session directory".
- `REQUIREMENTS.md` UC-002-10.
- `.agents/rules/emacs-lisp.md` (before editing any `.el` file), `.agents/rules/testing.md`.
- The implementor must also discover, through the project's documentation-routing rule (`AGENTS.md`
  "System Documents" and "Rules"), the guidelines covering the specific files touched.

## Description
Give the rule "the real name of a file" one home in `corral-core.el`, and make the session directory
one function that both core and ownership call. For every local name the result is exactly today's,
so the existing suite is the proof.

Files affected: `corral-core.el`, `corral-owner.el`, `corral-send.el`, `test/corral-core-tests.el`.

## Guidelines
1. Read R1's LLD and the six current `file-truename` sites it lists (grep `file-truename` in `*.el`).
2. In `corral-core.el`, add `corral--real-name` (local: `file-truename`; remote: unchanged when the
   local name starts with `~`, else `expand-file-name`; never a connection).
3. Add the public `corral-session-directory-of SESSION`, as R1's LLD defines it, including the
   `:directory` branch. No session carries `:directory` until task 02, so the branch is inert here.
   Rewrite `corral-session-directory PANE-ID` as a call to it.
4. Replace the `file-truename` calls in `corral-owner-default`, `corral-owner-of-file`,
   `corral-owner--levels` and `corral-send--relative-path` with `corral--real-name`. Delete
   `corral-owner--session-directory` and make `corral-owner-default` call
   `corral-session-directory-of`.
5. Run the full suite before adding the new test: it must pass unchanged.

## Tests
- Unit (ERT), `test/corral-core-tests.el`: `corral--real-name` of `/ssh:h:/a/../b` is `/ssh:h:/b`;
  of `/ssh:h:~/b` is `/ssh:h:~/b`; neither starts a process (`(process-list)` unchanged).
- Unit (ERT): `corral-session-directory-of` with a plist carrying `:directory` returns it; with none,
  returns the truename of the buffer directory; with a dead buffer, nil.
- Regression: the existing suite, unchanged, covers every local path (including the symlink test in
  `test/corral-core-tests.el`).

## Definition of Done
- [x] Graduation: UC-002-10 (S2 enabled): `test` — the tests above and the unchanged suite.
- [x] Documentation: `docs/architecture.md` — the `corral-core.el` entry names `corral--real-name` and
      `corral-session-directory-of`; the `corral-owner.el` entry no longer implies its own directory
      computation.
- [x] Tests: `skill: corral-test` — the new tests pass.
- [x] Regression: full ERT suite via `skill: corral-test`; no existing test edited.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] `grep -n 'file-truename' *.el` shows it only inside `corral--real-name`.
