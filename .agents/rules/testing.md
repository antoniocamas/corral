CODENAME: DC-TESTING-532

# Writing corral tests

ERT, one test file per tested source file: `test/corral-<name>-tests.el`.

- Test pure functions directly (a harness `--classify`,
  `corral-scrape-bottom-non-empty-lines`); avoid real vterm buffers.
- Scrape-harness fixtures come from screens captured off the real
  tool, never invented text: full screen, scrollback above the live
  footer, trailing blank padding. The classifier must key off the live
  bottom lines. Lock down stale dialog text in scrollback and
  look-alike text (a finished-turn summary resembling a spinner line).
  Examples: `test/corral-claude-tests.el`, `test/corral-kiro-tests.el`.
- Generic tick/timer logic: call `corral-scrape--tick` against a fake
  harness and fake buffers (`test/corral-scrape-tests.el`); never wait
  on a real timer.
- New behavior and every bug fix gets a test.

## Related Skills

- **`corral-test`** — run the suite, validate in a throwaway Emacs daemon
