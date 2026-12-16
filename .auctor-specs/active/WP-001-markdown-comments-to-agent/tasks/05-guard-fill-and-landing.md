# 05 — Guard, fill, draft detection and landing verification

## Type
Feature. Iteration 1. Absorbs: F7, F8, F9. Depends on: 01 (accessors, `prompt-state` and `paste-placeholder` slots).

## Mandatory Reading
- `DESIGN_PLAN.md` §2.5, §2.9 and §3 F7, F8, F9; `design/diagrams/send-sequence.puml`.
- `REQUIREMENTS.md` UC-001-12, UC-001-13.
- `prototypes/PRT-03-landing/OUTCOME.md` and its `captures/`.
- `.agents/rules/harness-design.md`, `.agents/rules/adding-a-harness.md`, `.agents/rules/live-session-safety.md`.
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md` (read before editing any `.el` file).
- The implementor must also discover, through the project's documentation-routing rule (CLAUDE.md "Context Discovery Guide"), the guidelines covering the specific files touched.

## Description
Create `corral-send.el` with `corral-send--deliver` (gone check, fresh state, prompt state, fill, landing wait; synchronous, never submits), `corral-send--tail-and-offset`, `corral-send--await-landing`, pure `corral-send--landed-p`. Add `corral--vterm-fill` and `corral--vterm-cursor-offset` (`corral-vterm.el`), public `corral-scrape-state-now` called by the tick (`corral-scrape.el`), and for each of claude, kiro, antigravity a pure `prompt-state` function and `paste-placeholder`, registered in the harness. Add the `require` to `corral.el`.

## Guidelines
1. Capture fixtures first, from throwaway sessions only (`live-session-safety.md`): never send keys into a live claude buffer, never invent screens. Kiro and antigravity captures are owed by F8.
2. Write the pure functions (prompt-state, landed-p) against the fixtures; then fill and scrape glue; then `deliver`.
3. The fill is one paste call: no return, no Escape, no newline.
4. The landing wait uses `accept-process-output` with a private 20 s timeout; on timeout or kill, `user-error` and comments untouched.

## Tests
Type: unit (ERT) with fake buffers and fixtures; no real vterm, no timer waits. Files: `test/corral-send-tests.el`, `test/corral-scrape-tests.el`, `test/corral-claude-tests.el`, `test/corral-kiro-tests.el`, `test/corral-antigravity-tests.el`.
- Deliver: closed buffer refused; stored `idle` with fresh `blocked` refused; `working` and unknown filled; `draft` refused with nothing typed; no prompt line refused; `empty` filled with exactly one paste call and no return/Escape/newline.
- Prompt-state fixtures per harness: placeholder, suggestion, typed draft (cursor at end, cursor moved left), multi-line draft, working screen, earlier prompt-looking line in scrollback, no prompt line.
- `landed-p` on PRT-03 captures at 5, 30, 120 lines per harness: landed; before-paste and lagging captures: not; wrong placeholder count: not.
- Wait loop with tail stubbed to change after polls, to time out, and with the buffer killed.

## Definition of Done
- [x] Graduation: UC-001-12-S1..S6 and UC-001-13: `test` — the tests above.
- [x] Documentation: `docs/architecture.md` (D1) — bullets for `corral-send.el`, `corral-vterm.el` (fill primitive), `corral-scrape.el` (`corral-scrape-state-now`), the three harness bullets (prompt-state); `corral.el` — `require` line.
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`; existing scrape/tick tests pass unchanged.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Live fill and landing per harness are in task 07'"'"'s Manual Test Plan.
