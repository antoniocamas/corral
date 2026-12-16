# Q-07 — Existing annotation and review packages

Searched: `~/.emacs.d/elpa` (none installed: annotate, org-noter, code-review, pr-review, comment-tags); web search and the annotate.el README. Pages that did not state a mechanism are marked *unknown*.

- **annotate.el** ([README](https://github.com/bastibe/annotate.el), [NonGNU ELPA](https://elpa.nongnu.org/nongnu/annotate.html)): annotates a region, or the word at point, without modifying the file. Annotations live in a database file (`annotate-file`, default `~/.emacs.d/annotations`), or beside each file with `annotate-file-buffer-local`. The database keeps a hash of each file and warns on mismatch after an outside edit (`annotate-warn-if-hash-mismatch`). Saved on kill-buffer/quit, or per action with `annotate-autosave`. Export as commented unified diffs (`annotate-export-annotations`), or integrate as comments in the buffer. The README does not say how annotations are anchored, nor what happens to them after an outside edit beyond the warning; it lists a known bug that deleting the first character of annotated text removes the annotation. *grounded; anchoring unknown*
- **org-noter** ([repo](https://github.com/org-noter/org-noter)): notes are org headings; a `NOTER_DOCUMENT` property names the document and a location property stores the position (for PDFs, page plus a fraction in forum examples). `NOTER_DOCUMENT` must sit on a parent heading. How positions are recomputed on re-render: *unknown*. *grounded / partly unknown*
- **W3C Web Annotation model** ([anchorpoint selectors](https://anchorpoint.readthedocs.io/en/stable/api/selectors.html), [Apache Annotator](https://annotator.apache.org/docs)): a Text Quote Selector holds the exact text plus prefix/suffix context to disambiguate repeated strings; a Text Position Selector holds start/end integers. Normative text was not reached; wording of the prefix/suffix rule unverified. *grounded (secondary sources)*
- code-review, pr-review, comment-tags: not searched this round; no claim made. *unknown*

## Consequence

- The pattern worth borrowing is a quote (exact text) with prefix/suffix context, plus a position hint: the shape tested in Q-06 and the one the W3C model standardises.
- annotate.el's file-hash check is a cheap way to detect an outside rewrite; Q-06 showed overlays alone collapse silently.
- No surveyed package sends annotations to a terminal agent; the prompt format stays ours (PRT-01: `file:line: comment` plus the passage as `> ` lines).
