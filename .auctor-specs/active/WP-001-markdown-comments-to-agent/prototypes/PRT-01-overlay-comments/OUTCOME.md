# PRT-01 — overlay-comments

| Field | Value |
|-------|-------|
| Outcome | concluded |
| Kind | code |
| Closed | 2026-11-09 |
| Source | prototype.el, sample.md, sample2.md (no branch; code kept in folder) |

## Question

What does annotating a raw markdown buffer with overlay comments (marker, edit, delete, batch send across files) look and feel like in Emacs?

## Verdict

Answered: the overlay approach works. Comments on region/line, with numbered marker, region face, inline note, edit, delete, next, list across buffers, and batch send gathering all files into one prompt, are a viable annotation UI for raw markdown.

## Learnings

- Overlays carry the comment text and the marker/inline render; one global list of overlays gives cross-file batch and numbering.
- Send format used: `file:line: comment` followed by the quoted passage as `> ` lines.
- Session target was faked (static completing-read list with state); real routing is the keystone question, untouched here.
- Overlays are not persisted (matches vision: persistence out of scope).

## Rejected

Nothing ruled out.

## Carry forward

- Study / Requirements: annotation UI use cases (add, edit, delete, navigate, list, batch send) and prompt format.
- Session routing (which vterm gets the comments) remains open; needs its own study/prototype.
