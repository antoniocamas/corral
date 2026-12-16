# 04 — Owner-first order of the session picker

## Type
Feature. Iteration 1. Absorbs: F5. Depends on: 03.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.4 (interface), §3 F5.
- `REQUIREMENTS.md` UC-001-16, UC-001-14.
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md` (read before editing any `.el` file).
- The implementor must also discover, through the project's documentation-routing rule (CLAUDE.md "Context Discovery Guide"), the guidelines covering the specific files touched.

## Description
`C-c C-SPC` offers the current file'"'"'s owning session first. In `corral-core.el`: new `corral-attention-preferred-function`, reorder step and docstring of `corral-switch-to-attention`, rename `corral--attention-candidates` to `corral-attention-candidates`, one docstring line in `corral-session-mode` pointing to `corral-comments-mode`. In `corral-owner.el`: `corral-owner--preferred` and the `setq` at load. Update the two renamed call sites in `test/corral-core-tests.el`.

## Guidelines
1. `corral-owner--read-session` in `corral-owner.el` already calls `corral--attention-candidates`: update that call to the renamed `corral-attention-candidates`.
2. Core observes the variable; it never calls the new files (hook-style, as `corral-session-change-hook`).
3. A nil or non-candidate result leaves the order unchanged.

## Tests
Type: unit (ERT).
- `test/corral-core-tests.el`: blocked/working/idle sessions with a preferred function returning the idle one: first candidate and default are it, rest in attention order; nil or non-candidate: unchanged; all existing attention tests pass.
- `test/corral-owner-tests.el`: `corral-owner--preferred` for owned file, assigned file, tied folder, unowned file, non-file buffer.

## Definition of Done
- [x] Graduation: UC-001-16: `test`.
- [x] Documentation: `docs/architecture.md` (D1) — `corral-core.el` bullet names `corral-attention-candidates`, `corral-attention-preferred-function`.
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Real-picker check is in task 07'"'"'s Manual Test Plan.
