# AGENTS.md — corral

**corral** is an Emacs package that tracks coding-agent sessions
(Claude Code today, other harnesses later) running in `vterm` buffers,
and shows them in a side panel color-coded by state: working, blocked
on input, or idle. Inspired by studying
[herdr](https://herdr.dev) — a similar tool built as its own standalone
terminal multiplexer — but corral lives inside Emacs and relies on
`vterm` already owning the underlying processes, so it never needs to
be one itself.

### Project Profile

- **Scale:** small. One Emacs Lisp package, 9 files at repo root (no
  sub-packages), roughly 700–900 lines of Elisp, tree two levels deep
  (`test/`, `.agents/rules/`, `docs/`).
- **Conventionality:** bespoke. The flat-file layout and ERT usage are
  standard Elisp package convention, but one invented, non-obvious
  structure governs real work here and is not inferable from general
  Elisp knowledge: the harness/variant separation (detection is never
  coupled to launch), with every harness detected by screen-scraping.
- **Context budget:** small. All source and tests fit comfortably in a
  single context window.

## Repository Structure

- `*.el` (root) — the package itself; flat, one file per
  responsibility. See `docs/architecture.md`.
- `docs/` — system documents indexed below.
- `.agents/rules/` — rules indexed below.
- `test/` — ERT tests.
- `examples/` — template user config, not part of the installed package.
- `ai-kit/` — skill sources (`skills/`), AI helper scripts, onboarding tooling.
- `scripts/` — dev scripts for the package itself (lint).

## Constraints (bind every task, including read-only ones)

- Never run anything against the author's live, actively-used Emacs
  session beyond a trivial read-only check without the author present
  — see `.agents/rules/live-session-safety.md`. Validate in an
  isolated throwaway daemon first, always.
- Do not commit unless explicitly asked — see
  `.agents/rules/git-workflow.md`.
- Treat every already-made decision (installation method, license,
  file layout, a design tradeoff) as settled. If a better approach
  occurs to you, propose it and ask — never substitute your own
  judgment and disclose the substitution after the fact.

## System Documents

- `docs/architecture.md` — Read when navigating unfamiliar code or adding a new file
- `docs/inspiration.md` — attribution and what specifically was and wasn't carried over from herdr
- `docs/deployment.md` — Read before changing how corral is installed or updated (production vs. devel, the package-vc-upgrade-on-startup pattern)

## Rules

- `.agents/rules/harness-design.md` — Read before adding or modifying a harness or its launch variants
- `.agents/rules/adding-a-harness.md` — Read before adding a new harness: the step-by-step sequence (files, requires, tests, docs, reload/teardown gotchas), and how to diagnose a reload that doesn't seem to work
- `.agents/rules/emacs-lisp.md` — Read before writing or editing any `.el` file
- `.agents/rules/live-session-safety.md` — Read before validating any change against a real Emacs session
- `.agents/rules/testing.md` — Read before writing or changing a test: how corral tests are written
- `.agents/rules/git-workflow.md`

## Skills

- `ai-kit/skills/corral-compile/` — byte-compile corral clean; run before a change is done (skill trigger: compile/byte-compile/compiler-warnings)
- `ai-kit/skills/corral-test/` — run ERT, write a corral test, or validate against a throwaway Emacs daemon (skill trigger: run tests/ERT/write a test/validate against Emacs)
- `ai-kit/skills/corral-lint/` — run checkdoc and package-lint and fix what they report (skill trigger: lint/checkdoc/package-lint/style check)
