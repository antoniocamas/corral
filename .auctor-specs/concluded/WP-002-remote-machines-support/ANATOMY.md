# Anatomy — WP-002-remote-machines-support

Status: approved

## Iterations

| # | Elements | Deferred | Order | Why the cut is here |
|---|----------|----------|-------|---------------------|
| 1 | R1, F1, F2, F3, F4, F6, F7, F8, F9, F10, F11 | none | 1 | The whole feature; no candidate boundary passes the sizing test below |

Documents rows ride with the element they carry: README §Remote sessions with F3 and F7; README
§Requirements, §Quickstart, §Troubleshooting with F1; README §Review comments with F8;
`docs/architecture.md` and `AGENTS.md` with F2.

## Partition check

Inventory: the design's Refactors table (R1), its New Functionality table (F1, F2, F3, F4, F6, F7,
F8, F9) and the elements that appear only in Documents (F10, F11) = 11 elements. Each is in exactly
one iteration (1). No element is in none, and none is in two. F5 is retired in the design (no
element).

Finding, not repaired: `auctor wp elements WP-002` reports 9 elements. It omits F10 and F11, which
the design marks `terminal` in §2.8 and counts as "the 2 document elements (F10, F11)". This
anatomy counts them, as the design does.

## Sizing test

**Estimated task count: 7-9**, below 10-15, so the rule says one iteration. The estimate comes from
the bonds the design's units show:

- R1 alone: the only refactor, numbered first.
- F2 alone: core register and recovery, harness names, panel label.
- F1, F3, F4 and F6 likely as one task. F4 is the default value of F3's defcustom (entangling
  change). F3 realises no scenario until F1 uses it (floor). F6 extracts `corral--spawn-session`
  from `corral--do-launch`, the definition F1 edits (entangling change).
- F7, possibly joined to that task: F6's `corral-persist--on-kill` cancels F7's timers, an edit to
  one definition. Whether this bond holds, or F6 ships `on-kill` with an empty cancel step that F7
  fills, is decided at the task cut and shown with the tests T1-T6 and G1-G3.
- F8 alone (`corral-owner.el`, plus an additive hook function in `corral-persist.el`).
- F9 alone (`corral-send.el`).
- F10 with F11: documents only, no bond, bundled toward the ceiling.
- A closing regression task with every manual daemon run.

**Candidate boundary A:** remote launch, identity, ownership and send (R1, F1, F2, F3, F8, F9, F10)
| persistence (F4, F6, F7, F11).

- Persistence cancelled: `corral-default-persist` is `tmux` and F1 wraps every launch in it, so
  iteration 1 would either carry F4 anyway, leaving tmux sessions on hosts that `C-x k` never ends
  (that is F6), or change the settled default to `none`. The rest does not make sense as designed.
- Launch cancelled: persistence has no remote session to keep alive.
- Verdict: fails both ways. It also splits the F1-F6 bond on `corral--do-launch` across iterations.

**Candidate boundary B:** remote sessions with persistence (R1, F1, F2, F3, F4, F6, F7, F11) |
comments on remote files (F8, F9, F10).

- Comments cancelled: remote sessions launch, persist, reattach and recover; local comments are
  untouched. Remote-file comments would be degraded, not broken: the assign prompt offers sessions
  that cannot read the file, and a path outside the session directory is sent as a TRAMP name.
  Iteration 1 makes sense alone.
- Remote sessions cancelled: F8's `~` resolution runs on F6's background runner and reads F2's
  stored `:directory`. F9's same-machine rows need a remote session. Only F9's "local session reads
  a remote file over ssh" row would stand alone.
- What the cut would buy: none of the three reasons. No deploy has to land first, no decision in
  iteration 1 changes iteration 2's design ("Deferrals: none"), and remote-file comments have no
  separate schedule. Iteration 2 would hold 2-3 tasks, so its approval gate costs more than it
  earns.
- Verdict: fails. One iteration.

**Pre-drawn groupings not adopted:** the design's LLD order (F3, F4, F1, F2, F6, F7, R1, F8, F9) is a
drafting order. The design names three costly parts (remembered sessions, `disconnected` with
reattach, the stored directory). They set the task order below and are not used as boundaries.

## Order

Task order within the iteration. The costly, late-found parts the design names go as early as
their dependencies allow:

1. **R1**: the only refactor. It goes first so that F2 and F8 build on one `corral--real-name`.
2. **F2**: the stored `:directory` (one of the design's three costly parts) and the REMOTE argument
   to `corral--register` that F1 and F6 pass.
3. **F1 with F3 and F4, then F6**: launch through tmux and the remembered-sessions file (costly
   part 2). These go first among the features because everything after them runs on a remote
   session.
4. **F7**: the link watch, `disconnected` and reattach (costly part 3). It needs F6's runner,
   attach line and `on-kill`.
5. **F8**: it needs F6's runner for `~` resolution.
6. **F9**: it uses F3's quoting. Ownership (F8) decides which sessions reach it.
7. **F10 and F11**: documents describing finished behaviour. F11's daemon-validation reference must
   exist before the closing task uses it.
8. **Closing regression task**: the full ERT suite, compile and lint, and every manual step of the
   iteration (F1's launches on remote-host and bash-host, F6's restart and `C-x k`, F7's drop and
   reattach) in a throwaway daemon with a temp sessions file. Manual steps go last, so none of
   them stalls a later task.

Risk already retired before this iteration: PRT-04 ran F4's typed lines, the title passthrough, the
`/proc` children read and the `C-u` clear on both hosts (bash with tmux 3.6, tcsh with tmux 2.7). The
late daemon runs therefore confirm the plan rather than test it for the first time.
