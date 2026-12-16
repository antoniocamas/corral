# 06 — Send command and message

## Type
Feature. Iteration 1. Absorbs: F6. Depends on: 02, 03, 04, 05.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.5 and §3 F6; `design/diagrams/send-sequence.puml`.
- `REQUIREMENTS.md` UC-001-11.
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md` (read before editing any `.el` file).
- The implementor must also discover, through the project's documentation-routing rule (CLAUDE.md "Context Discovery Guide"), the guidelines covering the specific files touched.

## Description
In `corral-send.el`: `corral-comment-send` (one session'"'"'s pending comments to that session only, exactly one `corral-send--deliver` call), `corral-send--target`, `corral-send--pending-for`, pure `corral-send--message` with `corral-send--clean` and `corral-send--relative-path`. Comments are cleared only when `deliver` returns `filled`; on a signal they stay.

## Guidelines
1. Message first (pure), then target selection (owner, ensure, picker), then the command.
2. Control characters in quotes are replaced before the text reaches the fill.

## Tests
Type: unit (ERT), `test/corral-send-tests.el`.
- Message: several files in one message in numbering order (S1); 20-character cut with its mark (S4); short passage whole (S11); range `20-23` (S5); `#include "a>b` intact and ESC replaced (S6); outside-directory full path; singular and plural preamble.
- Selection with fake registry and owner results: S2, S3, S7, S8, S9 (`completing-read` stubbed), S10 (`deliver` stubbed and counted: exactly one call).
- Clearing: `deliver` stubbed to return, and to signal.

## Definition of Done
- [x] Graduation: UC-001-11 (S1..S11): `test`.
- [x] Documentation: `docs/architecture.md` (D1) — `corral-send.el` bullet mentions the send command.
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Live send in a throwaway session is in task 07'"'"'s Manual Test Plan.
