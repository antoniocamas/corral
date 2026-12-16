# Q-02 to Q-04 — Send path, prompt behaviour, harness variants

Searched: all `corral-*.el` for `vterm-send*`, `vterm-insert`, `vterm--`, `emacsclient`, `paste`, `bracketed`, `submit`; read `corral-vterm.el`, `corral-harness.el`, `corral-claude.el`, `corral-scrape.el`, headers of `corral-kiro.el` / `corral-antigravity.el`; rules `harness-design.md`, `adding-a-harness.md`, `live-session-safety.md`. Nothing run against Emacs.

## Q-02 — Path into a prompt

- Only send code: `corral--vterm-send-command` (`corral-vterm.el`): `vterm-send-string` of the text, then of "\n", inside `with-current-buffer` in a 0.3 s timer, guarded by `buffer-live-p`. Sole caller: `corral--do-launch`. *grounded*
- `vterm-send-string` is declared with `&optional paste-p`; corral never passes it. No other send/insert/yank call. *grounded*
- It is a launch helper: no state check, no multi-line handling, no pane lookup. *grounded*
- Sessions hold the live buffer in `corral--sessions`, so an in-process send needs no emacsclient. *grounded / inference*
- The PoC's emacsclient route only reached the buffer from outside; the feature runs inside Emacs, so it needs target selection (completion over sessions) and a state-aware send. *inference*
- Testing a send must happen in a throwaway daemon (`live-session-safety.md`). *grounded*

## Q-03 — Multi-line input and state guard

- Bracketed paste (`paste-p` t) of multi-line text keeps one multi-line prompt and does not submit (observed, Q-10). Raw newline via plain send: untested (submit risk), *unknown*. Fill while `blocked` untested, *unknown*. Fill while `working`: text lands in the box as ordinary input (observed once). Resolved in Q-11-14-15-claude-live-tests.md.
- Trailing "\n" as a separate call submits at launch; a newline inside the text likely submits too unless it arrives as a paste. *inference*
- State classifier `corral-claude--classify`: title spinner → working; `blocked` (permission question + Yes/No line, or "esc to cancel" + "enter to confirm") tested next; then working by spinner/footer; `idle` default. *grounded*
- Sending while `blocked` lands keystrokes in the dialog and can answer it. *inference* from header comments of `corral-claude.el`.
- Sending while `working`: queued or dropped, not stated in repo. *unknown*
- `idle` is also the default for an empty tail, bare shell, Esc-interrupted screen; not proof the prompt box is ready. *grounded*
- Guard: re-run the classifier on `corral--buffer-tail` at send time (stored `:state` refreshes only once per `corral-scrape-interval`); refuse on `blocked` and `working`. Limit: cannot confirm prompt focus. *inference*

## Q-04 — Variant inventory

| Harness | File | Default variant | Paste / multi-line / submit |
|---|---|---|---|
| claude | `corral-claude.el` | `claude` | paste: one multi-line box, no submit (Q-10); raw newline unknown |
| kiro | `corral-kiro.el` | `kiro-cli chat` | see Q-12 below |
| antigravity | `corral-antigravity.el` | `agy` | see Q-13 below |

- `corral-harness.el` is registry + launch machinery. Extra variants come from user config (a comment in `corral-claude.el` gives `claude-orig --dangerously-skip-permissions` as an example). *grounded*
- The `corral-harness` struct has only `id abbrev strategy classifier tail-chars`; `harness-design.md`: "a harness describes detection only". No slot for send behaviour; a per-harness `:send` slot would be a new design decision against that rule. Alternative: one generic send guarded by classifier state. *grounded / inference*
- No variants beyond these three.

## Q-12 — kiro fill behaviour

Tested in the author's idle, empty `*kiro-trading*` (`vterm-send-string` and `vterm-send-backspace` only; no RET, no newline). *grounded, n=1*

- Placeholder `ask a question or describe a task` is replaced by the fill; no remnant. Backspacing everything brings the placeholder back.
- Fill over a typed draft appends (`F1 single line F2 more`).
- Paste mode (`paste-p` t) with newlines: one multi-line box (continuation lines indented two spaces), not submitted.
- Footer reads `Default · auto · ◔ 1%` and the prompt line starts with `›`; no idle/working marker was seen while idle.
- Fill while working (author-authorised prompt "sleep 10" submitted): footer reads `Kiro is working · Ns · Type to steer · Ctrl+S to queue`. A fill lands in the box as a draft, is not submitted, and survives the turn ending. *grounded, n=1*
- Not tested: raw newline without paste (submit risk). *unknown*

## Q-13 — antigravity (`agy`) fill behaviour

Tested in the author's idle, empty `*antigravity-danger-trading*`, same method. *grounded, n=1*

- Prompt is `> ` with no placeholder; fill lands after it.
- Fill over a typed draft appends (`F1 single line F2 more`).
- Paste mode with newlines: one multi-line box (continuation lines indented two spaces), not submitted.
- Footer ends with an explicit `[IDLE]` marker beside the context and quota counters.
- Fill while working: footer shows `[WORKING...]` plus a `Generating...` / `Running command...` line. A fill lands in the box, not submitted, and survives the turn ending (box shows `[IDLE]` again). *grounded, n=1*
- Not tested: raw newline without paste. *unknown*

## Consequence

Fill-while-working is safe to *type* in kiro and agy (text waits as a draft); whether to allow it is a policy choice, not a mechanical limit. *inference*

All three harnesses behave alike for fills: text lands in the box, appends over a draft, paste mode keeps multi-line unsubmitted. One generic fill with `paste-p` t fits; no per-harness send slot is evidenced. *inference*
