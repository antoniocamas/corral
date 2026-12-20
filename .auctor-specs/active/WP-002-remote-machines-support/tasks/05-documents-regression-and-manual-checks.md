# 05 — Example config, governing rules, closing regression and manual checks

## Type
Feature (documents). Iteration 1. Absorbs: F10, F11, plus the iteration's closing regression and
every manual step. Depends on: 01-04.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.8, §2.10 (test methodology and testability assessment), §4 "F10 —
  `examples/setup-corral.el.example`", "F11 — the governing rules"; the Manual Test Plan guidelines
  under F1, F6 and F7 in §3.
- `REQUIREMENTS.md` UC-002-08, §4 Success Criteria (the throwaway-daemon runs).
- `prototypes/PRT-01-ssh-mechanism-latency/RESULTS.md` "TRAMP ablation" and "TRAMP / directory".
- The five documents F11 changes, as they stand: `.agents/rules/harness-design.md`,
  `.agents/rules/live-session-safety.md`, `.agents/rules/adding-a-harness.md`,
  `.agents/rules/testing.md`, `ai-kit/skills/corral-test/references/daemon-validation.md`.
- Documents: write for the reader who acts on it, stating each rule prescriptively, one rule to a
  sentence, with its consequence where that is not obvious. State each fact once and point to the
  section that holds it by name rather than copying it. Keep it as small as its job allows: no
  filler, and nothing another document already holds. Match the structure and conventions of the
  neighbouring documents of the same kind.
- The implementor must also discover, through the project's documentation-routing rule (`AGENTS.md`
  "System Documents" and "Rules"), the guidelines covering the specific files touched.

## Description
Write the two document elements: the commented blocks of the example config (F10) and the updates to
the governing rules (F11). Then close the iteration: run the full regression, and run every manual
check of the iteration in a throwaway daemon against the real hosts, using F11's updated
daemon-validation reference.

## Guidelines
1. [x] F10: add the two commented blocks to `examples/setup-corral.el.example` (a `corral-remote-hosts`
   example matching README §Remote sessions, and the TRAMP settings), covering every point of design
   §4 "F10". No code reads them. Use `vc-ignore-dir-regexp`, never `vc-handled-backends nil`.
2. [x] F11: edit the five documents, covering every point of design §4 "F11". The daemon-validation
   reference must bind `corral-remote-sessions-file` to a temp file before anything else.
3. [x] Run the full regression, compile and lint.
4. [x] Run the Manual Test Plan only in a throwaway daemon, never the author's live Emacs
   (`.agents/rules/live-session-safety.md`). tmux must be installed on both hosts by the author
   beforehand. Ask the author before touching a host's network (step 8).
5. [x] Re-measure the `AGENTS.md` line count against `wc -l *.el`, and correct it if it drifted.

## Tests
- Regression: the full ERT suite (the 214 pre-existing tests plus this iteration's).
- Review (UC-002-08): the example config holds every item UC-002-08 lists. After loading the block,
  `(string-match-p vc-ignore-dir-regexp "/ssh:remote-host:/home/me/proj/")` is non-nil, and
  `(string-match-p vc-ignore-dir-regexp "/home/me/web/")` is nil.
- Manual: the plan below.

## Manual Test Plan

1. Precondition: a throwaway daemon started as `daemon-validation.md` says, with
   `corral-remote-sessions-file` bound to a temp file, corral loaded from the working tree, and
   tmux installed on remote-host (tcsh, Kiro) and bash-host (bash, Claude). Key authentication works
   for both (`ssh -o BatchMode=yes HOST true` exits 0).
2. Launch `kiro` with the directory `/ssh:remote-host:/home/<user>/<proj>/` and `claude` with
   `/ssh:bash-host:/home/<user>/<proj>/`. Result: the buffers are named `*kiro-<proj>@remote-host*`
   and `*claude-<proj>@bash-host*`. Each harness's own header or `pwd` shows the right directory.
   The panel rows read `kr-<proj>@remote-host` and `cl-<proj>@bash-host` and move from `idle` to
   the harness's state. The temp sessions file holds both entries.
3. Start a turn in each and watch the panel through it. Result: `working`, then `idle` or `blocked`
   as on a local session. `ps -ef | grep 'ssh '` in a shell shows only the two foreground ssh
   clients and no ssh started per tick.
4. Launch on a host that does not resolve (`/ssh:no-such-host.invalid:/tmp/`). Result: ssh's error
   shows in the buffer, the row stays `idle`, and it never shows `disconnected`.
5. Exit the daemon, start a new one with the same temp file, and run `M-x corral-recover-sessions`.
   Result: both sessions are listed. The picked one reopens with its harness screen as it was and
   shows its real state on the next tick. The unpicked one stays listed on a second run.
6. On the host, run `tmux -L corral kill-session -t <name>` for the unpicked session, then pick it.
   Result: "… no longer exists on bash-host", and it is gone from the list and the file.
7. Mid-turn on remote-host, kill the local client (`pkill -f 'ssh -t remote-host'`). Result: the row
   shows `disconnected` within a tick. The turn finishes on the host. The session reattaches in the
   same buffer and shows its real state.
8. With the author's agreement, block remote-host (for example `sudo iptables` on a test host, or its
   network down). Result: the row stays `disconnected` across several retries. A keystroke typed in
   another buffer echoes at once while checks fail. `C-x k` on the session works, and the message
   names the host and the tool's session name.
9. Relaunch on bash-host, then `C-x k` the buffer. Result: `tmux -L corral ls` on bash-host no longer
   lists the session, and the file no longer holds it.
10. `/exit` inside a harness on a tmux host. Result: about a second of `disconnected`, then `idle`,
    and the entry is gone from the file.
11. Comment on `/ssh:remote-host:/home/<user>/<proj>/README.md` and send it to the remote-host
    session, then to a local session. Result: the first entry carries the relative path. The second
    carries the `use ssh -o BatchMode=yes remote-host 'cat …'` instruction, and the local harness
    reads the file with it.
12. Afterwards: the author's own `corral-remote-sessions.eld` in `user-emacs-directory` is unchanged
    (mtime) or absent.

## Definition of Done
- [x] Graduation: UC-002-08: `document` — the F10 blocks in `examples/setup-corral.el.example`; the
      throwaway-daemon halves of UC-002-01, -02, -03, -05, -09 and -06/-07 (REQUIREMENTS §4) by the
      Manual Test Plan.
- [x] Documentation: `examples/setup-corral.el.example` — both commented blocks.
- [x] Documentation: `.agents/rules/harness-design.md` (a variant is host-neutral);
      `.agents/rules/live-session-safety.md` (ssh prompts, a temp sessions file, BatchMode);
      `.agents/rules/adding-a-harness.md` (the "works over ssh and under tmux" step);
      `.agents/rules/testing.md` (TRAMP names as strings, replaced runner and child functions, the
      watch driven by hand); `ai-kit/skills/corral-test/references/daemon-validation.md` (the remote
      section).
- [x] Documentation: the `AGENTS.md` line count matches `wc -l *.el`.
- [x] Tests: `skill: corral-test`; the vc regexp check above passes.
- [x] Regression: full ERT suite via `skill: corral-test` — the iteration closes only on a clean run.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
- [x] Manual Test Plan steps 1-12 done and observed.
