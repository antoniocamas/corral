# Send message — worked by hand

`not yet run`: the code does not exist; implementation verifies. The preamble is fixed text: `Review these comments:` for several, `Review this comment:` for one, with no count. Wording of the other lines is illustrative; what binds is what each comment carries (UC-001-11-S4, S5, S6, S11): path relative to the session's directory (full path when outside it), line or line range, the comment text, and the start of the passage, at most 20 characters, cut with `…` when longer, verbatim.

Session `trading` runs in `~/trading`; it owns `wp-012/plan.md` (comments 1 and 2), `wp-012/design.md` (comment 3) and `scheduler.py` (comment 4, lines 20 to 23). Comment 2's passage is "retry count" (11 characters).

```
Review these comments:

[1] wp-012/plan.md:12 — why three?
    > retry three times be…
[2] wp-012/plan.md:8 — rename
    > retry count
[3] wp-012/design.md:5 — duplicate of ADR-4?
    > ## Retry policy
[4] scheduler.py:20-23 — extract this
    > def schedule_job(job…
```

Checks by hand: "retry three times be" is 20 characters, so the 36-character passage is cut and marked; "retry count" is 11, sent whole with no mark; "## Retry policy" is 15, whole; "def schedule_job(job" is 20 and the passage is longer, so cut and marked. Comments in numbering order. Entered in the prompt as one multi-line paste, never submitted (UC-001-12).
