# PRT-03 — landing

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-11-15 |
| Source | prototype.el, run.sh, live-capture.el, captures/ (no branch; code kept in folder) |

## Question

When a 5, 30 or 120 line message is pasted into the prompt of claude, kiro and antigravity, what does the screen show, where is the cursor, and can the message be found on screen?

## Verdict

All three harnesses collapse a long paste into a placeholder, so the text is often not on screen. Landing is therefore recognised by either form: the message's first and last lines in full, or a collapsed placeholder whose count matches the message. Counts: claude `❯ [Pasted text #K +N lines]` with N the newline count (collapsed even at 5 lines); kiro `›  N lines ▸   Press Tab to expand` with N the line count (full text at 6 lines, collapsed at 31 and 121); antigravity `> [Pasted text #K +N lines]` with N the line count (full text at 6 lines, collapsed at 31 and 121). After a paste each prompt reads as non-empty text with the cursor at its end, so the draft check treats it as a draft. n=1 per case.

## Learnings

- The placeholder can lag: after a bulk backspace clear, kiro and antigravity showed an empty prompt at 3 s and at 10 s for 120 lines, and the placeholder at 15 s. Whether the clear caused the lag is not established. The landing check must poll with a generous timeout.
- `live-kiro-120.txt` and `live-agy-120.txt` are captures taken before the placeholder rendered; they show the empty prompt and are kept as evidence of the lag.
- kiro and antigravity asked "Trust this folder?" in the repository directory; never answered.
- The tests ran in two sessions the author prepared (`*kiro-trading*`, `*antigravity-danger-trading*`) and in throwaway claude sessions; only paste and backspace keys were sent, nothing submitted.

## Rejected

- Matching the message text alone as the landing signal: fails for every collapsed paste.

## Carry forward

- F9: landing check by full text or placeholder with the count rules above, polling with a timeout.
- R2: the harness struct also carries a `paste-placeholder` slot.
- F7, F8: draft detection already holds for a pasted placeholder (cursor at the end of non-empty text).
- Test fixtures for F9 are the captures in `captures/`.
