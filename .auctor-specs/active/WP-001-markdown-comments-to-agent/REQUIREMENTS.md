# Requirements — WP-001-markdown-comments-to-agent

## Use Case Audit

Component: comments feature of corral. Variants (Q-04): claude, kiro, antigravity; raw markdown buffers (main target), source code of any language (very important), any other file-visiting buffer. Not covered, by design: rendered markdown (Q-09), reply sync, persistence across Emacs sessions, send to all sessions.

Ownership rules decided by the author: a file belongs to the deepest live session whose directory contains it; sessions tied in one folder own nothing under it until the reviewer assigns; assignments are per file or folder (also outside any session's directory), remembered, editable, and end when their session closes. A send always goes to one session: all pending comments of the files it owns.

### Need-to-use-case check

Needs are those of `VISION.md` §2 and §4.

| Need | Meaning | Use cases |
|------|---------|-----------|
| N1 | annotate a markdown buffer and send without leaving it | UC-001-01, UC-001-14 |
| N2 | review like a code review, one or several files | UC-001-01, UC-001-02 |
| N3 | see where each comment is | UC-001-02 |
| N4 | edit and delete before sending | UC-001-03, UC-001-04, UC-001-15 |
| N5 | send all comments in one go | UC-001-11, UC-001-12 |
| N6 | keystone: which vterm session receives them | UC-001-06 to UC-001-11, UC-001-16 |
| N7 | each comment visibly marked at its place | UC-001-02, UC-001-05, UC-001-15 |
| N8 | reach the intended session intact, never the wrong one | UC-001-07, UC-001-08, UC-001-11, UC-001-12, UC-001-13 |

No row is empty.

## Use Cases

Diagram: `requirements/diagrams/use-cases.puml`. Mockups: `requirements/examples/mockups.md`.

Actor in all use cases below: the reviewer, an Emacs user in a raw markdown buffer.

### UC-001-01 — Add a comment on a region or line

Goal: annotate a passage while reading, without leaving the buffer. Rests on Q-06, Q-05. Graduation: `test`.

Grounding:
- Overlays survive clean in-place edits but collapse silently when the anchored text is rewritten — `verified — document` (Q-06 table).
- `C-c M-c` is unbound in markdown-mode, gfm-mode and vterm-mode, so a prefix map can live there — `verified — document` (Q-05).
- Comments do not survive `kill-buffer` — `author decision`.

#### UC-001-01-S1 — Comment on a selected region

Given a `markdown-mode` buffer visiting `plan.md` with no comments and the region covering "retry three times" on line 12
When the reviewer invokes the add-comment command and enters "why three?"
Then the region is marked with the visible number 1, the comment text shows inline at that place, and the region stays unmodified in the file.

#### UC-001-01-S2 — Comment on the current line

Given a `gfm-mode` buffer visiting `plan.md` with no active region and point on line 12
When the reviewer invokes the add-comment command and enters "split this step"
Then line 12 is marked with the visible number 1 and the comment text shows inline.

#### UC-001-01-S3 — Numbering is global across files

Given `plan.md` holding comments 1 and 2 and `notes.md` open with none
When the reviewer adds a comment in `notes.md`
Then it is numbered 3.

#### UC-001-01-S4 — Empty comment is not created

Given a `markdown-mode` buffer with no comments
When the reviewer invokes the add-comment command and enters an empty text
Then no comment is created and the buffer shows no marker.

#### UC-001-01-S5 — Any file buffer (outline)

Given a <mode> buffer visiting <file> (examples only; the requirement is every mode) with no comments
When the reviewer invokes the add-comment command on line 3 and enters "unclear"
Then the comment is created exactly as in a markdown buffer, marked and shown inline, with the file text unchanged.

| mode | file |
|------|------|
| `markdown-mode` | `plan.md` |
| `text-mode` | `notes.txt` |
| `python-mode` | `scheduler.py` |
| `emacs-lisp-mode` | `corral.el` |
| `c-mode` | `main.c` |
| `json-mode` | `config.json` |

#### UC-001-01-S9 — A language nobody anticipated

Given a buffer visiting `rules.xyz` in a major mode defined by the reviewer's own config, unknown to corral
When the reviewer invokes the add-comment command and enters "check this"
Then the comment is created exactly as in a markdown buffer.

#### UC-001-01-S7 — Buffer is not a file editing buffer (outline)

Given a <buffer> that does not visit a file
When the reviewer invokes the add-comment command
Then no comment is created and the reviewer is told comments need a file buffer.

| buffer |
|--------|
| `*scratch*` |
| `*shell*` (shell-mode) |
| a vterm buffer running claude |
| a magit status buffer |
| a dired buffer |

#### UC-001-01-S6 — Comments may overlap or share a line

Given `plan.md` with comment 1 on line 6 and the region "retry predicate" inside line 6
When the reviewer adds a comment "which predicate?" on that region
Then it is numbered 2, both comments stay visible, and the number of comments is not limited.

Non-behavioural: **MUST work in ANY language and ANY major mode**: no list of supported modes or languages, no per-language code or setup; the S5 table is illustrative, never exhaustive. Markdown buffers (`markdown-mode`, `gfm-mode`) are the main target and source code is equally important; the commands exist only in buffers visiting a file, never in shells, vterm, magit, dired or other special buffers. Read-only buffers: nothing is enforced either way. Comments never modify the file or buffer text. The feature is part of corral, not a standalone package.

### UC-001-02 — See, list and jump between comments across files

Goal: know where every pending comment is, in this file and others. Rests on Q-06. Graduation: `test`.

#### UC-001-02-S1 — Markers stay visible

Given `plan.md` with 3 comments at lines 4, 12 and 30
When the reviewer scrolls through the buffer
Then each comment shows its number and inline text at its own place.

#### UC-001-02-S2 — List across files

Given 2 comments in `plan.md` and 1 in `notes.md`, both buffers open
When the reviewer invokes the list-comments command
Then a list shows 3 rows, each with number, file, line and the start of the comment text, in numbering order.

#### UC-001-02-S3 — Jump from the list

Given the list of S2 is shown
When the reviewer selects the row of comment 3
Then `notes.md` is displayed with point on comment 3.

#### UC-001-02-S4 — Next and previous in a buffer

Given `plan.md` with comments at lines 4, 12 and 30 and point on line 5
When the reviewer invokes next-comment
Then point moves to the comment at line 12; previous-comment from there returns to line 4.

#### UC-001-02-S5 — Next at the last comment

Given point after the last comment of `plan.md`
When the reviewer invokes next-comment
Then point stays and the reviewer is told there is no further comment.

#### UC-001-02-S6 — Killed buffer drops its comments

Given 2 comments in `plan.md` and 1 in `notes.md`
When the reviewer kills the `plan.md` buffer
Then the list shows only the `notes.md` comment.

Non-behavioural: the list is gathered from live buffers only; there is no store outside them (no persistence, per VISION scope).

### UC-001-03 — Edit a comment

Goal: correct a comment before sending. Graduation: `test`.

#### UC-001-03-S1 — Edit the comment at point

Given `plan.md` with comment 2 reading "why three?" and point inside its marked region
When the reviewer invokes the edit-comment command and changes the text to "why three, not five?"
Then comment 2 shows the new text inline, keeps number 2 and its place.

#### UC-001-03-S2 — Edit starts from the current text

Given comment 2 reading "why three?"
When the reviewer invokes the edit-comment command
Then the minibuffer is pre-filled with "why three?".

#### UC-001-03-S3 — Point is not on a comment

Given `plan.md` with point on a line carrying no comment
When the reviewer invokes the edit-comment command
Then nothing changes and the reviewer is told there is no comment at point.

#### UC-001-03-S4 — Confirming an empty text deletes the comment

Given comment 2 reading "why three?"
When the reviewer invokes the edit-comment command and confirms an empty text
Then comment 2 is removed, as by UC-001-04. Only the latest text is ever kept; no earlier version exists.

### UC-001-04 — Delete a comment

Goal: drop a comment that no longer applies before sending. Rests on the author decision that comments are ephemeral. Graduation: `test`.

#### UC-001-04-S1 — Delete the comment at point

Given `plan.md` with comments 1, 2 and 3 and point inside comment 2's marked region
When the reviewer invokes the delete-comment command
Then comment 2's marker, region and inline note disappear and the file text is unchanged.

#### UC-001-04-S2 — Numbers close the gap

Given `plan.md` with comments 1, 2 and 3 and comment 2 deleted
When the reviewer looks at the buffer and the list
Then the former comment 3 is numbered 2 everywhere, and the next comment added is numbered 3.

#### UC-001-04-S3 — Point is not on a comment

Given `plan.md` with point on a line carrying no comment
When the reviewer invokes the delete-comment command
Then nothing changes and the reviewer is told there is no comment at point.

#### UC-001-04-S4 — Delete the last comment

Given `plan.md` holding only comment 1
When the reviewer invokes the delete-comment command at it
Then the buffer shows no marker, the list is empty, and a send has nothing to send.

#### UC-001-04-S5 — Delete is final

Given comment 2 was just deleted
When the reviewer looks for it
Then it cannot be restored; the reviewer adds a new comment instead (ephemeral comments, no history).

Non-behavioural: edit with an empty text is the same deletion (UC-001-03-S4).

### UC-001-05 — Comments follow the text after an agent rewrite

Goal: keep each comment on the passage it was made on while the agent edits the file. Rests on Q-06. Graduation: `test`.

Grounding: an insert before an anchored passage shifts the overlay correctly; an edit inside it, or a rewrite, collapses it silently — `verified — document` (Q-06 table). A stored quote plus line hint finds a unique passage at its new line, picks the nearest of duplicates, and reports an orphan when the text is gone — `verified — document` (Q-06).

#### UC-001-05-S1 — Text added above

Given `plan.md` with comment 1 on "retry three times" and the agent inserts 4 lines at the top of the file
When the file changes on disk and the buffer picks up the change
Then comment 1 is on "retry three times" at its new line, with the same number and text.

#### UC-001-05-S2 — Passage moved

Given comment 1 on "retry three times" and the agent moves that paragraph 20 lines down
When the file changes on disk and the buffer picks up the change
Then comment 1 is on the passage at its new place.

#### UC-001-05-S3 — Passage appears twice

Given comment 1 on "retry three times" at line 12 and the agent leaves two copies, at lines 5 and 40
When the file changes on disk and the buffer picks up the change
Then comment 1 is on the copy nearest line 12, that is line 5 or 40 whichever is closer.

#### UC-001-05-S4 — The passage was rewritten away (orphan)

Given comment 1 on "retry three times" and the agent rewrites the paragraph so the passage no longer exists
When the file changes on disk and the buffer picks up the change
Then comment 1 is kept, flagged stale at its old line with its text, and shown as stale in the buffer and in the list. It is left out of any send and stays pending until re-anchored or deleted.

#### UC-001-05-S5 — Unrelated edit

Given comment 1 and the agent edits only a different section
When the file changes on disk and the buffer picks up the change
Then comment 1 is unchanged.

Mockup M6 (stale display) comes with the mockups.

### UC-001-15 — Re-anchor a stale comment

Goal: move a comment whose passage was rewritten onto the passage that replaced it, keeping its number and text, with no line number or text to remember or type. Rests on Q-06 and the author decision on stale comments (kept, not sent). Graduation: `test`.

Ease requirement: the reviewer is never asked to type or recall a line number or the old text. The stale comment shows its old quote, and the reviewer only points at the new place.

#### UC-001-15-S1 — Re-anchor onto highlighted text

Given `plan.md` with stale comment 1 reading "why three?", and the reviewer has highlighted "retry up to five times" (the highlighted text is the selection, as when adding a comment)
When the reviewer invokes the re-anchor command on comment 1
Then comment 1 is attached to that text, no longer stale, keeping number 1 and its text.

#### UC-001-15-S2 — Re-anchor onto the current line

Given stale comment 1 and nothing highlighted, with the cursor on line 14
When the reviewer invokes the re-anchor command on comment 1
Then comment 1 is attached to line 14 and no longer stale.

#### UC-001-15-S3 — Pick which stale comment

Given 2 stale comments, 1 and 4, in `plan.md`
When the reviewer invokes the re-anchor command
Then the reviewer is shown the stale comments with number, old quoted text and comment, and picks one from the list instead of typing anything.

#### UC-001-15-S4 — No stale comment

Given `plan.md` with no stale comment
When the reviewer invokes the re-anchor command
Then nothing changes and the reviewer is told there is no stale comment.

#### UC-001-15-S5 — Go to a stale comment

Given 2 stale comments in `plan.md`, and the reviewer elsewhere in the file
When the reviewer invokes next-stale-comment
Then point moves to the stale comment's old place and its old quote is shown, so the reviewer can look for the new text from there.

Non-behavioural: a stale comment is listed and shown with its old quote. How the re-anchor interaction is arranged (one command, mouse, a guided step) is design; the ease requirement above binds it.

### UC-001-06 — A file's comments go by default to the deepest session whose directory contains it

Goal: comments reach the right agent with no setup. Rests on Q-01 and an author decision on ownership at the initial time. Graduation: `test`. Checkpoint-worthy.

Grounding:
- A session's directory is where it runs; it agreed with the process's real directory for 5 of 5 live sessions, once symlinks are resolved on both sides (the file and the session directory) — `verified — document` (Q-01, "Checked later").
- A session's directory is fixed: the harness opens in a place and stays tied to it — `author decision`. Two live sessions can share one directory (`trading`, `trading2`) — `verified — document` (Q-01).

#### UC-001-06-S1 — The deepest session wins

Given a session A running in `~` and a session B running in `~/trading`
When the reviewer sends the comments of `~/trading/plan.md`
Then the file belongs to B and its comments go to B only.

#### UC-001-06-S2 — Another file falls to the shallower session

Given the same sessions A in `~` and B in `~/trading`
When the reviewer sends the comments of `~/notes/todo.md`
Then the file belongs to A and its comments go to A only.

#### UC-001-06-S3 — Several levels deep

Given a session A in `~`, a session B in `~/trading` and no session in `~/trading/docs`
When the reviewer sends the comments of `~/trading/docs/adr/ADR-4.md`
Then the file belongs to B, the deepest session whose directory contains it.

#### UC-001-06-S4 — Symlinked path

Given a session B running in `~/trading/agentic-resources`, a symlink to `~/agenticAI/agentic-resources`, and `~/agenticAI/agentic-resources/rules.md` open through the real path
When the reviewer sends the comments of `rules.md`
Then the file belongs to B, whichever of the two paths was used to open it or to start B.

#### UC-001-06-S5 — File under no session's directory

Given a session A in `~/trading` and `/tmp/review/draft.md` open
When the reviewer sends the comments of `draft.md`
Then the file has no owner and nothing is sent to A.

#### UC-001-06-S6 — The session set changes after the comment was made

Given a comment made on `~/trading/plan.md` while only session A in `~` was live, and session B then started in `~/trading`
When the reviewer sends the comments of `plan.md`
Then the file belongs to B, and its comments go to B, not A.

Non-behavioural: ownership is computed from the sessions live at send time; nothing about it is stored. Explicit choices by the reviewer are a separate use case and override this default.

### UC-001-07 — Several sessions in one folder: nobody owns until configured

Goal: never guess between sessions that are equally close. Rests on Q-01 and an author decision. Graduation: `test`. Checkpoint-worthy.

#### UC-001-07-S1 — Two sessions, one folder

Given sessions `trading` and `trading2`, both running in `~/trading`, and no choice made
When the reviewer sends the comments of `~/trading/plan.md`
Then the file has no owner and nothing is sent.

#### UC-001-07-S2 — A deeper single session still wins

Given sessions `trading` and `trading2` in `~/trading` and a session C in `~/trading/docs`
When the reviewer sends the comments of `~/trading/docs/adr/ADR-4.md`
Then the file belongs to C.

#### UC-001-07-S3 — The tie does not fall to a shallower session

Given sessions `trading` and `trading2` in `~/trading` and a session A in `~`
When the reviewer sends the comments of `~/trading/plan.md`
Then the file has no owner (the tie at `~/trading` holds), and A receives nothing.

#### UC-001-07-S4 — The tie ends

Given sessions `trading` and `trading2` in `~/trading`, and `trading2` is closed
When the reviewer sends the comments of `~/trading/plan.md`
Then the file belongs to `trading`.

#### UC-001-07-S5 — Ties by folder, not by name

Given sessions `trading` and `trading2` in `~/trading` and a session A in `~`
When the reviewer sends the comments of `~/notes/todo.md`
Then the file belongs to A, since the tie in `~/trading` does not contain it.

Non-behavioural: "same folder" means the same real location once symlinks are resolved (Q-01).

### UC-001-08 — Assign a file or a whole folder to a session

Goal: say once which session receives the comments of a file, or of everything under a folder (typically one auctor work package folder to one session), and never be asked again. Rests on Q-01 and author decisions. Graduation: `test`. Checkpoint-worthy.

Grounding: the candidates are live sessions only; the picker pattern exists (`corral-switch-to-attention`, state shown beside each name) — `verified — document` (Q-01).

#### UC-001-08-S1 — Offered when a send finds no owner

Given sessions `trading` and `trading2` both in `~/trading` and comments pending on `~/trading/wp-012/plan.md`
When the reviewer starts a send for the file
Then the reviewer is offered the levels at which to assign: `plan.md`, `~/trading/wp-012`, `~/trading`, `~`, and then the live sessions to choose from, each with its state.

#### UC-001-08-S2 — Assign a whole folder

Given the offer of S1
When the reviewer picks the level `~/trading/wp-012` and the session `trading2`
Then every file under `~/trading/wp-012` belongs to `trading2`, and the send of S1 proceeds to `trading2`.

#### UC-001-08-S3 — Assign one file only

Given the offer of S1
When the reviewer picks the level `plan.md` and the session `trading`
Then only `plan.md` belongs to `trading`; `~/trading/wp-012/design.md` is still unowned.

#### UC-001-08-S4 — Remembered: never asked again

Given `~/trading/wp-012` assigned to `trading2` and comments pending on `~/trading/wp-012/design.md`, a file not seen before
When the reviewer sends them
Then they go to `trading2` with no question asked.

#### UC-001-08-S5 — The most specific path wins

Given `~/trading` assigned to `trading`, `~/trading/wp-012` assigned to `trading2`, and `~/trading/wp-012/notes.md` assigned to `trading`
When the reviewer sends the comments of `~/trading/wp-012/plan.md`, then of `~/trading/wp-012/notes.md`, then of `~/trading/wp-013/plan.md`
Then they go to `trading2`, `trading` and `trading`, in that order.

#### UC-001-08-S6 — An assignment beats the default

Given a session A in `~`, a session B in `~/trading`, and `~/trading/wp-012` assigned to A
When the reviewer sends the comments of `~/trading/wp-012/plan.md`
Then they go to A, although B is the deeper session.

#### UC-001-08-S7 — A folder outside every session's directory

Given sessions in `~/trading` only, and comments on `/tmp/review/draft.md`
When the reviewer starts a send for the file
Then the offer lists `draft.md`, `/tmp/review`, `/tmp`, `/` and every live session, and the choice is remembered like any other.

#### UC-001-08-S8 — Assign ahead of a send

Given a buffer visiting `~/trading/wp-012/plan.md` with no comment yet
When the reviewer invokes the assign command, picks the level `~/trading/wp-012` and the session `trading2`
Then the assignment is stored and no send takes place.

#### UC-001-08-S9 — Offer abandoned

Given the offer of S1
When the reviewer cancels without choosing
Then nothing is sent, nothing is stored and the comments stay pending.

Non-behavioural: the offer lists live sessions only; no assignment names a session that is not live.

### UC-001-09 — Change or remove an assignment

Goal: correct a choice at any time without closing any session. Rests on an author decision. Graduation: `test`.

#### UC-001-09-S1 — Review the assignments

Given `~/trading/wp-012` assigned to `trading2` and `~/trading/docs/ADR-4.md` assigned to `trading`
When the reviewer invokes the list-assignments command
Then 2 rows are shown, each with the path, its session and whether the path is a file or a folder.

#### UC-001-09-S2 — Change the session of an assignment

Given `~/trading/wp-012` assigned to `trading2` and a third live session `trading3`
When the reviewer changes that assignment to `trading3`
Then every file under `~/trading/wp-012` belongs to `trading3`; no session was closed.

#### UC-001-09-S3 — Remove an assignment

Given `~/trading/wp-012` assigned to `trading2`
When the reviewer removes that assignment
Then the files under it return to the default ownership of UC-001-06 and 07, and no session was closed.

#### UC-001-09-S4 — Pending comments follow the new owner

Given 3 comments pending on `~/trading/wp-012/plan.md` and the folder assigned to `trading2`
When the reviewer changes the assignment to `trading3` and then sends
Then the 3 comments go to `trading3`.

#### UC-001-09-S5 — No assignments

Given no assignment exists
When the reviewer invokes the list-assignments command
Then the reviewer is told there are none.

### UC-001-10 — A session closes: its assignments end

Goal: never keep sending to a session that is gone, and never lose a comment because of it. Rests on Q-01 and an author decision. Graduation: `test`. Checkpoint-worthy.

Grounding: a session is dropped from the registry when its buffer is killed — `verified — document` (Q-01).

#### UC-001-10-S1 — Its assignments end

Given `~/trading/wp-012` assigned to `trading2`, a session in `~/trading` and `trading2` live
When `trading2` is closed
Then the assignment no longer exists and the files under `~/trading/wp-012` belong to the session in `~/trading` by default.

#### UC-001-10-S2 — The files may end up with no owner

Given `/tmp/review` assigned to `trading2` and no session running in `/tmp`
When `trading2` is closed
Then the files under `/tmp/review` have no owner.

#### UC-001-10-S3 — Other assignments are untouched

Given `~/trading/wp-012` assigned to `trading2` and `~/trading/wp-013` assigned to `trading3`
When `trading2` is closed
Then `~/trading/wp-013` is still assigned to `trading3`.

#### UC-001-10-S4 — Pending comments are kept

Given 3 comments pending on `~/trading/wp-012/plan.md`, owned by `trading2` through an assignment
When `trading2` is closed
Then the 3 comments are still pending, and the next send of the file goes by the default ownership, or offers the choice of UC-001-08 if it has no owner.

#### UC-001-10-S5 — A new session does not inherit

Given `trading2` was closed and a new session with the same name is started in `~/trading`
When the reviewer sends the comments of `~/trading/wp-012/plan.md`
Then the new session has no assignment and the files are owned by default.

#### UC-001-10-S6 — The list forgets it

Given `~/trading/wp-012` assigned to `trading2`
When `trading2` is closed and the reviewer lists the assignments
Then the assignment is not listed.

### UC-001-16 — The session of the file at hand is offered first

Goal: from a file, reach its agent session in one step. Rests on Q-01 and UC-001-06 to 09. Extends today's `C-c C-SPC` (switch to a corral session buffer, offered in attention order). Graduation: `test`.

#### UC-001-16-S1 — Owned file: its session first

Given `plan.md` open, owned by `trading` (idle), and sessions `trading2` (blocked) and `auctor` (working), which today would be offered in the order blocked, working, idle
When the reviewer presses `C-c C-SPC` in the `plan.md` buffer
Then the first session offered is `trading`, followed by the others in today's order.

#### UC-001-16-S2 — Owner by assignment

Given `~/trading/wp-012` assigned to `trading2` and `plan.md` under it open
When the reviewer presses `C-c C-SPC` in the `plan.md` buffer
Then the first session offered is `trading2`.

#### UC-001-16-S3 — File with no owner

Given `draft.md` open with no owner
When the reviewer presses `C-c C-SPC` in the `draft.md` buffer
Then the sessions are offered in today's order.

#### UC-001-16-S4 — Tied folder

Given `plan.md` open in a folder with two sessions and no assignment
When the reviewer presses `C-c C-SPC` in the `plan.md` buffer
Then the sessions are offered in today's order, since nobody owns the file.

#### UC-001-16-S5 — Not a file buffer

Given a `*shell*` buffer
When the reviewer presses `C-c C-SPC`
Then the sessions are offered in today's order.

#### UC-001-16-S6 — Accepting the first one

Given S1
When the reviewer accepts the first offer
Then `trading`'s buffer is displayed, as today's command does for any session.

Non-behavioural: the set of sessions offered and the commands outside a file buffer do not change; only the order changes, and only the first place.

### UC-001-11 — Send one session's pending comments to that session only

Goal: hand the agent every comment meant for it in one go, and nothing meant for another agent. Rests on Q-01, Q-02-04 and PRT-01 (send format). Graduation: `test`. Checkpoint-worthy.

Grounding: the comments are plain text with file, line and quoted passage, so the message does not depend on the language or mode of the file (UC-001-01 MUST) — `author decision`. How the text enters the prompt, and what never happens to it, is UC-001-12.

#### UC-001-11-S1 — All the files of one session, in one message

Given session `trading` owning `plan.md` (comments 1 and 2) and `design.md` (comment 3), all pending
When the reviewer sends from the `plan.md` buffer
Then one message for `trading` carries comments 1, 2 and 3, in numbering order.

#### UC-001-11-S2 — Other sessions' files are not sent

Given `trading` owning `plan.md` (comment 1) and `auctor` owning `spec.md` (comment 2), all pending
When the reviewer sends from the `plan.md` buffer
Then the message for `trading` carries comment 1 only, and comment 2 stays pending.

#### UC-001-11-S3 — Unowned files are not sent

Given `trading` owning `plan.md` (comment 1) and `draft.md` with no owner (comment 2), all pending
When the reviewer sends from the `plan.md` buffer
Then the message carries comment 1 only, and comment 2 stays pending.

#### UC-001-11-S4 — What each comment carries

Given session `trading` running in `~/trading` and comment 1 "why three?" on the passage "retry three times before giving up" at line 12 of `~/trading/wp-012/plan.md`
When the reviewer sends from that buffer
Then the message holds, for comment 1: the path `wp-012/plan.md` relative to the session's directory, the line 12, the text "why three?" and the start of the passage, "retry three times be…", at most 20 characters, with a mark where it was cut. A passage of 20 characters or fewer is sent whole, with no mark; a longer one is never sent whole.

#### UC-001-11-S11 — A short passage is sent whole

Given comment 2 "rename" on the passage "retry count" (11 characters) at line 8 of `plan.md`
When the reviewer sends from that buffer
Then the quote is "retry count", with no cut mark.

#### UC-001-11-S5 — A comment on several lines

Given a comment "extract this" on lines 20 to 23 of `scheduler.py`
When the reviewer sends from that buffer
Then the message gives the line range 20-23 and the first 20 characters of the first line of the passage.

#### UC-001-11-S6 — Source code start quoted verbatim

Given a comment on a passage of `main.c` starting with `#include "a>b`
When the reviewer sends from that buffer
Then the quoted start reaches the message character for character; nothing in it is interpreted or altered. The one exception: control characters other than newline and tab are replaced by U+FFFD, so a passage cannot send terminal escape sequences — `author decision`.

#### UC-001-11-S7 — Stale comments are left out

Given `plan.md` owned by `trading` with comment 1 current and comment 2 stale
When the reviewer sends from the `plan.md` buffer
Then the message carries comment 1 only, and comment 2 stays pending.

#### UC-001-11-S8 — Nothing to send

Given `trading` owning `plan.md` and no pending comment on any file it owns
When the reviewer sends from the `plan.md` buffer
Then nothing is sent and the reviewer is told there are no pending comments for `trading`.

#### UC-001-11-S9 — Send from a buffer that is not a file

Given a `*scratch*` buffer, and pending comments owned by `trading` and by `auctor`
When the reviewer invokes the send command
Then the reviewer picks one session from those that have pending comments, and the message is for that session only.

#### UC-001-11-S10 — Never to all sessions at once

Given pending comments owned by `trading` and by `auctor`
When the reviewer invokes the send command
Then exactly one session receives a message; the other's comments stay pending, and there is no command that sends to every session.

Non-behavioural: the message format is an interface, with its example in Interface Examples (to be written with the final sections). The path is relative to the session's directory; where the file lies outside it, the full absolute path is used — `author decision`.

### UC-001-12 — The send fills the prompt and never submits

Goal: put the comments in the agent's prompt for the reviewer to read and submit themselves; count them as delivered only once they are there. Rests on Q-02-04, Q-10, Q-11, Q-12, Q-13, Q-15 and author decisions. Graduation: `test`.

Grounding (all `verified — document`, n=1 each, in the author's throwaway sessions):
- A fill over the placeholder replaces it, in claude, kiro and antigravity (Q-10, Q-12, Q-13).
- A multi-line fill sent as a paste stays one multi-line draft and is not submitted, in all three (Q-10, Q-12, Q-13).
- A fill while the session is working lands in the box as a draft, is not submitted and survives the end of the turn (Q-03 completion, Q-12, Q-13).
- Submitting is a separate key the feature never sends (Q-15).

#### UC-001-12-S1 — The message lands in an empty prompt (outline)

Given an idle <harness> session with an empty prompt box showing <empty state> and 2 pending comments for it
When the reviewer sends from a file it owns
Then the prompt box holds the whole message, as one multi-line draft, and nothing was submitted.

| harness | empty state |
|---------|-------------|
| claude | the placeholder `Try "how do I log an error?"` |
| claude | a grey suggestion (`commit it`) |
| kiro | the placeholder `ask a question or describe a task` |
| antigravity | the bare `> ` |

#### UC-001-12-S2 — Never submitted

Given an idle session and pending comments
When the reviewer sends
Then the session starts no turn: its state stays idle and no input has been confirmed; submitting is left to the reviewer.

#### UC-001-12-S3 — Cleared only on landing

Given 3 pending comments for `trading` and a send whose message is seen in `trading`'s prompt
When the send completes
Then the 3 comments are removed from their buffers and no longer listed, and the comments of other sessions are untouched.

#### UC-001-12-S4 — Not landed: comments stay

Given 3 pending comments for `trading` and a send during which `trading`'s buffer is killed, so the message never appears in a prompt
When the send ends
Then the 3 comments are still pending and the reviewer is told the send did not land.

#### UC-001-12-S5 — A send while the session is working

Given session `trading` in the working state and 2 pending comments for it
When the reviewer sends
Then the message lands in the prompt as a draft, the running turn is not interrupted, nothing is submitted, and the comments are cleared.

#### UC-001-12-S6 — The draft survives the turn

Given the send of S5 and the turn then ends
When the reviewer looks at the prompt
Then the message is still there, unsent.

#### UC-001-12-S7 — The reviewer stays in the file

Given a successful send from `plan.md`
When the send completes
Then the reviewer is still in the `plan.md` buffer, told in the echo area how many comments were filled into which session; no window changes. Reaching the session is `C-c C-SPC` (UC-001-16) — `author decision`.

Non-behavioural: landing is established by reading what the session's screen shows, not by assuming the keystrokes arrived (`author decision`; design decides how). "Cleared" in S3 means removed from their buffers and from the list (`author decision`). The feature sends no submit key under any condition (Q-15).

### UC-001-13 — Refuse an unsafe send

Goal: never lose comments nor disturb the agent. Rests on Q-03, Q-11, Q-14 and author decisions. Graduation: `test`.

Grounding: a fill while a permission dialog is open produced no visible change and might answer the dialog — `verified — document`, n=1 (Q-14). A typed draft in the prompt is appended to by a fill, so mixing is possible — `verified — document` (Q-10, Q-12, Q-13).

#### UC-001-13-S1 — The prompt holds a draft (outline)

Given a <harness> session whose prompt box holds the reviewer's draft "fix the" and 2 pending comments for it
When the reviewer sends
Then nothing is typed into the session, the draft is unchanged, the 2 comments stay pending and the reviewer is told to submit or clear the draft first.

| harness |
|---------|
| claude |
| kiro |
| antigravity |

#### UC-001-13-S2 — The session is blocked on a question

Given a session showing a permission dialog and 2 pending comments for it
When the reviewer sends
Then nothing is typed, the 2 comments stay pending and the reviewer is told to retry once the session is idle.

#### UC-001-13-S3 — The session is gone

Given 2 pending comments owned by `trading` through an assignment, and `trading`'s buffer killed a moment before the send
When the reviewer sends
Then nothing is sent, the 2 comments stay pending and the reviewer is told the session is gone.

#### UC-001-13-S4 — The check is made at the moment of sending

Given a session that became blocked 1 second ago, after the last periodic refresh of its state
When the reviewer sends
Then the send is refused as in S2.

#### UC-001-13-S5 — A suggestion or placeholder is not a draft

Given a claude session whose box shows a grey suggestion the reviewer did not type
When the reviewer sends
Then the send is not refused (see UC-001-12-S1).

#### UC-001-13-S6 — No live session to send to

Given pending comments and no live session
When the reviewer sends
Then nothing is sent, the comments stay pending and the reviewer is told there is no session.

#### UC-001-13-S7 — Session state unknown

Given a session whose state corral cannot tell (state `unknown`, as right after a reload), an empty prompt and 2 pending comments for it
When the reviewer sends
Then the send is not refused on account of the state; the draft and landing checks of UC-001-12 and S1 still apply — `author decision`.

Non-behavioural: a refusal types nothing, changes no comment and leaves the session as it was. A stale comment never causes a refusal (UC-001-05). Closed and absent sessions are refused with the comments kept (S3, S6) — `author decision`.

### UC-001-14 — Find the feature in Emacs help

Goal: discover and recall the comment commands without leaving Emacs. Rests on Q-08 (doc map). Need N1. Artifact: source code docstrings and documentation. Graduation: `test` for S1 to S3, `document` for the rest.

#### UC-001-14-S1 — Describe a command

Given Emacs with corral loaded
When the reviewer asks for the help of any comment command (`describe-function`)
Then the help states what it does, what it needs (a file buffer, a session) and what it never does (submit).

#### UC-001-14-S2 — Describe its key

Given a file buffer where comments are available
When the reviewer asks what one of the comment keys does (`describe-key`)
Then the answer names the command, with its help.

#### UC-001-14-S3 — Find them by searching

Given Emacs with corral loaded
When the reviewer searches the commands for "corral comment" (`apropos-command`)
Then every comment command is listed with a one-line summary.

#### UC-001-14-S4 — The buffer's help lists them

Given a file buffer where comments are available
When the reviewer opens the help of the buffer's modes (`describe-mode`)
Then the comment commands and their keys are listed.

Description (document): `examples/setup-corral.el.example` holds the recommended setup (install, the key bindings with their vterm exceptions, comments mode) for the user to copy and edit; corral's own Commentary and the project documentation name the feature, its commands and keys, the ownership rules (default, assignments, ties) and the never-submit rule. The Emacs Help Impact section below lists what must change.

~~UC-001-17~~ (write the recommended setup file by a command) — retracted by the author during design, before implementation; replaced by the example config file (`examples/setup-corral.el.example`), which the user copies and edits, described under UC-001-14's document description. No scenario carries over.

## Interface Examples

- [Send message](requirements/examples/send-message.md) — what one send puts in the prompt, worked by hand (`not yet run`).
- [Mockups](requirements/examples/mockups.md) — M1 to M6, display only.

No other interface changes: the commands and keys are new names (listed in Emacs Help Impact); `C-c C-SPC` keeps its meaning and changes only its first offered session (UC-001-16).

## File Locations

As settled by the design (`DESIGN_PLAN.md`, Impacted Units):

| Kind | Path | Count |
|------|------|-------|
| New source | `corral-comments.el`, `corral-owner.el`, `corral-send.el` | 3 |
| Changed source | `corral.el`, `corral-core.el`, `corral-harness.el`, `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el`, `corral-vterm.el` | 7 |
| New tests | `test/corral-comments-tests.el`, `test/corral-owner-tests.el`, `test/corral-send-tests.el` | 3 |
| Changed tests | `test/corral-core-tests.el`, `test/corral-harness-tests.el` and the harness test files | 3 to 5 |
| Docs | `docs/architecture.md`, `AGENTS.md`, corral Commentary in `corral.el`; `examples/setup-corral.el.example` and `examples/setup-corral-devel.el.example` updated | 5 |
| Spec | `emacs-specs/active/WP-001-markdown-comments-to-agent/requirements/**` | 2 examples, 1 diagram |

## Success Criteria

| Use cases | Check that fails if unmet |
|-----------|---------------------------|
| UC-001-01 to 04 | ERT on a temp file buffer per mode of the S5 table plus an unknown mode: add, edit, delete, renumber; buffer text and file never change; special buffers refuse |
| UC-001-05, 15 | ERT editing the file under the buffer: shifted, moved, duplicated, orphaned, unrelated; re-anchor clears stale |
| UC-001-06 to 10 | ERT on the ownership function with fake session sets (nesting, tie, symlink, outside, assignment precedence, session close) |
| UC-001-16 | ERT on the candidate order from a file buffer and from a non-file buffer |
| UC-001-11 | ERT on the message built from fixed comments: grouping, quote cut at 20, verbatim `#include "a>b`, stale and unowned left out |
| UC-001-12, 13 | ERT with a fake terminal for refusals and clearing only on landing; one run per harness (claude, kiro, antigravity) in a throwaway daemon against a real throwaway session, per `.agents/rules/live-session-safety.md` and never into a live session |
| UC-001-14 | ERT: docstrings, `apropos-command`, `describe-key` and `describe-mode` output name the commands; Commentary and architecture read by the author |

## Constraints

Copied from `VISION.md` and the project:

- Must work in Emacs and as part of corral; corral may grow if needed.
- Must not run Claude/Kiro in Emacs's native agent mode.
- Must work for ANY language and ANY major mode, markdown and source code alike; rendered markdown and other formats are deferred.
- Out of scope: two-way sync, persistence of comments across sessions or Emacs restarts.
- Detection stays screen-scraping, separate from launch (harness/variant split); no hooks installed.
- Never run against the author's live Emacs session or into a live agent buffer without the author present (`AGENTS.md`, `.agents/rules/live-session-safety.md`).

## Emacs Help Impact

New commands, each with a docstring stating what it does, what it needs and that it never submits: add, edit, delete, re-anchor, next, previous, next-stale, list comments, assign, list assignments, send. `describe-key` names them; `apropos-command` "corral comment" lists every one. `describe-mode` in a file buffer must list them and their keys (`corral-comments-mode`, or its prefix map under `C-c M-c`, `verified — document` Q-05 as unbound). `corral-session-mode`'s help and corral's Commentary must mention the feature, the ownership rules and the never-submit rule. `corral-switch-to-attention`'s docstring must state the new first-place rule. These stay accurate as the commands change.
