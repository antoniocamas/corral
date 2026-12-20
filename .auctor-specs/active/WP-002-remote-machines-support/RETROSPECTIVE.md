# Retrospective — WP-002-remote-machines-support

## What Worked
- 2026-12-20: [testing] Task 03: running the full ERT suite with an advice recording every `ssh` process start found the leak in R-001. The per-file runs of the new tests all passed with no process started, so only the whole batch showed the leak.
- 2026-12-20: [testing] Task 03: a mutation run (watch and write replaced by no-ops) failed 17 of the 34 new persist tests. That confirmed the tests could fail when all 34 passed on the first run.

## What Didn't Work
- R-001: 2026-12-20: [testing] Task 03: once `corral-persist` was loaded in the same batch, a test from an earlier task that registers a session with a `:persist-name` started a real background `ssh` to `me@remote-host` when its buffer was killed. It also wrote the real `~/.emacs.d/corral-remote-sessions.eld`. A global observer added by one test file reached every other test file in the batch. The fix rebinds the sessions file, the runner and the child check at load time of `test/corral-persist-tests.el`. Cost: a real ssh call and a write to the author's own Emacs directory (the file had not existed before; it was deleted), outside the sandbox that `.agents/rules/live-session-safety.md` requires.

## Action Items Summary
| Id | Action | Type | Status | Where it landed |
|----|--------|------|--------|-----------------|
