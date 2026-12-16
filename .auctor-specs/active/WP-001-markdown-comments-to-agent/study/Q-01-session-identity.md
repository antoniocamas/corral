# Q-01 — Session identity and file-to-session linking

Searched: `docs/architecture.md`, `corral-core.el`, `corral-harness.el`, `corral-panel.el`, `corral-vterm.el`; grep of `corral-scrape.el` for pid/transcript/cwd. Not read in full: `corral-claude.el`, `corral-kiro.el`, `corral-antigravity.el`, `test/`.

## What a session is

- Key: pane-id string `corral-<emacs-pid>-<n>` (`corral--new-pane-id`). Registry `corral--sessions`: in-memory hash, never persisted (architecture "Reload vs. persistence"). *grounded*
- Record plist (`corral--register`): `:buffer :harness :variant :suffix :state :updated-at`. State: working / blocked / idle / unknown, driven by the scrape timer. *grounded*
- No cwd, pid or harness-transcript field. Directory survives only as the vterm buffer's `default-directory`; process via `get-buffer-process`. *grounded*
- No name field: label = abbrev + variant + `:suffix` (`corral--panel-label`); suffix defaults from `corral--project-root-name`. *grounded*
- corral installs no hooks and reads no harness files, so no harness session/transcript id. *grounded*
- `default-directory` of a vterm buffer may be stale after a shell `cd`. *inference*

## Linking signals (markdown file → session)

| Signal | Data in corral | Failure modes |
|---|---|---|
| File under session's cwd / project root | Partial: buffer's `default-directory`; `project-current` already used | Several sessions per root → ambiguous; worktrees differ from root; needs `file-truename`; TRAMP unknown; stale cwd |
| Output mentions the file | Only bounded tail (`corral--buffer-tail`, `corral-vterm-tail-chars`) | Scrolled/wrapped/relative paths; heavy if whole buffer *(inference)* |
| Last-used session | Not stored (`:updated-at` = last state change, not focus) | Needs a new focus hook; panel already watches `window-selection-change-functions` |
| Explicit pick | Yes: `corral--attention-candidates` (buffer-name . pane-id, attention order, live only) | Extra keystrokes only |

## API

- No public accessor; callers use private `corral--sessions`, `corral--attention-live-sessions`, `corral--attention-candidates`. *grounded*
- `corral-switch-to-attention` shows the picker pattern (completing-read with state annotation). *grounded*
- Dead sessions: registry entry removed on buffer kill (`corral--unregister-current-buffer`). *grounded*

## Consequence

Cwd/project-root match is the only automatic signal corral can compute today; it must fall back to an explicit pick when 0 or >1 sessions match. Auto "last-used" needs new state.

Unknown: vterm directory tracking on the author's setup; TRAMP behaviour in `corral--vterm-spawn`.

## Checked later (read-only, live Emacs)

- vterm `default-directory` vs the process's real cwd (`/proc/<pid>/cwd`) for 5 live sessions: 5/5 agree after `file-truename`. One session (auctor) differs textually, because its `default-directory` goes through a symlink (`trading/agentic-resources -> ../agenticAI/agentic-resources`), so `file-truename` on both sides is required, not optional. *grounded*
- Directory tracking therefore works on the author's setup for these sessions; no staleness seen. *grounded (5 sessions)*
- Two sessions share one cwd (`trading` and `trading2`): the ambiguous case happens in practice, so an explicit pick fallback is required. *grounded*
- TRAMP: no remote sessions among them; out of scope for this package unless the author uses it. *unknown, not applicable to current use*
