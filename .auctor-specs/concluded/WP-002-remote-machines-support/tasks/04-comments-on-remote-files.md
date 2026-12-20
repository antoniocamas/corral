# 04 — Comments on remote files: same-machine ownership and remote message entries

## Type
Feature. Iteration 1. Absorbs: F8, F9. Depends on: 01 (`corral--real-name`), 02 (`:host :user
:directory`), 03 (`corral-remote-quote`, the background runner for `~` resolution).

Why one task: F8 and F9 both realise UC-002-06-S1 and UC-002-07 (F8 decides who may receive a file,
F9 what that session is told). The scenario is the verification event.

## Mandatory Reading
- `DESIGN_PLAN.md` §2.2 (lexical names, no round trip), §2.7 (F8, F9 rows), §3 "F8 — Host-aware
  ownership", "F9 — Remote message entries"; §4 "F8 — `README.md` §Review comments".
- `REQUIREMENTS.md` UC-002-06, UC-002-07, UC-002-10 (S2); `requirements/examples/comment-message.md`.
- `.agents/rules/emacs-lisp.md`, `.agents/rules/testing.md`.
- Documents (`README.md`, `docs/architecture.md`): write for the reader who acts on it, stating each
  rule prescriptively, one rule to a sentence, with its consequence where that is not obvious. State
  each fact once and point to the section that holds it by name rather than copying it. Keep it as
  small as its job allows: no filler, and nothing another document already holds. Match the
  structure and conventions of the neighbouring documents of the same kind.
- The implementor must also discover, through the project's documentation-routing rule (`AGENTS.md`
  "System Documents" and "Rules"), the guidelines covering the specific files touched.

## Description
Ownership becomes machine-aware: a session owns only files on its own machine (same user and host,
any method). The assign prompt offers only sessions that can read the file, and refuses with the
reason when none can. A session launched at a `~` directory gets it resolved once in the background.
Message entries carry the path the receiving session's machine understands, or, for a remote file
sent to a local session, the ssh instruction for reading it. No remote call runs during ownership or
send.

Files affected: `corral-core.el`, `corral-owner.el`, `corral-send.el`, `corral-persist.el`,
`test/corral-owner-tests.el`, `test/corral-send-tests.el`, `test/corral-persist-tests.el`,
`README.md`, `docs/architecture.md`.

## Guidelines
1. Read both LLDs and their worked tables. `comment-message.md` holds the exact expected strings.
2. F8:
   - Add `corral--same-machine-p` in core.
   - In `corral-owner-default`, a session is a candidate only on the same machine, and the prefix test
     runs on local names.
   - Add `corral-owner--can-read-p` and the optional PATH filter of `corral-owner--read-session`,
     with both callers (`corral-owner--offer`, `corral-owner--change`) passing their path, and the
     three refusal texts.
   - Add `corral-persist--resolve-home` on the change hook, through task 03's runner.
3. F9:
   - Rename `corral-send--relative-path` to `corral-send--entry-path`, as a `cond` over the design's
     case table, quoting only through `corral-remote-quote`.
   - `corral-send--entry` calls it. Add `(require 'corral-remote)` in `corral-send.el`. The
     signatures of `corral-send--entry` and `corral-send--message` are unchanged.
4. Sessions in tests are registered with a stored `:directory`; no TRAMP access.

## Tests
All unit (ERT).
- `test/corral-owner-tests.el`: every row of F8's worked table, covering default owner, assign
  prompt offers and both refusals. Also: `/ssh:` and `/sshx:` names of one machine compare equal; a
  different user is another machine; `corral-comment-send` with no readable session raises and keeps
  the comments pending (UC-002-07-S3). Existing local ownership tests pass unchanged.
- `test/corral-send-tests.el`: every row of F9's worked table as an exact string, including the path
  with a space quoted twice; UC-002-07-S2's mixed message (only the remote entry carries the
  instruction); building a message starts no process.
- `test/corral-persist-tests.el`: a `~/proj` directory triggers one runner call with
  `cd ~/proj && pwd`; exit 0 with `/home/me/proj` rewrites `:directory`, the `corral-directory`
  process property and the file; a failure or a relative output leaves them; a non-`~` directory
  triggers none.

## Definition of Done
- [x] Graduation: UC-002-06, UC-002-07, UC-002-10-S2: `test` — the tests above.
- [x] Documentation: `README.md` §Review comments covers every point of design §4 "F8".
- [x] Documentation: `docs/architecture.md` — `corral-owner.el` and `corral-send.el` entries: the
      same-machine rule (`corral--same-machine-p` in core) and remote paths.
- [x] Documentation: docstrings and Commentary of `corral-comment-send`,
      `corral-comment-assign-owner`, `corral-owner.el` and `corral-send.el` (REQUIREMENTS §6).
- [x] Tests: `skill: corral-test`.
- [x] Regression: full ERT suite via `skill: corral-test`; no existing test edited.
- [x] Code checks: `skill: corral-compile` clean, `skill: corral-lint` clean.
