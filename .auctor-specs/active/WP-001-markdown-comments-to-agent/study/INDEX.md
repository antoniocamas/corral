# Study — WP-001-markdown-comments-to-agent

| Q | Question | Lens | Raised | Status | Closed | Signal | Answer |
|---|----------|------|--------|--------|--------|--------|--------|
| Q-01 | How does corral identify a session (buffer, cwd, pid, harness, state)? Which signals can link a markdown file to a session: file under the session's cwd, session that wrote the file, last-used session, or a user pick? | Reachability | WP | closed | WP | expected | Q-01-session-identity.md |
| Q-02 | What path takes text from an Emacs command into a session's prompt today (`corral-vterm`, the PoC's `vterm-send-string`)? Does it work in-process, or only through emacsclient? | Reachability | WP | closed | WP | expected | Q-02-04-send-path.md |
| Q-03 | How does the Claude prompt treat multi-line input sent through `vterm-send-string` (newlines, bracketed paste, submit)? What happens when the session is `working` or `blocked` on a permission prompt? | Runtime | WP | closed | WP | surprising | Q-02-04-send-path.md |
| Q-04 | Which harnesses and variants does corral support (claude, kiro, antigravity)? How does each take pasted multi-line input? (variant inventory) | Variants | WP | closed | WP | expected | Q-02-04-send-path.md |
| Q-05 | Which keys do `markdown-mode`/`gfm-mode`, vterm and the global `C-c` map already bind? PRT-01 used `C-c C-a/e/d/n/l`. | Binding collisions | WP | closed | WP | surprising | Q-05-keys.md |
| Q-06 | What happens to overlays when the agent rewrites the file mid-review (auto-revert, `revert-buffer`), when the buffer is killed, or on save? Which anchoring approach survives? | Runtime | WP | closed | WP | surprising | Q-06-overlay-lifecycle.md |
| Q-07 | What do existing Emacs annotation and review packages offer beyond PRT-01 (persistence, anchoring, export formats)? Which matter here? | Reference completeness | WP | closed | WP | expected | Q-07-existing-packages.md |
| Q-08 | Which docs and help surfaces become untrue or incomplete (`docs/architecture.md`, `AGENTS.md`, `corral.el` Commentary, README, docstrings, `C-h m`)? (doc map) | Governing docs / Help documentation | WP | closed | WP | expected | Q-08-doc-map.md |
| Q-09 | Does the raw-buffer overlay design constrain the deferred rendered-markdown view (`markdown-view-mode`, shr/eww) or the "other formats" goal? | Blind spot | WP | closed | WP | expected | Q-09-rendered-and-other-formats.md |
| Q-10 | How does Claude's prefilled next-prompt suggestion affect filling a session's prompt (overwrite vs append, draft vs suggestion, multi-line)? | Runtime | WP | closed | WP | expected | Q-10-prefilled-prompt.md |
| Q-11 | Can a Claude suggestion be told apart from a typed draft without relying on theme colours (light and dark)? | Runtime / Blind spot | WP | closed | WP | surprising | Q-11-14-15-claude-live-tests.md |
| Q-12 | How does kiro take a fill (single line, over a draft, multi-line paste, hint text, while working)? | Variants | WP | closed | WP | expected | Q-02-04-send-path.md |
| Q-13 | How does antigravity (`agy`) take a fill (single line, over a draft, multi-line paste, hint text, while working)? | Variants | WP | closed | WP | expected | Q-02-04-send-path.md |
| Q-14 | What does a fill do when Claude is `blocked` on a permission dialog? | Runtime | WP | closed | WP | expected | Q-11-14-15-claude-live-tests.md |
| Q-15 | Does a raw embedded newline via plain `vterm-send-string` insert a newline or submit in Claude? | Runtime | WP | closed | WP | surprising | Q-11-14-15-claude-live-tests.md |
