# 02 — Host in session identity

## Type
Feature. Iteration 1. Absorbs: F2. Depends on: 01 (`corral-session-directory-of` reads `:directory`).

## Mandatory Reading
- `DESIGN_PLAN.md` §2.4 (session keys), §2.7 (F2 row), §3 "F2 — Host in session identity", §4
  "F2 — `docs/architecture.md`".
- `REQUIREMENTS.md` UC-002-03, UC-002-04, UC-002-05 (S1).
- `docs/architecture.md` "Reload vs. persistence" (identity lives on the process property list).
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md`.
- Documents (`docs/architecture.md`): write for the reader who acts on it, stating each rule
  prescriptively, one rule to a sentence, with its consequence where that is not obvious. State each
  fact once and point to the section that holds it by name rather than copying it. Keep it as small
  as its job allows: no filler, and nothing another document already holds. Match the structure and
  conventions of the neighbouring documents of the same kind.
- The implementor must also discover, through the project's documentation-routing rule (`AGENTS.md`
  "System Documents" and "Rules"), the guidelines covering the specific files touched.

## Description
A session can carry a host. `corral--register` takes an optional REMOTE plist and stashes it on the
process. Reload recovery restores it. The buffer name and the panel label show `@host`, and the name
parses back. Rename keeps the host. Nothing launches remotely yet: every test registers sessions with
a REMOTE plist directly.

Files affected: `corral-core.el`, `corral-harness.el`, `corral-panel.el`, their test files,
`docs/architecture.md`.

## Guidelines
1. Read F2's LLD and its worked table.
2. `corral-core.el`: the sixth optional argument of `corral--register`; the five process properties;
   `corral--process-remote`; both register calls in `corral-recover-sessions`' reload half pass it;
   `corral-session-get`'s docstring lists the new keys. `corral-session-directory` already returns
   `:directory` through task 01: do not edit it again. Update its docstring ("never stored" becomes
   true of local sessions only).
3. `corral-harness.el`: the optional HOST of `corral--session-buffer-name`; the new `corral--split-host`;
   `corral--rename-session` passes the session's `:host`; `corral-adopt-buffer` splits the host off
   and infers from the base name. What adopt does with a host is task 03's; here a host is only
   split off.
4. `corral-panel.el`: `corral--panel-label` appends `@<host>`; update the `corral-rename-session`
   docstring.
5. Keep all 34 existing `corral--register` call sites unchanged.

## Tests
- Unit (ERT), `test/corral-harness-tests.el`: every row of F2's worked table (buffer names, rename);
  `corral--split-host` on names with hyphens, with no `@`, and with a trailing `@` (host nil); rename
  keeps `@host`, and the `corral-suffix` process property follows.
- Unit (ERT), `test/corral-panel-tests.el`: labels `kr-proj@remote-host`, `kr-hostb-my-proj@hostb`,
  `cl-web`; three same-suffix sessions on different hosts give three distinct labels; attention order
  across hosts is unchanged (state and time only).
- Unit (ERT), `test/corral-core-tests.el`: register with REMOTE stores the five keys and process
  properties, and a register with no REMOTE stores none; reload recovery from fake processes carrying
  the properties restores `:host :user :directory :persist :persist-name` at `unknown`;
  `corral-session-directory` returns the stored TRAMP directory for a remote session and the truename
  for a local one.

## Definition of Done
- [x] Graduation: UC-002-03, UC-002-04, UC-002-05-S1: `test` — the tests above.
- [x] Documentation: `docs/architecture.md` — the new session keys; the remote session directory is
      stored and local ones are computed; `@host` in buffer names; "Reload vs. persistence": the
      stashed identity includes host, user, directory, persistence tool and its session name.
- [x] Documentation: docstrings of `corral-session-get`, `corral-session-directory`,
      `corral-rename-session` (the host is kept).
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`; no existing test edited.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
