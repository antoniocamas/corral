# Anatomy — WP-001-markdown-comments-to-agent

Status: approved

## Iterations

| # | Elements | Deferred | Order | Why the cut is here |
|---|----------|----------|-------|---------------------|
| 1 | R1, R2, F1, F2, F3, F4, F5, F6, F7, F8, F9 (documents D1-D5 ride with the tasks absorbing them) | none | 1 | The whole feature; see the sizing test |

## Partition check

Inventory (`auctor wp elements`): R1, R2, F1-F9 = 11 elements. Each is in exactly one iteration (1).
No element in none, none in two. F10 is retracted (no element). D1-D5 are Documents rows, not
elements; they are carried into the tasks of the elements they describe.

## Sizing test

- **Estimated task count:** about 8-10 (bonds by shared unit: F1+F2 `corral-comments.el`; F3+F4
  `corral-owner.el`; R1 and F5 `corral-core.el`; R2 with F8 harness prompt-state; F7, F6, F9
  `corral-send.el`, with a refactor-before-feature split). That is below 10-15, so the rule says
  one iteration.
- **Boundary considered:** comments+ownership (F1-F5) versus send (F6-F9).
  - Cancellation test: if the send iteration were cancelled, comments and ownership would still
    ship value (comments in the buffer, owner-first picker). If the comments/ownership iteration
    were cancelled, send has nothing to send, so it makes no sense alone.
  - Verdict: fails the symmetric test. Send is not independently shippable and nothing in the
    design is deferred or uncertain (design: "Deferrals: none"), so the defer mechanism earns
    nothing. One iteration.
- **Pre-drawn grouping:** the design's element ordering (R, F1-F9) is an LLD drafting order, not
  adopted as a delivery boundary.

## Order

Within the iteration (task order, not a boundary): refactors R1, R2 first; comments (F1, F2);
ownership (F3, F4, F5); send guard and fill (F7, F8); message and landing (F6, F9); closing
regression and documents.
