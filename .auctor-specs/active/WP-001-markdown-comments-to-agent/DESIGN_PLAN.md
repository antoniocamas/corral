# Design — WP-001-markdown-comments-to-agent

Depth: **medium** (agreed). At stake: a new in-memory Emacs Lisp feature, nothing persisted, so most choices are cheap to reverse; the send into live agents and the ownership rules are where a wrong shape costs most. Budget: about 9 pages with the LLD; ask before going past it.

Artifact types: source code (Emacs Lisp functions and structs), tests (ERT), documents.

## 1. Current Implementation

- Sessions live in `corral--sessions`, an in-memory hash keyed by pane-id; record `:buffer :harness :variant :suffix :state :updated-at`; no directory or pid field (`corral-core.el:168-198`, `verified — source`). The session's directory is its buffer's `default-directory`, equal to the process's real directory for 5 of 5 live sessions once both sides go through `file-truename` (Q-01 "Checked later", `verified — document`).
- A closed session leaves the registry and `corral-session-change-hook` runs (`corral-core.el:203-207`, `verified — source`): the hook is the one place that learns of a close.
- The only way into a prompt is `corral--vterm-send-command` (type text, then "\n", after 0.3 s), called only by launch (`corral-vterm.el:66-75`, `verified — source`). Nothing checks state or draft.
- A harness is a struct `id abbrev strategy classifier tail-chars`; the classifier maps a tail string to a state (`corral-harness.el:42-47`, `verified — source`). `harness-design.md`: detection only, screen-scraping, evidence-based rules.
- Attention order and the session picker: `corral-switch-to-attention`, `corral--attention-candidates` (`corral-core.el:390-433`, `verified — source`); `C-c C-SPC` is bound in `corral-session-mode-map` and by the example config.
- Fill behaviour of all three harnesses (replace placeholder, append to draft, paste keeps one multi-line unsubmitted draft, fill while working waits as a draft, fill while blocked is lost or may answer the dialog): Q-10, Q-12, Q-13, Q-14, each `verified — document`, n=1.
- Overlays follow clean in-place edits and collapse silently on rewrites; a stored quote plus line hint re-finds the text (Q-06, `verified — document`). `C-c M-c` is unbound in markdown-mode, gfm-mode and vterm-mode (Q-05, `verified — document`).
- Consumers of `corral--sessions` and the attention helpers: the panel, the scrape tick and `corral-core.el` itself (`grep` of `corral--sessions`/`corral--attention-` in `*.el`); the new accessors in R1 add to them and change none.

## 2. High Level Design

### 2.1 Architecture

Units, then components (a component groups the units that carry one responsibility):

| Component | Units | State |
|-----------|-------|-------|
| Comments | `corral-comments.el` (store, overlays, anchoring, commands, minor mode, keymap) | Create |
| Ownership | `corral-owner.el` (file-to-session resolution, assignments, picker) | Create |
| Send | `corral-send.el` (message, guard, fill, landing, send command) | Create |
| Session core | `corral-core.el` (accessors, attention order), `corral-harness.el` (struct slot), `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el` (prompt-state functions) | Modify |
| Terminal glue | `corral-vterm.el` (fill primitive) | Modify |
| Docs and config | `docs/architecture.md`, `AGENTS.md`, `corral.el` Commentary and requires, `examples/setup-corral.el.example` | Modify |
| Tests | `test/corral-comments-tests.el`, `test/corral-owner-tests.el`, `test/corral-send-tests.el`, additions to `test/corral-core-tests.el` and the harness test files | Create / Modify |

Diagram: [components](design/diagrams/components.puml). Logical grouping and physical grouping coincide here: one component per responsibility, each file one component.

### 2.2 Approach

Three new files on top of the session registry. Comments (new) holds every comment as a struct over an overlay and owns the commands and the minor mode; Ownership (new) answers "which session owns this file" from live sessions plus remembered assignments; Send (new) builds one message for one session, guards, fills the prompt with paste and never submits, then clears. Session core and Terminal glue are modified only to expose what the new files need: a session-directory accessor, a harness `prompt-state` slot, a fill primitive, and an owner-first ordering of the existing picker, reached through a hook variable `corral-attention-preferred-function` that Ownership sets, so Session core never calls a new file.

Why this shape: one file per responsibility is the project's own layout (`docs/architecture.md`), and the three new files have one-way dependencies (Send uses Comments and Ownership; Ownership uses Session core; Comments uses neither), so none needs a UI or session knowledge it should not have. Detection stays in harnesses (`harness-design.md`): the draft check is a per-harness `prompt-state` function, because the three prompts look different, and the generic send asks it. Sacrificed: the fill path is generic, with no per-harness send slot, because Q-10, Q-12 and Q-13 observed the three harnesses taking a paste identically (`verified — document`, n=1 each); PRT-03 repeated it with message-sized pastes in all three (`verified — invocation`): the paste behaves alike, only the collapsed placeholder differs per harness, which is why F9 reads a per-harness placeholder pattern.

Decisions that would be hard to undo:

- **Comment identity and numbers.** Comments sit in one global list in creation order; the visible number is the position in that list, never stored. Entailed: deleting closes gaps for free (UC-001-04-S2), cross-file numbering is free (UC-001-01-S3). Advantage: no renumbering code. Disadvantage: a number is not stable across deletions, which is what the requirements ask. Alternative considered: stored monotonic ids with a separate display number, rejected because it adds a second number to keep consistent for nothing a use case needs.
- **Assignments are keyed by `file-truename` path prefix to a pane-id**, longest prefix wins, pruned when the pane leaves the registry. Alternative: key by session name/buffer name, rejected: names are reusable (UC-001-10-S5 requires a new session not to inherit).
- **Send is the only writer into a session.** One function fills; no other code path types comments into a prompt, so the never-submit rule has one place to hold (UC-001-12-S2).

**Where state is kept.** All of it in memory, in Emacs Lisp data structures; nothing is written to disk (persistence is out of scope in the vision, and a session cannot outlive Emacs anyway):

| State | Structure | Lives until |
|-------|-----------|-------------|
| Comments | `corral-comments--list`, one global list of `corral-comment` structs (text, quote, line hint, stale flag), each holding its overlay in its buffer | the comment is deleted or sent, or its buffer is killed (`kill-buffer-hook`) |
| Assignments | `corral-owner--assignments`, an alist of (real path . pane-id) | its session leaves the registry (pruned by `corral-session-change-hook`), or the author removes it |
| Sessions | existing `corral--sessions` | unchanged |

"Remembered, never asked again" therefore means for the life of the Emacs process and of the session assigned, which is exactly how long an assignment can be meaningful (UC-001-10). No `.corral/` directory or JSON file exists.

### 2.3 Impacted Units (Component level)

| Unit | Type | Location | Action | Notes |
|------|------|----------|--------|-------|
| `corral-comments.el` | source file | root | Create | store, overlays, commands, mode |
| `corral-owner.el` | source file | root | Create | resolution, assignments |
| `corral-send.el` | source file | root | Create | message, guard, fill, send |
| `corral-core.el` | source file | root | Modify | accessors; owner-first order |
| `corral-harness.el` | source file | root | Modify | `prompt-state` slot |
| `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el` | source files | root | Modify | prompt-state functions |
| `corral-vterm.el` | source file | root | Modify | fill primitive, cursor offset |
| `corral-scrape.el` | source file | root | Modify | one public fresh-state function shared with the tick |
| `corral.el` | source file | root | Modify | requires, Commentary |
| tests, docs, example config | tests, documents | `test/`, `docs/`, `examples/` | Create / Modify | rows fill in per element |

Rows at file-and-function grain are written in each element's Low Level Design.

### 2.4 Interface Specification

**Bindings policy (`author decision`).** corral only defines commands and keymaps; it binds nothing by itself (the `C-c <letter>` family is the user's, per Emacs convention and `emacs-lisp.md`). The recommended bindings live in `examples/setup-corral.el.example`, which the user copies and edits into their own config; there is no command that writes a setup file (the author withdrew it). The commands below are in the new global minor mode `corral-comments-mode`, whose keymap is `corral-comments-map`; every command is `(interactive)` and calls `user-error` outside a file buffer.

Recommended bindings, all `C-c <letter>` except the well-known `C-c C-SPC`. Taken in the author's own config (read-only grep of `~/.emacs.d/setup-files`, `verified — source`): `C-c c` (agent-shell claude, to be rebound by the author: they do not use agent-shell), `C-c g`, `C-c k`, `C-c f`, `C-c l` (corral launch). `C-c c`, `C-c p` and `C-c a` are unbound in a batch Emacs with `projectile-mode` on (the one installed package of the author's that binds `C-c` keys; `verified — invocation`), and appear in no `C-c <letter>` form (`kbd`, strings, `define-key`, `use-package` `:bind`) in `init.el` or `setup-files/` apart from the agent-shell line commented out above (`verified — source`). magit and flycheck bind `C-c g` and `C-c f` only if the author turns that on; those letters are not used here. Bindings (`author decision`; the letters inside the map were confirmed by the author):

| Key | Binds | Why |
|-----|-------|-----|
| `C-c C-SPC` | `corral-switch-to-attention` | unchanged |
| `C-c l` | `corral-launch-map` | unchanged |
| `C-c c` | `corral-comments-map` ("comment"; author decision, replaces agent-shell's binding in their config) | the comment commands, below |
| `C-c p` | `corral-show-panel` (`author decision`) | panel toggle from any buffer; today only `C-c C-o` inside corral buffers |

Not bound by default, deliberately: `corral-rename-session` and `corral-switch-to-session` (panel-only, `r` and `RET` there), `corral-adopt-buffer` and `corral-recover-sessions` (rare), the assignment commands beyond the map. The example adds the keys used from inside a session buffer to `vterm-keymap-exceptions` (`C-c C-SPC`, `C-c l`, `C-c p`).

| Command | Key (inside prefix) | Notes |
|---------|-----|-------|
| `corral-comment-add` | `a` (`C-c c a`) | region or line |
| `corral-comment-edit` | `e` | at point; empty text deletes |
| `corral-comment-delete` | `d` | at point |
| `corral-comment-next` / `-previous` | `n` / `p` | in buffer |
| `corral-comment-list` | `l` | all buffers; RET jumps |
| `corral-comment-reanchor` | `r` | stale comment; pick from list |
| `corral-comment-next-stale` | `S` | |
| `corral-comment-assign-owner` | `o` | file or folder, level and session |
| `corral-comment-list-assignments` | `O` | change, remove |
| `corral-comment-send` | `s` | one session; fills, never submits |

Mouse (`author decision`): the comment's marker and note carry an overlay keymap and `help-echo`. `mouse-1` on the marker or note edits it; `mouse-3` on a comment opens a menu (edit, delete, re-anchor, next, previous); `mouse-3` on a selected region offers "Add comment"; rows of the list buffer are clickable (jump). Menu items call the same commands, so keyboard and mouse never differ.

#### GUI

Settled by PRT-02 (`prototypes/PRT-02-overlay-look/OUTCOME.md`; renders in [mockups](requirements/examples/mockups.md)), `author decision`:

- **Marker:** a triangle in the left fringe on the first commented line (blue; orange when stale). No margin column.
- **Line or region:** a light tint over the whole line, a multi-line comment tints every line, a comment on a few words underlines just those words. Faces inherit from the theme so light and dark both work.
- **Note:** on its own line below the commented text, indented like the commented line: `┕ 💬N text`, italic blue, cut with `…` to the window width, full text in the tooltip.
- **Stale:** orange triangle, `⚠N stale: old text gone — …`.
- **List:** bubble and number, `✎` edit and `✕` delete buttons, file, line, owner session, comment; a click elsewhere on a row, or `RET`, jumps.
- **Mouse:** `mouse-1` on a note or marker edits (minibuffer pre-filled); `mouse-3` on a comment opens a menu (edit, delete, re-anchor if stale, next); `mouse-3` on a selected region adds "Add comment" to the context menu; every action calls the same command as its key.
- **Delete** has no confirmation (UC-001-04-S5).
- **Terminal Emacs** has no fringe: the note line alone carries the comment. `emacs -nw` run under `script` with the prototype drew `┕`, the bubble and the note text (`verified — invocation`, captured output); F1's LLD holds the details.

Changed: `corral-switch-to-attention` (`C-c C-SPC`) keeps name, key and candidate set; new variable `corral-attention-preferred-function` (nil or a function returning a pane-id for the current buffer); when the current buffer is a file buffer with one owning session, that session is offered first (UC-001-16). Removed: none. Help: each command's docstring states what it does, needs and never does; the mode's docstring is what `C-h m` shows with the keys; `apropos-command` "corral comment" lists the `corral-comment-*` names (UC-001-14).

Harness struct: new optional slots `paste-placeholder` (used by F9) and `prompt-state`, a function `(TAIL POINT-OFFSET) -> 'empty | 'draft | nil`, `nil` for "cannot tell". POINT-OFFSET is where the vterm cursor sits inside TAIL (nil if outside): the claude draft check needs the cursor (Q-11), not text alone. Fill primitive: `(corral--vterm-fill buffer text)` pastes TEXT and sends no return.

### 2.5 Unit Communication

Send sequence: [send-sequence](design/diagrams/send-sequence.puml). The state is re-read at send time from a fresh tail, never the stored `:state` (UC-001-13-S4). Ownership is computed at send time from the live registry, and assignments are pruned by `corral-session-change-hook` (UC-001-10).

### 2.6 Refactors

| # | Refactor | Component | Artifact type | Units | Scenarios | Status | Verification | Mandatory Reading |
|---|----------|-----------|---------------|-------|-----------|--------|--------------|-------------------|
| R1 | Public session accessors: real directory, live-session list, harness id | Session core | source code | `corral-core.el` | UC-001-06-S1 (enables) | terminal | existing core tests pass | HLD |
| R2 | Harness struct gains `prompt-state` | Session core | source code | `corral-harness.el` | UC-001-13-S1 (enables) | terminal | existing harness tests pass | HLD |

### 2.7 New Functionality

| # | Feature | Component | Artifact type | Units | Scenarios | Status | Verification | Mandatory Reading |
|---|---------|-----------|---------------|-------|-----------|--------|--------------|-------------------|
| F1 | Comments: add, edit, delete, list, jump, mode and keys | Comments | source code | `corral-comments.el` | UC-001-01, 02, 03, 04 | terminal | ERT per mode, UC-001-01-S5 table | HLD, F1 LLD |
| F2 | Anchoring and stale handling, re-anchor | Comments | source code | `corral-comments.el` | UC-001-05, 15 | terminal | ERT editing the file under the buffer | HLD, F2 LLD |
| F3 | Ownership resolution: deepest session, ties, symlinks | Ownership | source code | `corral-owner.el` | UC-001-06, 07 | terminal | ERT with fake session sets | HLD, F3 LLD |
| F4 | Assignments, picker offer, change/remove, end on close | Ownership | source code | `corral-owner.el` | UC-001-08, 09, 10 | terminal | ERT with fake registry | HLD, F4 LLD |
| F5 | Owner-first order of the session picker | Session core | source code | `corral-core.el` | UC-001-16 | terminal | ERT on candidate order | HLD, F5 LLD |
| F6 | Send command and message | Send | source code | `corral-send.el` | UC-001-11 | terminal | ERT on message from fixed comments | HLD, F6 LLD |
| F7 | Guard and fill: draft, blocked, gone, no session; never submit | Send, Terminal glue, Session core | source code | `corral-send.el`, `corral-vterm.el`, `corral-scrape.el`, `corral-claude.el` | UC-001-12-S1, S2, S5, S6, UC-001-13 | terminal | ERT with fake buffers; throwaway daemon | HLD, F7 LLD |
| F8 | Draft detection for kiro and antigravity | Session core | source code | `corral-kiro.el`, `corral-antigravity.el` | UC-001-13-S1 (kiro, antigravity rows) | terminal | ERT on screens captured from throwaway sessions | HLD, F8 LLD |
| F9 | Landing verification (message seen in the prompt before clearing) | Send, Session core | source code | `corral-send.el`, `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el` | UC-001-12-S3, S4 | terminal | ERT on screens captured by the landing spike | HLD, F9 LLD |

| F10 | ~~`corral-write-setup`~~ — retracted by the author; replaced by document D4 (the example config), no element | — | — | — | — | — | — | — |

Scenarios with no element: none. UC-001-12-S3 and S4 (clear only on landing) are realised by F9.

### 2.8 Documents

| # | Document | New or modified | What | Status |
|---|----------|-----------------|------|--------|
| D1 | `docs/architecture.md` | modified | bullets for the three new files and the changed ones | — |
| D2 | `AGENTS.md` | modified | Project Profile counts (files, lines) | — |
| D3 | `corral.el` Commentary and requires | modified | the feature, the ownership rules, the never-submit rule, and where the example config is | — |
| D4 | `examples/setup-corral.el.example` | modified | replaced by the short version in [design/interfaces/setup-corral.el.example](design/interfaces/setup-corral.el.example): install, `corral--sync-upgrade` (now with `package-desc-dir`, since `package-vc--checkout-dir` is void until package-vc is loaded, so `ignore-errors` made the sync a silent no-op: verified in a fresh batch Emacs, `fboundp` nil, `package-desc-dir` correct), `corral-configure` (variants and keys), comments mode, vterm exceptions, `corral-reload-from-source`; the user copies it and adds their own variants | — |
| D5 | `examples/setup-corral-devel.el.example` | modified | the same `corral--sync-upgrade` fix (done) | — |

### 2.9 Risks

- **Large pastes collapse in every harness prompt** into a placeholder, and the placeholder can take seconds to appear (PRT-03): handled by F9, which accepts the full text or a placeholder whose count matches and polls with a timeout.
- **Draft check for claude rests on the cursor offset** (Q-11, n=1): a draft with the cursor at the start reads as empty; the fill would insert before it. Accepted in the requirements (rare, author-controlled).
- **The send races the agent**: state can change between the check and the fill. The check is made at the moment of sending and the window is milliseconds; no further guard (`author decision` implicit in UC-001-13-S4).
- **Overlays in a buffer reverted by the agent collapse**: handled by F2's stored quote.
- **Global minor mode adds a prefix map to every buffer**: the chosen prefix must be free in the modes the author uses; commands refuse outside file buffers.
- **Stale display** is settled by PRT-02 (see GUI); cheap to change.

### 2.10 Test Methodology

ERT, one test file per source file, per `.agents/rules/testing.md`: pure functions tested directly (ownership, message, anchoring), fake sessions and buffers for the registry, no real vterm and no timer waits. Harness prompt-state functions use screens captured from the real tool (F7 claude; F8 awaits its captures). The live check of fill and landing runs only in a throwaway daemon against throwaway sessions (`live-session-safety.md`, and the standing rule: no keys into live claude buffers).

| # | Element | Fully automatable? | Manual verification needed |
|---|---------|--------------------|----------------------------|
| R1, R2 | accessors, struct slot | Yes | — |
| F1 | Comments | Yes (overlay look: No) | markers, inline note and numbers read correctly in a real window |
| F2 | Anchoring | Yes | — |
| F3 | Ownership | Yes | symlinked path on the author's setup |
| F4 | Assignments | Yes | — |
| F5 | Picker order | Yes | `C-c C-SPC` from a file buffer shows the owner first |
| F6 | Message | Yes | — |
| F7 | Guard and fill | Partly | in a throwaway session per harness: draft refused, empty prompt filled, nothing submitted |
| F8 | Yes | — |
| F9 | Yes | — |

### 2.11 Patterns and Conventions

Elisp conventions of `.agents/rules/emacs-lisp.md` (prefixes, docstrings, `user-error`, no load-time effects); `cl-defstruct` for the comment, as `corral-harness` does; observation through `corral-session-change-hook`, as the panel and scrape tick do, so Session core never calls the new files; minor mode with a keymap for `C-h m` discoverability, as `corral-session-mode` does.

### Completeness detectors

- **D1 grounding:** every claim in section 1 cites source or study; claims about key and fill behaviour cite Q-05, Q-10 to Q-14. Findings: the "paste at message size" claim is not grounded: converted to the F9 deferral.
- **D2 assumption register:** (a) fill behaves alike in all harnesses (observed n=1 each, `verified — document`; re-checked with message-sized pastes in PRT-03); (b) kiro and antigravity prompt layout: the prompt lines and the placeholder are in Q-12 and Q-13 (`verified — document`), the rules are F8's, written against captured screens; (c) landing: the prompt shows either the message or a collapsed placeholder, and may lag (`verified — invocation`, PRT-03); (d) the prefix and letters are free in the author's config (`verified`, see 2.4). No finding left unhandled.
- **D3 breakdown reachability:** every part is named with its units and scenarios; no part reads "figure out X".
- **D4 pre-mortem:** F7 — a paste placeholder breaks the draft check (it does not: PRT-03 shows a pasted placeholder reads as non-empty text with the cursor at its end); F2 — a cheap re-find picks the wrong duplicate (accepted, nearest line); F4 — a session renamed keeps its pane-id (assignment follows, desired). Nothing found beyond the above.

Deferrals: none.

## 3. Low Level Design

#### R1 — Public session accessors

**Current Implementation.** `corral--attention-live-sessions` (`corral-core.el:347-355`) returns an alist of `(PANE-ID . SESSION)` for sessions whose buffer is live; its only caller is `corral--attention-sorted-pane-ids` (`corral-core.el:366`) — `grep` of `*.el` and `test/*.el`, `verified — source` (LSP find-references not run). The session plist has no directory: it is the buffer's `default-directory` (Q-01).

**Approach.** Make the registry readable by the new files without touching its private hash. Rename `corral--attention-live-sessions` to `corral-live-sessions` (one caller, updated in place). Add `corral-session-get (PANE-ID KEY)` for `:buffer`, `:harness`, `:state`, and `corral-session-directory (PANE-ID)`: `file-truename` of the live buffer's `default-directory`, with a trailing slash, nil when the session or buffer is gone. The directory is computed at call time and never stored, since the buffer's value is the live one (stale `cd` risk accepted, Q-01).

**Impacted Units.** `corral-core.el`: `corral--attention-live-sessions` (rename, becomes `corral-live-sessions`), `corral--attention-sorted-pane-ids` (call site), new `corral-session-get`, `corral-session-directory`.

**Test Methodology.** HLD 2.10, fully automatable, in `test/corral-core-tests.el` with fake registry entries on temp buffers (the file's existing pattern, e.g. around lines 200-221): a session reached through a symlinked directory returns the real path; a killed buffer returns nil; `corral-live-sessions` omits a dead buffer. Existing attention tests must pass unchanged.

**Data Contract Verification.** No data stored: the session plist gains no key.

**Patterns and Conventions.** Public `corral-` names reading the registry only, as the attention helpers do; `emacs-lisp.md` docstrings; no load-time effects.

**File Changes.** Modify: `corral-core.el`. Tests: `test/corral-core-tests.el`.

#### R2 — Harness struct gains `prompt-state`

**Current Implementation.** `corral-harness` is `id abbrev strategy classifier tail-chars` (`corral-harness.el:42-47`). Constructors use keyword arguments in `corral-claude.el:197`, `corral-kiro.el:185`, `corral-antigravity.el:158` and in tests (`test/corral-panel-tests.el:63`, `test/corral-harness-tests.el:52`, `test/corral-scrape-tests.el:47,110`), `verified — source` by `grep`; none passes a slot that would shift.

**Approach.** Add two optional slots, `prompt-state` and `paste-placeholder` (a function of the message's line count returning the regular expression of the collapsed paste, used by F9), both default nil, so no caller changes. Its function is `(TAIL POINT-OFFSET) -> 'empty | 'draft | nil`; it is pure, evaluated only at send time, never by the scrape tick. nil, or a function returning nil, means "cannot tell"; what the send does then is F7's decision. Comment in the struct: the slot describes detection only, consistent with `harness-design.md`.

**Impacted Units.** `corral-harness.el`: `cl-defstruct corral-harness` (new slot and its accessor `corral-harness-prompt-state`).

**Test Methodology.** HLD 2.10, automatable, in `test/corral-harness-tests.el`: a harness built without the slot reads nil; one built with a function returns it. Existing harness, scrape and panel tests pass unchanged.

**Data Contract Verification.** No data stored.

**Patterns and Conventions.** Extends the struct as `tail-chars` was added (an optional override); detection only, per `harness-design.md`.

**File Changes.** Modify: `corral-harness.el`. Tests: `test/corral-harness-tests.el`.

#### F1 — Comments: add, edit, delete, list, jump, mode, GUI

**Current Implementation.** None: `corral-comments.el` does not exist. PRT-01 and PRT-02 (`prototypes/`) show the overlay approach working; their code is throwaway and is not copied. Overlays follow clean in-place edits (Q-06, `verified — document`). `corral-session-mode` is the model for a minor mode with a keymap whose docstring `C-h m` shows (`corral-core.el:82-146`, `verified — source`).

**Approach.**
- **Data.** `(cl-defstruct corral-comment overlay text quote line stale)`; one global list `corral-comments--list` in creation order. The number is the position in the list after dropping dead overlays, never stored (HLD 2.2). `quote` and `line` are filled at creation for F2. Lists are tens of entries: linear scans are fine.
- **Add.** `corral-comment-add (TEXT)`; interactive form reads TEXT with `read-string`. `user-error` unless `buffer-file-name`; empty TEXT creates nothing. Region if active, else the current line; overlay `make-overlay BEG END nil t nil`. A comment on part of a line gets the underline face, whole lines and multi-line regions the line tint (PRT-02).
- **Render** (the GUI section): overlay `before-string` carries a `left-fringe right-triangle` display; `after-string` carries `\n<indent>┕ <bubble>N text`, cut with `…` to the window width, with `keymap`, `mouse-face` and `help-echo` on it. Bubble is `corral-comments-bubble`, a `defcustom` defaulting to "💬". Faces `corral-comment-line`, `-region`, `-note`, `-marker`, `-stale` inherit the theme with light and dark variants. Every comment re-renders after any add, edit, delete or kill, because numbers shift. Notes re-render on `window-size-change-functions`; when a buffer shows in several windows of different widths the selected window's width is used.
- **Terminal Emacs.** There is no fringe: the fringe display is ignored and the note line, which already carries bubble, number and text, alone shows the comment. `corral-comments-bubble` can be set to a plain character where the emoji does not draw. Settles the GUI section's owed item: a throwaway `emacs -nw -Q` run of the prototype under `script` drew `┕`, 💬 and the note text, `verified — invocation`.
- **At point.** The comments whose overlay meets the current line; one is used directly, several are offered by number. Edit pre-fills the minibuffer with the text; an empty result deletes (UC-001-03-S4). Delete leaves no trace (UC-001-04-S5).
- **Next and previous** in the buffer, ordered by overlay start; at the end `user-error "No further comment"`.
- **List.** `corral-comments-list-mode`, a `tabulated-list-mode` child: bubble and number, `✎` and `✕` buttons (each re-prints the list), file, line, owner, comment; `RET` or a click on the rest of the row jumps. The owner column calls `corral-comments-owner-function` (nil: blank), a hook variable Ownership sets, so this file never requires Ownership.
- **Mode and keys.** Global minor mode `corral-comments-mode` whose docstring is the manual (for `C-h m`) and which adds an "Add comment" item on a selected region to `context-menu-functions`. `corral-comments-map` is a prefix keymap holding `a e d n p l r S`; the mode binds it to no key. The files that own `o O s` (Ownership, Send) add theirs when loaded.
- **Kill.** One global `kill-buffer-hook` function, active while the mode is on, removes that buffer's comments from the list and re-renders the rest.

**Impacted Units.** `corral-comments.el` (new): `corral-comment` struct, `corral-comments--list`, `corral-comment-add/-edit/-delete/-next/-previous/-list`, the public readers and writers other files use, `corral-comments-all` (live comments in numbering order) and `corral-comments-remove (COMMENT)`, with the struct's own accessors (`corral-comment-text`, `-quote`, `-overlay`, `-stale`), `corral-comments--render`, `corral-comments--rerender`, `corral-comments-list-mode`, `corral-comments-mode`, `corral-comments-map`, faces, `corral-comments-bubble`, `corral-comments-owner-function`. `corral.el`: `require`.

**Test Methodology.** HLD 2.10, `test/corral-comments-tests.el`, temp files opened with `find-file-noselect` (no real window), `read-string` bypassed through the TEXT argument. Checks: add, edit, delete, empty text, numbering across two buffers and gap closing, kill drops comments, file text byte-identical after every action; the S5 modes (markdown, text, python, elisp, c, json) plus a mode defined in the test, to prove no per-mode list; refusals in `*scratch*`, a `shell-mode` buffer, a dired buffer and a `vterm`-named non-file buffer; next and previous including the end. Manual Test Plan: in a real window, compare with `prototypes/PRT-02-overlay-look/shot-fringe-note-*.png`; click `mouse-1` and `mouse-3` on a note, on a region, and the `✎` `✕` buttons; open a file in `emacs -nw` and check the note line alone is enough and the bubble reads.

**Data Contract Verification.** The comment lives only in memory (HLD 2.2 state table). Producers: add and F2 (`overlay text quote line stale`). Consumers: the renderer reads `overlay text stale`; the list reads the same plus buffer and line; F2 reads and writes `quote line stale`; F6 reads `text quote stale` and the overlay bounds for the line range. Create, read, update, delete: add, list and note, edit, delete — all in this element. No loader, no parser, nothing persisted.

**Patterns and Conventions.** `cl-defstruct` as `corral-harness` does; minor mode with keymap and manual docstring as `corral-session-mode`; observation through hooks, no calls into session code; `emacs-lisp.md` (prefixes, docstrings, `user-error`, `:group 'corral`).

**File Changes.** Create: `corral-comments.el`. Modify: `corral.el`. Tests: `test/corral-comments-tests.el`.

#### F2 — Anchoring, stale handling, re-anchor

**Current Implementation.** None in the project. Q-06 (`verified — document`): an insert before the passage shifts the overlay, an edit inside it or a rewrite collapses it silently (to point 1 on a rewrite), and a stored quote plus line hint re-finds a unique passage, picks the nearest of duplicates and reports an orphan when the text is gone. `after-revert-hook` runs after `revert-buffer` (so after auto-revert) with the hook value in effect *before* the revert, and a custom `revert-buffer-function` may skip it — `verified — document` (the variable's own help in Emacs 31.1). A buffer-local `after-revert-hook` entry survives a revert in `python-mode`, `markdown-mode` and `emacs-lisp-mode` and still runs (`verified — invocation`, Emacs 31.1, batch); the hook is nonetheless global and installed by the minor mode, which needs no per-buffer install or removal.

**Approach.**
- **Check on revert.** One function on the global `after-revert-hook`, installed and removed by `corral-comments-mode`; it acts only on the current buffer's comments. For each: if the overlay is alive and its text equals `quote`, only the line hint is refreshed (shift, or an unrelated edit: UC-001-05-S1, S5). Otherwise search the buffer for `quote` (`search-forward`, literal): one match moves the overlay there (S2); several, the one whose line is nearest the hint, ties to the earlier (S3); none marks the comment stale (S4).
- **Stale.** The overlay is moved back to the old line (clamped to the buffer end), because a collapsed overlay marks nothing; `quote`, `text` and `line` are kept; `stale` is set; the render shows the stale look from the GUI section. A stale comment stays pending and is never sent (F6 filters on `stale`).
- **Re-anchor.** `corral-comment-reanchor`: stale comments of the buffer are offered in a `completing-read` showing number, old quote and text (skipped when there is exactly one); the new place is the active region, else the current line (UC-001-15-S1, S2); the overlay moves, `quote` and `line` are re-read, `stale` clears, number and text stay. No stale comment: a message, nothing changes (S4). The reviewer never types a line or the old text.
- **Next stale.** `corral-comment-next-stale` jumps to the next stale comment's old place and echoes its old quote (S5).

**Impacted Units.** `corral-comments.el`: `corral-comments--revalidate` (the hook function), `corral-comments--find-quote`, `corral-comment-reanchor`, `corral-comment-next-stale`; the mode function installs and removes the hook.

**Test Methodology.** HLD 2.10, `test/corral-comments-tests.el`, automatable and without a window: write a temp file, add a comment, rewrite the file on disk, call `revert-buffer` with no confirmation, assert overlay text and line. One test per scenario (insert above, moved paragraph, two copies at known lines, rewritten away, unrelated edit), re-anchor on a region and on a line, the pick with `completing-read` stubbed, the none case, next-stale. Also one test that the hook runs after a revert in a mode-resetting buffer.

**Data Contract Verification.** Writes `quote`, `line`, `stale` on the F1 struct; readers are F1 (render, list) and F6 (the stale filter and the quote start). A quote is the exact buffer text at creation or re-anchor, so the search compares like with like; a quote with newlines is matched literally. A comment edited by the reviewer keeps its `quote`: only the passage is the anchor.

**Patterns and Conventions.** Observation through a global hook installed by the minor mode, as the panel and scrape tick observe `corral-session-change-hook`; pure helpers (`--find-quote` takes a buffer, a quote and a line hint) testable on their own.

**File Changes.** Modify: `corral-comments.el`. Tests: `test/corral-comments-tests.el`.

#### F3 — Ownership resolution

**Current Implementation.** None: `corral-owner.el` does not exist. Inputs it relies on: R1's `corral-live-sessions` and `corral-session-directory` (real path, trailing slash, nil if gone), and the live registry, which drops a closed session at once (`corral-core.el:203-207`, `verified — source`). `file-truename` resolves a symlink in the middle of a path, keeps a trailing slash on a directory, and also works for a path that does not exist, and `string-prefix-p` of the two truenames then tells containment — `verified — invocation` (Emacs 31.1, batch: `link/sub/new.md` gave `real/sub/new.md`, `link/` gave `real/`, `nope/x/y.md` was returned as is, containment `t`).

**Approach.** One pure function, `corral-owner-default (FILE &optional SESSIONS)`, returning the default owner of FILE from the sessions live now (SESSIONS defaults to `(corral-live-sessions)`; the argument exists so tests need no registry):

1. TRUE = `file-truename` of FILE.
2. Keep the sessions whose `corral-session-directory` is a prefix of TRUE.
3. If none, the result is `(none)`.
4. Otherwise take the longest directory among them (the deepest) and the sessions sharing exactly that directory: one gives `(owned . PANE-ID)`, several give `(tied . PANE-IDS)`.

The tie is decided at the deepest level that contains the file and never falls to a shallower session (UC-001-07-S3); a deeper single session wins over a tie above it (S2); a tie elsewhere does not touch a file outside its folder (S5). Closing one of two tied sessions turns the tie into an owner on the next call (S4). Nothing is stored or cached: the session set is read at call time (UC-001-06-S6). Assignments (F4) are a layer over this function, never inside it. A remote (TRAMP) FILE goes through the same code with no special case. Checked against a real host over `ssh` (`verified — invocation`, Emacs 31.1, batch, read-only): `file-truename` of `/ssh:<host>:/var/run/` gave `/ssh:<host>:/run/` (the remote symlink resolved), `file-truename` of a not-yet-existing `/ssh:<host>:/var/run/new.md` gave `/ssh:<host>:/run/new.md`, the remote directory is a prefix of the remote file, and is not a prefix of a local path.

**Impacted Units.** `corral-owner.el` (new): `corral-owner-default`. `corral.el`: `require`.

**Test Methodology.** HLD 2.10, `test/corral-owner-tests.el`, automatable: fake sessions are plists on temp buffers whose `default-directory` is a temp directory tree, passed as SESSIONS. One test per scenario, UC-001-06-S1 to S6 and UC-001-07-S1 to S5, including a symlinked directory (S4) built with `make-symbolic-link` in a temp tree and a file under no session; the automated tests stay local, since a test must not need a network host. Manual Test Plan: on the author's setup, a file opened through `~/agenticAI/agentic-resources` resolves to the session started in `~/trading/agentic-resources`, both ways round. Remote: with a session whose directory is on a real host (a vterm opened with a TRAMP `default-directory`), a file on that host owned by that session and the same path on the local machine unowned.

**Data Contract Verification.** No data stored. Reads the registry only through R1's accessors; its result `(owned . ID)`, `(tied . IDS)` or `(none)` is what F4 wraps and F5 and F6 consume.

**Patterns and Conventions.** A pure function over explicit inputs, as the harness classifiers are; no hook, no state; `emacs-lisp.md`.

**File Changes.** Create: `corral-owner.el`. Modify: `corral.el`. Tests: `test/corral-owner-tests.el`.

#### F5 — Owner-first order of the session picker

**Current Implementation.** `corral-switch-to-attention` (`corral-core.el:409-433`) builds `corral--attention-candidates` (`corral-core.el:390-407`, called only there and by two tests, `test/corral-core-tests.el:266,281`; `grep`, `verified — source`), drops the current buffer's session, and offers the rest in attention order with the first as the default. Core knows nothing about files or ownership.

**Approach.** Core stays independent: a new variable `corral-attention-preferred-function` (nil, or a function of no arguments returning a pane-id or nil). After the current session is dropped, if the function returns a pane-id that is among the candidates, that candidate moves to the front and becomes the default; the rest keep today's order (UC-001-16-S1, S2). Ownership sets the variable at load, as the panel adds its hook at load (`corral-panel.el:174`): `corral-owner--preferred` returns the owner's pane-id when the current buffer visits a file and `corral-owner-of-file` answers `(owned . ID)`, and nil for a tie, no owner or a buffer that is not a file (S3, S4, S5), so those cases are exactly today's behaviour. Accepting the first offer is today's focus code (S6). To let F4's picker reuse the ordering, `corral--attention-candidates` becomes the public `corral-attention-candidates` (two test call sites renamed).

**Impacted Units.** `corral-core.el`: the `corral-session-mode` docstring gains one line pointing to `corral-comments-mode` (so `C-h m` in a session buffer mentions the feature), `corral-attention-preferred-function` (new), `corral-switch-to-attention` (reorder step and docstring), `corral--attention-candidates` renamed `corral-attention-candidates`. `corral-owner.el`: `corral-owner--preferred`, the `setq` at load. `test/corral-core-tests.el`: two renamed call sites.

**Test Methodology.** HLD 2.10, automatable. `test/corral-core-tests.el`: with sessions blocked, working and idle and a preferred function returning the idle one, the offered first candidate and the default are the idle one and the rest follow attention order; with the function nil or returning a non-candidate, the order is unchanged (all existing attention tests pass as they are). `test/corral-owner-tests.el`: `corral-owner--preferred` for an owned file, an assigned file, a tied folder, an unowned file and a non-file buffer. Manual Test Plan: `C-c C-SPC` from a file buffer shows its session first in the real picker.

**Data Contract Verification.** No data stored.

**Patterns and Conventions.** A hook-style variable observed by core and set from outside, as `corral-session-change-hook` lets the panel observe core without core calling it; `emacs-lisp.md` docstrings, and the changed docstring of `corral-switch-to-attention` states the new first-place rule (UC-001-14).

**File Changes.** Modify: `corral-core.el`, `corral-owner.el`. Tests: `test/corral-core-tests.el`, `test/corral-owner-tests.el`.

#### F4 — Assignments, picker offer, end on close

**Current Implementation.** F3's `corral-owner-default` gives the default owner. A closed session leaves the registry and `corral-session-change-hook` runs (`corral-core.el:203-207`, `verified — source`); the hook also runs on every state change. The session picker pattern, with the state shown beside each name, is `corral-attention-candidates` (F5) and its annotation function in `corral-switch-to-attention` (`corral-core.el:425-433`, `verified — source`). `corral-reload-from-source` wipes in-memory state defined in reloaded files (`docs/architecture.md`, "Reload vs. persistence", `verified — document`).

**Approach.**
- **State.** `corral-owner--assignments`, an alist `(PATH . PANE-ID)` of real paths (`file-truename`): a path ending in `/` is a folder, any other is one file. Memory only (HLD 2.2).
- **Lookup.** `corral-owner-of-file (FILE &optional SESSIONS ASSIGNMENTS)`: the longest PATH matching TRUE (a file key by equality, a folder key as a prefix) wins, so a file beats its folder, which beats its parent (UC-001-08-S5), and any assignment beats the default (S6); no match falls to `corral-owner-default`. A match answers `(owned . PANE-ID)`.
- **Levels.** `corral-owner--levels (FILE)`: the file, then each ancestor directory up to the root (`/`, or the root of a remote host), whether or not any session's directory contains it (S1, S7). Shown abbreviated (`~`).
- **Assign.** `corral-comment-assign-owner`: from a file buffer pick a level, then a live session through `corral-attention-candidates` with state annotation; stores `(PATH . PANE-ID)`, replacing an existing entry for PATH, and sends nothing (S8). `corral-owner-ensure (FILE)` is what Send calls when FILE has no owner or a tie: the same two picks, the assignment stored and the pane-id returned so the send proceeds (S2, S3); cancelling anywhere returns nil and stores nothing (S9). The offer lists only live sessions: all of them for a tie, no owner or a path outside every session (S1, S7).
- **Remembered.** Later lookups find the stored entry, so the question is never asked again (S4).
- **List, change, remove.** `corral-comment-list-assignments`: when empty, a message and no buffer (UC-001-09-S5); otherwise a `tabulated-list-mode` child listing path, session and `file` or `folder` (S1) with the same `✎` `✕` buttons as the comments list: `✎` picks another live session for that path (S2), `✕` removes it (S3); nothing closes a session. Pending comments are never touched: ownership is computed at send, so they follow the new owner (S4).
- **Close.** `corral-owner--prune`, on `corral-session-change-hook`, drops every entry whose pane-id is no longer in the registry, so the files fall back to F3 at once (UC-001-10-S1 to S3, S6); the comments themselves are in F1 and stay (S4). A new session gets a new pane-id, so it inherits nothing (S5).
- **Keys.** `o` and `O` in `corral-comments-map`, added when `corral-comments` is loaded (`with-eval-after-load`), so Ownership has no hard dependency on Comments. The owner column of the comments list (F1) calls `corral-owner--label`, set as `corral-comments-owner-function`.
- **Reload.** `corral-reload-from-source` clears the assignments with the rest of the reloaded state; `corral-recover-sessions` restores sessions, not assignments. Documented in D1.

**Impacted Units.** `corral-owner.el`: `corral-owner--assignments`, `corral-owner-of-file`, `corral-owner--levels`, `corral-owner--read-session`, `corral-owner--assign`, `corral-owner-ensure`, `corral-comment-assign-owner`, `corral-comment-list-assignments`, `corral-owner-assignments-mode`, `corral-owner--prune`, `corral-owner--label`, the hook and key setup.

**Test Methodology.** HLD 2.10, `test/corral-owner-tests.el`, automatable with a fake registry and `completing-read` stubbed through `cl-letf` (the two picks fed in order): UC-001-08-S1 to S9 (the offered levels and sessions, whole-folder and single-file assignment, remembered, most specific wins, assignment over default, outside every directory, assign ahead of a send, cancel), UC-001-09-S1 to S5, and UC-001-10-S1 to S6 (the prune is run by removing a session from the fake registry and calling the hook; a same-named new session inherits nothing). Manual Test Plan: with the author's real picker (their completion framework), the offer reads clearly with the levels first and sessions with their states; the assignments list buttons click.

**Data Contract Verification.** One alist of `(string . string)`, in memory only. Writers: assign and `corral-owner-ensure` (create), the change button (update: replaces the pane-id of an existing PATH), remove and prune (delete). Readers: `corral-owner-of-file` (every lookup, by path rule above) and the list. A folder key always carries its trailing slash and a file key never does, so equality and prefix never mix; a key whose pane-id is gone is removed by prune, and `corral-owner-of-file` also ignores any entry whose pane-id is not live, so a stale entry can never route a send.

**Patterns and Conventions.** Observation through `corral-session-change-hook`, as the panel does; picker reuse from core; a `tabulated-list-mode` child with the buttons of F1's list; `emacs-lisp.md` (prefixes, docstrings, `user-error`, no load-time effects beyond hooks and variables as `corral-panel.el` does).

**File Changes.** Modify: `corral-owner.el`. Tests: `test/corral-owner-tests.el`.

#### F6 — Send command and message

**Current Implementation.** None: `corral-send.el` does not exist. The pieces it composes: F1's comments (`corral-comments-all`, `corral-comments-remove`, struct accessors), F3 and F4's `corral-owner-of-file` and `corral-owner-ensure`, F5's `corral-attention-candidates`, R1's accessors, and F7's `corral-send--deliver`. PRT-01's send was a preview with a faked session list and is not reused (`prototypes/PRT-01-overlay-comments/OUTCOME.md`).

**Approach.** `corral-comment-send` sends one session's pending comments to that session and nobody else (UC-001-11-S10: the command calls the deliver function exactly once, and no command sends to every session).

1. **Target.** From a file buffer: `corral-owner-of-file` on the buffer's file; `(owned . ID)` is the target, and `(tied …)` or `(none)` goes to `corral-owner-ensure`, which offers the pick of F4 and returns the pane-id or nil (cancel: nothing happens). Before anything, with no live session at all: `user-error` that there is no session, comments untouched (UC-001-13-S6). From a buffer that is not a file (S9): the sessions that own at least one pending comment are offered through `corral-attention-candidates` filtered to them; none: `user-error`.
2. **Selection** (`corral-send--pending-for ID`): the comments of `corral-comments-all`, in numbering order, whose file is owned by ID and which are not stale. Other sessions' files, unowned files and stale comments stay pending (S2, S3, S7). Empty: `user-error "No pending comments for <session>"` (S8).
3. **Message** (`corral-send--message COMMENTS DIRECTORY`, pure): first line the preamble, fixed text with no setting: `Review these comments:` for several comments and `Review this comment:` for one (no count), a blank line, then per comment `[N] PATH:LINE — TEXT` and below it `    > QUOTE`. PATH is relative to the session's directory (`corral-session-directory`), or the full absolute path when the file lies outside it. LINE is the overlay's line, or `A-B` for a comment over several lines (S5). QUOTE is the first line of the commented text, at most 20 characters; longer is cut at 20 and ends with `…`, shorter is whole with no mark (S4, S11). A multi-line comment text continues on indented lines. Every character is sent as stored, except control characters other than newline and tab, which become U+FFFD (S6, `author decision`). The format example is `requirements/examples/send-message.md`.
4. **Deliver and clear.** `(corral-send--deliver ID MESSAGE)` (F7) signals `user-error` when it refuses (draft, blocked, gone, no session) and the comments stay untouched; when it returns, the selected comments are removed with `corral-comments-remove`, the other sessions' comments untouched (UC-001-12-S3), and the echo area says how many comments were filled into which session (UC-001-12-S7). No window changes.

The key `s` is added to `corral-comments-map` with `with-eval-after-load`, as F4 does.

**Impacted Units.** `corral-send.el` (new): `corral-comment-send`, `corral-send--target`, `corral-send--pending-for`, `corral-send--message`, `corral-send--clean`, `corral-send--relative-path`. `corral.el`: `require`. Uses F7's `corral-send--deliver` through the interface above.

**Test Methodology.** HLD 2.10, `test/corral-send-tests.el`, automatable. The message function is pure and tested on fixed comments built over temp files: UC-001-11-S1 (several files, one message, numbering order), S4 (the 20-character cut with its mark), S11 (short passage whole), S5 (range `20-23`), S6 (`#include "a>b` intact, and an ESC in a quote replaced), the outside-directory full path, and the preamble in the singular for one comment and the plural for several. Selection tests use a fake registry and owner results: S2, S3, S7, S8, S9 (the pick, with `completing-read` stubbed), S10 (deliver stubbed and counted: exactly one call). Clearing is tested with `corral-send--deliver` stubbed to return and to signal. Manual Test Plan: in a throwaway session, a send fills the prompt and the comments disappear from their buffers.

**Data Contract Verification.** Nothing is stored. Producers: the F1 struct (`overlay text quote stale`) and the buffer's file and lines. The message is an interface whose consumers are F7 (pastes it) and the agent and the reviewer, who read it: every field in the example (path, line or range, text, quote) comes from one named accessor, and the `…` cut is applied to a passage that is still current, since stale comments are excluded.

**Patterns and Conventions.** A pure function for the message and the selection, thin command around them (as the classifiers are pure and the tick is thin); `emacs-lisp.md`.

**File Changes.** Create: `corral-send.el`. Modify: `corral.el`, `corral-comments.el` (the two public functions, F1). Tests: `test/corral-send-tests.el`.

#### F7 — Guard and fill

**Current Implementation.** The only text-into-prompt code is `corral--vterm-send-command` (`corral-vterm.el:66-75`, `verified — source`): it types a command and "\n", on a timer, for launch only; nothing checks state or draft. The scrape tick classifies a session from `corral--buffer-tail` with `corral-scrape-title` bound to the buffer's `corral-vterm-title` (`corral-scrape.el:137-151`, `verified — source`); the stored `:state` is as old as the last tick. `vterm-send-string` is `(STRING &optional PASTE-P)`; with PASTE-P it wraps the characters in start-paste and end-paste, and it waits for the process (`vterm.el:1254-1265`, `verified — source`). The terminal cursor is the buffer's point after a redraw (`vterm-module.c`, `adjust_topline` at 515-528 and `Fvterm_reset_cursor_point` at 1426-1432), and `(save-excursion (vterm-reset-cursor-point))` returns it without moving anything (`vterm.el:1894-1905`), `verified — source`. Observed fills, all n=1 (`verified — document`): a paste of several lines stays one unsubmitted draft in claude, kiro and antigravity (Q-10, Q-12, Q-13); a fill replaces a placeholder or a suggestion and appends to a typed draft; a fill while working waits as a draft; a fill while blocked shows nothing and might answer the dialog (Q-14); a raw newline in claude inserts a newline and submit is a separate return key (Q-15). The claude cursor lies at offset 2 of the `❯` line over a placeholder, at the end of the text over a typed draft, and one place left after a left move (Q-11).

**Approach.** `(corral-send--deliver PANE-ID MESSAGE)` runs the checks and the fill in one synchronous pass, with no timer between them, so the state cannot change between check and fill (UC-001-13-S4). In order:

1. **Gone.** No such session, or its buffer is dead: `user-error` that the session is gone, nothing typed (UC-001-13-S3).
2. **Fresh state.** `corral-scrape-state-now PANE-ID` (new, public, in `corral-scrape.el`; the tick calls it too, so the title binding and tail logic exist once) classifies the live tail now. `blocked`: `user-error` to retry once the session is idle (UC-001-13-S2, S4). `working` and an absent classification are not refused: a fill while working waits as a draft (UC-001-12-S5, S6), and an unknown state is allowed on the author's decision.
3. **Prompt.** The harness's `prompt-state` (R2) gets the same fresh tail and the cursor's offset inside it (nil when the cursor is outside the tail). `empty` goes on. `draft`: `user-error` telling the reviewer to submit or clear the draft first, nothing typed (UC-001-13-S1). nil, which only happens when the screen shows no prompt line at all (a dialog or a startup screen), refuses with a message that the prompt is not visible: nothing typed, comments kept; with no prompt line visible nothing can be sent (`author decision`).
4. **Fill.** `(corral--vterm-fill BUFFER TEXT)` (new, `corral-vterm.el`): inside the buffer, one `vterm-send-string` with PASTE-P t and no other key. It sends no return, no Escape, no accept key and appends no newline, so it can never submit (UC-001-12-S2; Q-15). F6 has already replaced control characters in the text, so it cannot carry an escape sequence out of the paste.
5. **Land.** `deliver` waits for F9's landing check; only when it succeeds does `deliver` return `filled`. A refusal or a failed landing leaves the comments in place (UC-001-12-S3 and S4 are F9's).

**Claude's prompt-state** (`corral-claude--prompt-state TAIL POINT-OFFSET`, in `corral-claude.el`, pure): find the last line of TAIL that starts with `❯ `; the text is what follows. Empty text, or a cursor at the start of the text (offset 2 on that line), gives `empty`, which covers both the placeholder and a grey suggestion without telling them apart (Q-11: no face or theme is used); a cursor anywhere past the start of non-empty text gives `draft`; no such line, or a cursor that is not on it, gives nil. Known gap, accepted in the requirements: a draft whose cursor sits at its start reads as empty.

**Impacted Units.** `corral-send.el`: `corral-send--deliver`, `corral-send--tail-and-offset`. `corral-vterm.el`: `corral--vterm-fill`, `corral--vterm-cursor-offset`. `corral-scrape.el`: `corral-scrape-state-now` (new), `corral-scrape--tick` (calls it). `corral-claude.el`: `corral-claude--prompt-state` and its slot in the harness registration. `corral-send.el` also holds the no-session check F6 calls.

**Test Methodology.** HLD 2.10, `test/corral-send-tests.el`, `test/corral-scrape-tests.el`, `test/corral-claude-tests.el`. Pure and fake-buffer tests: a closed buffer is refused; the stored state `idle` with a fresh classification `blocked` is refused (S4); `blocked` is refused (S2); `working` and unknown are filled (UC-001-12-S5); a `draft` is refused with the draft and comments untouched (S1); `empty` is filled; the fill test stubs `vterm-send-string` and `vterm-send-return` and asserts exactly one paste call with the message untouched and no return, no Escape, no newline (UC-001-12-S2); a refusal types nothing. Claude prompt-state fixtures are screens and cursor offsets captured from a throwaway claude session, per `.agents/rules/testing.md` and `harness-design.md` (never invented): placeholder, grey suggestion, typed draft with the cursor at the end, typed draft with the cursor moved left, and a screen with no prompt line. Manual Test Plan, in throwaway sessions only (`live-session-safety.md`, and no keys into a live session): per harness, an empty prompt is filled with a multi-line message and nothing is submitted; a typed draft is refused and left unchanged; a blocked session is refused.

**Data Contract Verification.** No data stored. The contract between F7 and a harness's `prompt-state`: TAIL is `corral--buffer-tail` with the harness's `tail-chars`, POINT-OFFSET is the cursor's character offset from the start of TAIL or nil, and the result is `empty`, `draft` or nil; the classifier and `prompt-state` read the same tail, so they agree about the screen.

**Patterns and Conventions.** Detection stays in the harness (`harness-design.md`): `prompt-state` is a pure function of tail and offset, like the classifiers; the fresh-state function removes a duplicated tail-and-title block rather than adding a second one; the fill is the one place text enters a prompt.

**File Changes.** Modify: `corral-vterm.el`, `corral-scrape.el`, `corral-claude.el`. Create: none beyond `corral-send.el` (F6). Tests: `test/corral-send-tests.el`, `test/corral-scrape-tests.el`, `test/corral-claude-tests.el`.

#### F8 — Draft detection for kiro and antigravity

**Current Implementation.** Study facts, `verified — document` (Q-12, Q-13, n=1 each, author's throwaway sessions): kiro's prompt line starts with `›`, its empty state is the placeholder `ask a question or describe a task`, a fill over a typed draft appends, and a multi-line paste continues on lines indented two spaces; antigravity's prompt is `> ` with no placeholder, a fill lands after it, and its footer reads `[IDLE]` or `[WORKING...]`. Both classifiers look only at the live bottom lines through `corral-scrape-bottom-non-empty-lines` (`corral-kiro.el`, `corral-antigravity.el`; `harness-design.md`).

**Approach.** Two pure functions with R2's signature, `corral-kiro--prompt-state` and `corral-antigravity--prompt-state`, registered in each harness's slot. Neither needs the cursor, because the empty state is literal text. Within the bottom lines of TAIL: kiro finds the last line starting with `›`; the text after it being empty or the placeholder (case-insensitive, trimmed) gives `empty`, any other text `draft`. Antigravity finds the last line starting with `> `; empty text gives `empty`, any text `draft`. No such line gives nil, handled by F7. Scoping to the bottom lines keeps an earlier `›` or `>` in scrollback or quoted output from being read as the prompt.

**Impacted Units.** `corral-kiro.el`: `corral-kiro--prompt-state`, harness registration. `corral-antigravity.el`: `corral-antigravity--prompt-state`, harness registration.

**Test Methodology.** HLD 2.10, `test/corral-kiro-tests.el`, `test/corral-antigravity-tests.el`, with fixtures captured from throwaway sessions (never invented): idle empty, idle with a typed draft, a multi-line draft, a working screen, and a screen with an earlier prompt-looking line in scrollback; each asserts `empty`, `draft` or nil. Manual Test Plan as for F7, per harness.

**Data Contract Verification.** No data stored; same tail and result contract as F7.

**Patterns and Conventions.** As the classifiers: pure, scoped to the bottom lines, evidence-based; `emacs-lisp.md`.

**File Changes.** Modify: `corral-kiro.el`, `corral-antigravity.el`. Tests: `test/corral-kiro-tests.el`, `test/corral-antigravity-tests.el`.

#### F9 — Landing verification

**Current Implementation.** None. PRT-03 (`prototypes/PRT-03-landing/OUTCOME.md`, `verified — invocation`, n=1 per case) captured what each prompt shows after a pasted message of 5, 30 and 120 lines: claude `❯ [Pasted text #K +N lines]` (collapsed even at 5 lines, N the newline count of the message); kiro full text at 6 lines and `›  N lines ▸   Press Tab to expand` at 31 and 121 (N the line count); antigravity full text at 6 lines and `> [Pasted text #K +N lines]` at 31 and 121 (N the line count). The placeholder can lag: kiro and antigravity showed an empty prompt at 3 s and at 10 s for 120 lines right after a bulk clear, and the placeholder by 15 s.

**Approach.** `corral-send--await-landing (PANE-ID MESSAGE)`, called by F7's `deliver` right after the fill. It polls the session's live tail every 0.3 s, through `accept-process-output` so timers run, for a constant 20 seconds (private, not a setting). It succeeds when, within the bottom lines of the tail, either (a) the message's first line and its last non-empty line both appear, or (b) the harness's collapsed-paste form for this message appears: the harness's `paste-placeholder` (R2) returns the expected regular expression from the message's line count L: claude `\[Pasted text #[0-9]+ \+(L-1) lines\]`, kiro `›[ ]+L lines`, antigravity `\[Pasted text #[0-9]+ \+L lines\]`. Matching the count means a placeholder left by an earlier paste does not count. On success F7's `deliver` returns `filled` and F6 clears the comments. On the timeout, or if the session is killed meanwhile, `deliver` signals `user-error` that the send did not land and the text may still appear, so the reviewer checks the prompt before sending again; the comments stay (UC-001-12-S4). A late-landing message makes the next send hit F7's draft check, so it cannot be pasted twice.

**Impacted Units.** `corral-send.el`: `corral-send--await-landing`, `corral-send--landed-p (TAIL MESSAGE HARNESS)` (pure). `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el`: `corral-*--paste-placeholder` and their slot in the harness registration.

**Test Methodology.** HLD 2.10, `test/corral-send-tests.el` and the three harness test files. `corral-send--landed-p` is pure and tested on fixtures taken from `prototypes/PRT-03-landing/captures/` (real captures, per `testing.md`): each harness at 5, 30 and 120 lines after the paste is landed; the before-paste screens and the lagging captures (`live-kiro-120.txt`, `live-agy-120.txt`) are not; a placeholder with the wrong count is not (a stale earlier paste). The wait loop is tested with the tail function stubbed to change after some polls, to time out, and to see the buffer killed (comments untouched). Manual Test Plan: in throwaway sessions, a send of 3 and of 40 comments each lands and clears.

**Data Contract Verification.** No data stored. The three regular expressions are the whole contract with the screens; each is derived from a named capture in `captures/`, and a harness that changes its placeholder text fails the fixtures first.

**Patterns and Conventions.** Detection in the harness (`harness-design.md`): the placeholder pattern is a per-harness function beside `prompt-state`, the check itself a pure function of tail, message and harness; evidence-based, with real captures as fixtures.

**File Changes.** Modify: `corral-send.el`, `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el`. Tests: `test/corral-send-tests.el`, `test/corral-claude-tests.el`, `test/corral-kiro-tests.el`, `test/corral-antigravity-tests.el`.

## 4. Document Design

#### D1 — `docs/architecture.md`

**What changes.**
- Add a bullet for each new file: `corral-comments.el` (comment store, overlays, anchoring, list, mode and map), `corral-owner.el` (file-to-session ownership, assignments, the picker offer), `corral-send.el` (message, guard, fill, send).
- `corral-core.el` bullet: the public accessors `corral-live-sessions`, `corral-session-get`, `corral-session-directory`; `corral-attention-candidates` and `corral-attention-preferred-function`.
- `corral-harness.el` bullet: the `prompt-state` slot; the three harness bullets: each has a prompt-state function.
- `corral-vterm.el` bullet: the fill primitive; `corral-scrape.el` bullet: `corral-scrape-state-now`.
- Replace the `examples/setup-corral.el.example` bullet: it is the short recommended setup the user copies and edits.
- "Reload vs. persistence": comments and assignments are in memory only and are lost with `corral-reload-from-source`, like `corral--sessions`.

#### D2 — `AGENTS.md`

**What changes.**
- Project Profile: the file count (nine) and the line estimate, to the real numbers once the files exist.
- Nothing else: no new document or rule is indexed.

#### D3 — `corral.el` Commentary and requires

**What changes.**
- `require` the three new files.
- Commentary: one short paragraph on reviewing comments (add on a region or line, ownership by directory, assignments, send fills the prompt and never submits), naming `corral-comments-map` and that corral binds no key itself.
- Replace the dangling `README.md` reference (no such file exists) with `examples/setup-corral.el.example`.

#### D4 — `examples/setup-corral.el.example`

**What changes.**
- Replaced by the content of [design/interfaces/setup-corral.el.example](design/interfaces/setup-corral.el.example): install and `corral--sync-upgrade`, `(require 'corral)`, `(corral-comments-mode 1)`, `corral-configure` (variants and the four keys), the vterm exceptions, `corral-reload-from-source`, with next to no prose.
- The `corral--sync-upgrade` fix is already applied to the current file (done); the replacement keeps it.
- The user copies the file and adds their own variants; corral never reads or writes it.

#### D5 — `examples/setup-corral-devel.el.example`

**What changes.**
- `corral--sync-upgrade`: the same `package-desc-dir` fix (done).
