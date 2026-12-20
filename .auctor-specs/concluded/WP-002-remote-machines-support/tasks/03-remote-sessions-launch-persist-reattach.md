# 03 — Remote sessions: launch, remembered sessions, link watch and reattach

## Type
Feature. Iteration 1. Absorbs: F3, F4, F1, F6, F7. Depends on: 02 (the REMOTE argument, `@host` names,
`corral--split-host`).

Why one task: F4 is the default value of F3's `corral-persist-tools` (the same definition). F3
realises no scenario until F1 launches through it. F6 extracts `corral--spawn-session` from the
`corral--do-launch` that F1 rewrites. F6's `corral-persist--on-kill` cancels F7's timers. F4's
scenarios UC-002-05-S2 and UC-002-09-S1/S2 are verified through F6 and F7. The guidelines below stage
the work so that each stage ends with its tests passing.

## Mandatory Reading
- `DESIGN_PLAN.md` §1, §2.2 (approach and hard-to-undo decisions), §2.4, §2.5, §2.9, §3 "F3", "F4",
  "F1", "F6", "F7"; §4 "F3 — `README.md` §Remote sessions", "F7 — `README.md` §Remote sessions",
  "F1 — `README.md` §Requirements, §Quickstart, §Troubleshooting".
- `design/interfaces/remote-config.el.example`; `design/diagrams/remote-lifecycle.puml`.
- `REQUIREMENTS.md` UC-002-01, UC-002-02, UC-002-05 (S2-S7), UC-002-09, UC-002-10 (S1, S3);
  `requirements/examples/launch-command.md`.
- `prototypes/PRT-04-persistence-templates/RESULTS.md` (the templates, title passthrough, `/proc`
  children, `C-u`).
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md`, `.agents/rules/live-session-safety.md`
  (no ssh from the test suite or against the live Emacs).
- Framework: `format-spec`, `make-process` (`:sentinel`, `:noquery`), `with-file-modes`,
  `unload-feature` and `FEATURE-unload-function` (Emacs 31.1 docstrings).
- Documents (`README.md`, `docs/architecture.md`, `AGENTS.md`): write for the reader who acts on it,
  stating each rule prescriptively, one rule to a sentence, with its consequence where that is not
  obvious. State each fact once and point to the section that holds it by name rather than copying
  it. Keep it as small as its job allows: no filler, and nothing another document already holds.
  Match the structure and conventions of the neighbouring documents of the same kind.
- The implementor must also discover, through the project's documentation-routing rule (`AGENTS.md`
  "System Documents" and "Rules"), the guidelines covering the specific files touched.

## Description
A directory prompt answered with a TRAMP name launches the harness on that host: a local vterm types
`ssh -t host 'cd … && <tool-wrapped command>'`. Sessions on a persisting host are remembered in
`corral-remote-sessions-file`. They are offered by an interactive `corral-recover-sessions` after a
restart and ended on the host by `C-x k`. A dropped link shows `disconnected` and is reattached in
the background with backoff. Nothing blocks Emacs, and the scrape tick makes no ssh call.

Files affected: new `corral-remote.el`, new `corral-persist.el`, `corral-harness.el`,
`corral-core.el`, `corral-scrape.el`, `corral-panel.el`, `corral-send.el`, `corral.el`; new
`test/corral-remote-tests.el`, new `test/corral-persist-tests.el`, `test/corral-harness-tests.el`,
`test/corral-core-tests.el`, `test/corral-scrape-tests.el`, `test/corral-send-tests.el`,
`test/corral-panel-tests.el`; `README.md`, `docs/architecture.md`, `AGENTS.md`.

## Guidelines
Work in this order. Each stage's tests pass before the next stage starts.

1. [x] **F3 and F4: the registry** (`corral-remote.el`). Create the file with the three defcustoms, the
   shipped `tmux` and `none` entries, `corral-remote-persist-for`, `corral-remote-persist-resolve`,
   `corral-remote-quote`, `corral-remote-expand` and `corral-remote-new-name`. A half entry (a
   `:launch` without `:attach`, `:exists` or `:kill`) signals the `user-error` naming the missing
   key. Require it from `corral.el`.
2. [x] **F1: launch** (`corral-remote.el`, `corral-harness.el`). Add `corral-remote-target`,
   `corral-remote-ssh-target` and `corral-remote-command`. Branch `corral--do-launch` on the target,
   as F1's LLD says: the suffix default comes without `corral--project-root-name`, the spawn is in a
   local `~/`, the buffer name carries `@host`, and REMOTE goes to `corral--register`. The local
   branch stays exactly today's. Update the `corral-launch` and generated-launcher docstrings.
3. [x] **F6: remembered sessions** (`corral-persist.el`, `corral-harness.el`, `corral-core.el`,
   `corral-remote.el`).
   - Extract `corral--spawn-session` from the tail of `corral--do-launch`; launching must not change
     (rerun stage 2's tests).
   - Add `corral-remote-attach-command`.
   - Create `corral-persist.el`: the file, its loader and parser, sync on
     `corral-session-change-hook` (written only when the text differs, atomic, mode 600), forget,
     `on-kill`, the background runner behind `corral-persist-run-function`, `corral-persist-offer`
     on the new `corral-recover-interactive-hook`, and `corral-persist--adopt-entry` behind
     `corral-adopt-remote-function`.
   - `corral-recover-sessions` runs the hook only when called interactively and never prompts from
     Lisp.
   - Require it from `corral.el`. Core and harness never require it.
4. [x] **F7: link watch** (`corral-persist.el`, `corral-scrape.el`, `corral-core.el`, `corral-panel.el`,
   `corral-send.el`).
   - Add `corral-scrape-before-tick-hook`, run first in `corral-scrape--tick`; the tick skips
     `disconnected`.
   - Add the `corral-state-disconnected` face in core, mapped in `corral--state-face`.
   - Make `corral-send--deliver` refuse a `disconnected` session first.
   - In `corral-persist.el`, add the watch as one table-driven `pcase` (both tables of F7's LLD),
     the checks, the reattach (`C-u`, then the attach line), the timers in `corral-persist--timers`
     with `corral-reattach-intervals` and its fallback, timer cancellation in `on-kill`, and
     `corral-persist-unload-function`.
   - Update the `corral-switch-to-attention`, `corral-session-mode` and `corral-panel-mode`
     docstrings.
5. [x] **Documents**, last, against the finished behaviour.
6. [x] Never run a real ssh, timer or TRAMP connection from ERT. Replace `corral-persist-run-function`,
   `corral-persist-child-function`, `corral--vterm-spawn`, `corral--vterm-send-command` and
   `run-at-time` in tests, and drive the watch by hand. Real hosts are task 05's.

## Tests
All unit (ERT). Exact strings come from the design's worked tables and `launch-command.md`.

- `test/corral-remote-tests.el`:
  - Resolution: an exact key beats an earlier regexp key; a regexp key matches the whole host only
    (`remote` does not match `remote-host`); no entry gives `corral-default-persist`; `none` gives
    nil; an inline plist is returned as SPEC; an unknown name signals `user-error`; a half entry
    signals `user-error` naming the missing key.
  - Quoting: safe words are unchanged; space, `'`, `$`, `;` and `*` are quoted; a newline signals.
  - Expansion: `%n`, `%c` and `%%`; a command with a quote stays one word.
  - Names: the prefix; sanitising (`.` and `:` never appear); the 24-character cut; 6 hex digits;
    two calls differ.
  - Target: every row of F1's table as an exact typed line; the shipped `tmux` entry gives PRT-04
    t3's line for `/tmp/corral prt04` and `kiro-cli chat`; a multi-hop name, `/ssh:hostb#2222:/x`
    and `/sudo::/x` are refused; a `~` answer opens no connection (`(process-list)` unchanged, with
    `expand-file-name` advised to fail on TRAMP names).
  - The attach line.
- `test/corral-harness-tests.el`:
  - A remote answer spawns in a local directory, types the table's line, registers host and
    directory, names the buffer `@host`, and never calls `corral--project-root-name`.
  - A local answer makes exactly today's calls (UC-002-10-S1).
  - After the extraction, launching still types through `corral--spawn-session`.
- `test/corral-persist-tests.el`, with `corral-remote-sessions-file` bound to a temp file:
  - F6 write: a persisting remote session is written; a `none` session and a local one are not
    (UC-002-10-S3); a state change leaves the mtime unchanged; a rename rewrites the suffix; the file
    has mode 600.
  - F6 load-before-write: an entry for a session not open survives the first sync.
  - F6 forget: `C-x k` removes the entry and records the `:kill` command; a non-zero kill exit
    messages; leaving buffers unkilled (Emacs exit) keeps every entry.
  - F6 offer: from Lisp, no `completing-read` call; interactively, only entries with no live session
    are listed; exit 0 spawns with the attach line and the remembered identity at `unknown`; 255
    keeps the entry; 1 drops it with the message; an unresolvable `:persist` is reported and kept.
  - F6 read: a corrupt file is renamed `.bad` and messaged; an entry with a wrongly typed key is
    dropped and messaged.
  - F6 adopt: with a matching entry, registered with its REMOTE; without one, `user-error` and
    nothing registered.
  - F7: every row of both watch tables; the worked timeline with the retry delays recorded
    (`2 5 10 30`, then 60 repeating); the retry index restarts only after 60 s `up`; a failed launch
    never shows `disconnected`; an `unconfirmed` session is never watched; at most one check at a
    time; `attaching` with no child after 15 s goes back to `down`; `C-x k` cancels the timer; the
    unload function cancels timers and removes hooks; an empty or non-numeric
    `corral-reattach-intervals` falls back with a message.
- `test/corral-scrape-tests.el`: the hook runs before classifying; a `disconnected` session is not
  classified.
- `test/corral-send-tests.el`: delivery to a `disconnected` session refuses and types nothing.
- `test/corral-panel-tests.el`: `disconnected` maps to `corral-state-disconnected` and sorts last.

The manual checks for this task (real hosts, a daemon restart, a dropped link) are in task 05's
Manual Test Plan, because manual steps go last in the iteration.

## Definition of Done
- [x] Graduation: UC-002-01, UC-002-02, UC-002-05 (S2-S7), UC-002-09, UC-002-10 (S1, S3): `test` —
      the tests above. UC-002-09 and the real-host halves of UC-002-01 and UC-002-05 are completed by
      task 05's Manual Test Plan.
- [x] Documentation: `README.md` §Remote sessions (new, after §Launch variants), covering every point
      of design §4 "F3" and "F7".
- [x] Documentation: `README.md` §Requirements (the agent CLI on the remote PATH, tmux on the host);
      §Quickstart step 2 (a TRAMP directory) and last paragraph (restart recovery for remote sessions
      only); §Customization (the new options and the `corral-state-disconnected` face);
      §Troubleshooting (tcsh `tramp-shell-prompt-pattern`; a remote session stuck `idle` shows ssh's
      error in its buffer).
- [x] Documentation: `docs/architecture.md` — entries for `corral-remote.el` and `corral-persist.el`;
      `corral-core.el` (the `disconnected` state, `corral-recover-interactive-hook`);
      `corral-harness.el` (`corral--spawn-session`, `corral-adopt-remote-function`);
      `corral-scrape.el` (the before-tick hook and the skip); "Reload vs. persistence" (remote
      sessions on a persisting host outlive Emacs in a file, and local ones do not); the
      `corral-kiro.el` entry (Kiro sets a title).
- [x] Documentation: `AGENTS.md` Project Profile — the file count (14 at the root) and the line count
      from `wc -l *.el`.
- [x] Documentation: docstrings and Commentary named in `REQUIREMENTS.md` §6 for `corral-launch`, the
      generated launchers, `corral-recover-sessions`, `corral-adopt-buffer`,
      `corral-switch-to-attention`, `corral-panel-mode`, the `corral-session-mode` QUICK START and
      CONCEPTS, and the `corral.el` Commentary.
- [x] Tests: `skill: corral-test` — all new tests pass, with no ssh process started by the suite.
- [x] Regression: full ERT suite via `skill: corral-test`; no existing test edited.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean, for both new files
      included.
- [x] `grep -n "require 'corral-persist" corral-core.el corral-harness.el` finds nothing.
