# Q-06 — Overlay lifecycle when the file changes

Searched: batch experiments in a temp dir, Emacs 31.1, `revert-buffer t t t`, overlay on the word "target" (line 2). All *grounded* (observed) unless marked.

| Scenario | Result |
|---|---|
| External append after overlay, revert | Unchanged |
| External insert before overlay, revert | Alive, shifted correctly (revert applies a diff-style replacement) |
| Edit inside the overlaid text, revert | Alive but collapsed to empty overlay |
| Total rewrite / shrink, revert | Alive but collapsed to empty at point 1: marks nothing |
| `auto-revert-handler` (called directly; timer does not fire in batch) | Same as revert |
| `save-buffer` after local insert | Alive, shifted |
| `kill-buffer` | Overlay dead, properties lost |
| Identical-content revert | Unchanged |

Text-anchor fallback (stored quote + line hint, searched after revert): finds a unique quote at its new line; with duplicates picks the match nearest the line hint; reports an orphan when the text is gone.

Consequences:
- Overlays survive clean in-place agent edits for free.
- An agent rewrite touching the anchored text collapses the overlay silently; detection needs a stored quote check.
- Comments outliving the buffer need a separate store (file, quote, line) re-anchored on visit — persistence across sessions is out of scope per the vision, but surviving kill-buffer within a session is not.
- Large file (9.8 MB, just under `large-file-warning-threshold`): overlay shifted correctly after an external prepend (9788891-9788897 to 9788899-9788905, text intact). Above the threshold: not tested. *grounded*
