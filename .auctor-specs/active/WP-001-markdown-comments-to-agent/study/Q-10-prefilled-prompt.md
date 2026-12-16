# Q-10 — Prefilled prompt (Claude's next-prompt suggestion)

Evidence: two read-only buffer captures and one send, taken earlier in this study from live sessions; no throwaway session yet. Nothing below was re-run.

## Observed

- An idle Claude can show a grey prefilled "next prompt" in the input box (`push it`, `go ahead, keep papiros hours, drop both`). It is not user input. Per the author: right-arrow accepts it, any other key overwrites it. *grounded (author) + observed in captures*
- Text sent with `vterm-send-string` (no newline) while a suggestion was showing replaced it; the box held only the sent text, no remnant of the suggestion. One observation, idle session. *grounded, n=1*
- Text sent while the session was `working` also landed in the box as ordinary input. *grounded, n=1*

## Consequences for the solution

- The feature must fill the prompt and never submit (author's rule). Overwriting a suggestion needs no prior clear; a C-u clear is unnecessary there.
- Sending nothing but text must not trigger "accept suggestion": right-arrow/Tab-like keys must not be used. *inference*
- A suggestion and a draft the author typed look the same to the classifier: both are `idle` (`corral-claude--classify` defaults to `idle`). Filling would overwrite a suggestion harmlessly but would mix with or clobber a real draft. *inference*
- Whether a suggestion differs from typed text on screen (dim face in the vterm buffer's text properties) is *unknown*.

## Fill tests (throwaway buffer and one live suggestion)

- Fill over the placeholder `Try "how do I log an error?"`: replaced. *grounded*
- Fill while a typed draft is in the box: appended (`F1 single line F2 more`). *grounded*
- Fill with `paste-p` t, text containing newlines: one multi-line box, not submitted. *grounded*
- Fill over a real suggestion (`commit it`): replaced; backspacing the filled text restored the suggestion. *grounded*
- C-u clears one line per press, so it is not a safe "clear box" for multi-line drafts. *grounded*
- A typed draft's prompt text has face black on `#F0F0F0` (plus matching `font-lock-face`); the same as already-submitted prompt lines. *grounded*

## Open (resolved in Q-11-14-15-claude-live-tests.md)

1. Suggestion face: moot, the feature does not detect suggestions (Q-11).
2. Raw embedded newline via plain `vterm-send-string`: not tested (submit risk). *unknown* (Q-03)
3. Fill while `blocked`: not tested. *unknown* (Q-03)
4. Suggestion accepted (right-arrow) mid-fill. *unknown*

Policy needed by the design: fill replaces suggestions and placeholders but appends to typed drafts; the feature must refuse, warn, or ask when the box holds a draft. Never send a newline; use paste mode for multi-line.
