# Vision — WP-001-markdown-comments-to-agent

## 1. Problem Statement

Most of the user's activity is reviewing markdown files produced by agents. Giving feedback means copying passages by hand into the agent's prompt; commenting directly on the markdown, in Emacs, would be far more comfortable.

## 2. Key Stakeholder or User Needs

The Emacs user reviewing agent output needs to annotate a markdown buffer and send those comments to the right agent session without leaving the buffer. Review works like a code review: add comments along the way in one or several files, see where they are, edit or delete them, and only when done send them all. The pivotal question: when a comment is made on a markdown file, how does corral know which vterm session receives it? The answer to this is the keystone of the work package.

## 3. Scope

In: markdown files viewed raw (main target), and source code of any language, which is required: it must work with ANY language. Rendered markdown is wanted too, but deferred. Other file formats follow the same rule: any file you can edit.
Out: two-way sync (agent replies back into the buffer); persisting comments across sessions.

## 4. Quality Ranges

Each comment is visibly marked at its place in the buffer. Comments can be edited and deleted before sending. Comments from several files are gathered and sent in one go. They reach the intended session intact and never the wrong one.

## 5. Constraints

Must work in Emacs and as part of corral; corral may grow if needed. Must not run Claude/Kiro in Emacs's native agent mode.

## 6. Assumptions and Dependencies

- `vterm-send-string` via emacsclient reaches the agent's vterm buffer — `verified` (PoC). Alternatives may be explored.
