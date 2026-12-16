# Q-11, Q-14, Q-15 — Claude live tests

Run in the author's throwaway `*claude-zai-test*` (Claude Code 2.1.322, model glm-4.7, manual mode) with `vterm-send-string`, `vterm-send-return`, `vterm-send-escape`, `vterm-send-backspace`. Single observations (n=1). *grounded*

## Q-15 — Raw newline via plain `vterm-send-string`

- Text `N1 first line\nN2 second line` sent without paste mode produced a two-line draft in the box; it was **not** submitted. A raw `\n` inserts a newline. Backspace cleared it.
- So multi-line fill does not strictly need paste mode in Claude; paste mode (Q-10) is still the safer, uniform path for all three harnesses. *inference*
- Submit is a separate `vterm-send-return`; the feature never sends it.

## Q-14 — Fill while `blocked`

- With a Bash permission dialog open (options 1 Yes … 4 No), a fill of `bfill while blocked` produced no visible change: not shown in the dialog, not answered, not queued. After Esc cancelled the dialog, the box was empty.
- Keys that match dialog options (digits 1–4, Enter, Esc, Tab) would act on the dialog; only a non-option letter was tried. *unknown* for digits and letters mapped to options.
- Consequence: the send guard must refuse on `blocked`; a fill there is lost at best and can answer the dialog at worst. *inference*

## Q-03 completion — Fill while `working`

- Fill sent two seconds into a turn lands in the box as a draft, is not submitted, and is still there after the turn ends (n=1; matches earlier observation).

## Q-11 — Suggestion vs typed draft, independent of theme

Decision: **the feature does not detect suggestions.** A fill replaces a suggestion or placeholder (typing makes it vanish), so only a real draft needs guarding. *grounded (author + tests)*

- Faces are not usable: vterm does not expose faint text (SGR 2 gets the plain face); grey (SGR 90) is a theme-dependent colour. Typed draft and submitted prompt share one face. *grounded*
- Fill over a placeholder (`Try "how do I log an error?"`) replaced it; fill over real suggestions replaced them (Q-10); in `*claude-orig-test*`, a later fill did not append to the suggestion shown (author-observed). *grounded*
- Draft guard that ignores faces and themes: the vterm cursor offset from the `❯` prompt. Placeholder: offset 2 (start of text), text length 30. Typed `draft one`: offset 11 (end of text). Cursor moved left: 9. *grounded, n=1 each*
- Gap: a draft whose cursor sits at the start looks like a placeholder; a fill would then insert before it. Rare, author-controlled. *inference*
- Design may refuse or confirm on a draft (cursor beyond offset 2, or any text with the cursor past the start), or simply append and leave review to the author.

## Left unclear

- Digits/option letters while `blocked` (deliberately not tried).
- Suggestion accepted mid-fill: the feature never sends the accept key; dropped.
