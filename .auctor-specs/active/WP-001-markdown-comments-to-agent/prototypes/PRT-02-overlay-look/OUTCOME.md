# PRT-02 — overlay-look

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-11-15 |
| Source | prototype.el, render.el, render2.el, sample.md, sample.py, shot-fringe-note-markdown.png, shot-fringe-note-python.png, shot-mouse-list.png, shot-mouse-edit-prompt.png, shot-mouse-after-edit-delete.png, reference-antigravity.png (no branch; code kept in folder) |

## Question

How should a comment look in the buffer (marker, line or region, inline note, stale) and in the list, and how does it feel with the mouse, modelled on the antigravity screenshot?

## Verdict

Fringe marker plus inline note ("fringe + note"): a small blue triangle in the left fringe on the commented line, a light tint on the line or region, and the note on its own line below as `┕ 💬N text`, blue italic, cut with `…` to the window width, full text in the tooltip. Stale: orange triangle and `⚠N stale: old text gone — …`. List: bubble and number, `✎` and `✕` buttons, file, line, owner, comment; clicking a row jumps. Mouse: `mouse-1` on a note edits, `mouse-3` menu, `mouse-3` on a region adds.

## Learnings

- A left margin costs 5 columns and looked like a separate buffer; the fringe costs nothing.
- Every mouse action can call the same command as its key.
- A popup menu cannot be rendered to an image; only its result was checked.
- Global numbers close their gaps after a delete with no extra code.
- Terminal Emacs (`-nw`) has no fringe: not tested; the note line alone must carry the comment there.

## Rejected

- Margin marker (looks like a separate buffer, costs width).
- Yellow region plus boxed note (PRT-01 look): pushes text around.
- Note-only (no fringe marker): easy to miss when scrolling.

## Carry forward

- F1, F2 LLD: this look, the overlay structure of `prototype.el`, the list with buttons; terminal fallback is owed by F1's LLD.
- Interface Specification, GUI section of the design.
- `requirements/examples/mockups.md` replaced by these screenshots.
