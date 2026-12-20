CODENAME: SD-ARCHITECTURE-631

# Architecture

Per-file responsibilities. Flat `.el` files at repo root, organized by
filename prefix, not subdirectories: MELPA's default file-globbing
and `load-path` not recursing both argue against a `harnesses/`-style
subdirectory. Package name == file name == `provide` symbol, per file.

- `corral.el` — entry point: package headers, requires everything.
- `corral-core.el` — session registry (`corral--sessions`), state
  model (working/blocked/idle, plus `disconnected` for a remote session
  whose link dropped, with its face `corral-state-disconnected`),
  `corral-session-change-hook` (the
  panel and other observers hook in here instead of being called
  directly, so this file stays independent of any UI).
  `corral-recover-sessions` reconstructs a session from a still-live
  process's stashed identity properties after something (e.g.
  `corral-reload-from-source`) has wiped `corral--sessions` and every
  buffer-local variable out from under an otherwise-untouched vterm
  buffer -- see the "Reload vs. persistence" note below. Called
  interactively, it then runs `corral-recover-interactive-hook`, the
  only point where recovery may prompt; from Lisp it never does.
  Public readers for other files: `corral-live-sessions`,
  `corral-session-get` and `corral-session-directory`, with
  `corral-session-directory-of` for a session plist. A remote
  session's directory is stored at registration, as `:directory`,
  because its buffer's own directory is local; a local session's is
  computed at call time and never stored. A remote session also
  carries `:host`, `:user`, `:persist` (its host's persistence tool as
  configured) and `:persist-name` (that tool's name for it), passed as
  the REMOTE argument of `corral--register`; a local session has none
  of these keys. `corral--real-name` is the one rule for a
  file's real name: `file-truename` for a local file, a lexical
  expansion for a remote one, so no comparison opens a connection.
  Also `corral-switch-to-attention`, ordering candidates
  (`corral-attention-candidates`) by attention (`corral-attention-order`),
  with the session named by `corral-attention-preferred-function`
  (set by `corral-owner.el` to the file's owner) offered first. Plain `completing-read` on purpose,
  keeping this file UI-agnostic like the rest of core. Lives here, not
  the panel: it reads only the registry and switches in place with
  `pop-to-buffer-same-window`, needing no panel window open.
  `corral-session-mode` is a buffer-local minor mode auto-enabled in
  every tracked session buffer (`corral--register`) and the panel
  (`corral-panel-mode`); its purpose is `C-h m` discoverability -- it
  carries corral's help docstring and a small keymap so `describe-mode`
  in a corral buffer documents the tool and its keys in context. Its
  binding of `corral-switch-to-attention` is for that in-context help;
  the from-anywhere invocation stays a separate global binding, since a
  buffer-local map is not active in the unrelated buffer you jump from.
- `corral-panel.el` — hand-rendered side panel (deliberately not
  `tabulated-list-mode`, which forces a header row and fixed-width
  columns that don't fit a narrow, discreet window): two compact lines
  per session, the abbreviated label on the first (given the full
  width so a long one never crowds it) and the colored state with the
  elapsed time on the second. A left-gutter marker
  (`corral-panel-visible-marker`) and
  a focused-label face (`corral-panel-focused`) flag visible and
  selected-window sessions. Because window changes (split, switch,
  select) never run `corral-session-change-hook`, the refresh is also
  driven off `window-configuration-change-hook` and
  `window-selection-change-functions` so those markers stay live; the
  refresh is panel-only and touches no window configuration, so there
  is no feedback loop. A remote session's label ends in `@<host>`.
  `corral-show-panel`, `corral-rename-session`
  (new suffix: panel label, buffer name and stashed process property;
  the host is kept), `corral-switch-to-session`.
- `corral-vterm.el` — vterm glue: `corral--vterm-spawn`,
  `corral--vterm-send-command`, `corral--buffer-tail` (character-budget
  tail extraction for screen-scraping harnesses). Also records the
  terminal title a program sets (OSC 0/2) in the buffer-local
  `corral-vterm-title`, via advice on `vterm--set-title` -- vterm
  otherwise discards it. Also the fill primitive `corral--vterm-fill`
  (one bracketed paste, no return, no Escape: the only way text enters
  a prompt, so a fill can never submit) and `corral--vterm-cursor-offset`
  (the terminal cursor's offset inside the tail).
- `corral-harness.el` — the `corral-harness` struct, the variant table
  (`corral-harness-add-variant`), `corral--do-launch`,
  `corral--project-root-name`. `corral--do-launch` branches once on
  `corral-remote-target`: a remote directory spawns the vterm in a
  local `~/` and types the ssh line, skipping `project-current`; a local
  one is unchanged. Both end in `corral--spawn-session` (spawn,
  register, type, show the panel), which `corral-persist.el` also calls
  to reopen a session. `corral-adopt-buffer` asks
  `corral-adopt-remote-function` for the remembered identity of a
  buffer named `@host`, and registers nothing without one. Buffer names are
  `*<harness>[-<variant>]-<suffix>[@<host>]*`
  (`corral--session-buffer-name`); `corral--split-host` takes the host
  back off before `corral--infer-session-info` reads the rest. The
  struct also has optional `prompt-state` and `paste-placeholder`
  slots (detection of an empty or
  drafted prompt; nil by default). Also the launch entry points
  `corral-launch` (a completion dispatcher over every variant) and
  `corral-launch-map` (a prefix keymap), whose keys are generated from
  the registered harnesses rather than hardcoded -- rebuilt by
  `corral-harness-add-variant` so a harness added later gets a key with
  nothing to edit, consistent with corral's discover-harnesses-
  dynamically approach elsewhere.
- `corral-claude.el` — the Claude Code harness (scrape strategy):
  `corral-claude--classify`, written from screens captured off a real
  Claude Code and cross-checked against herdr's `claude.toml`, plus the
  default `claude` launch variant. corral installs no hooks and never
  touches `~/.claude/settings.json` -- see `docs/inspiration.md` and
  the "no hooks" note in `.agents/rules/harness-design.md`. Its
  strongest working signal is not on screen but the terminal title
  (`◐`/`◑`/braille glyph = turn running, `✳` = idle): current Claude
  Code drops "esc to interrupt" and scrolls the spinner away mid-turn.
  Also `corral-claude--prompt-state` (empty or draft, read from the last
  `❯` line and the cursor offset, since a placeholder and a typed draft
  look alike) and `corral-claude--paste-placeholder`.
- `corral-scrape.el` — generic scrape-strategy plumbing: a single shared
  timer (`corral-scrape--tick`) that scans every tracked session whose
  harness has `:strategy 'scrape`, started/stopped purely by observing
  `corral-session-change-hook` rather than explicit calls from
  `corral--do-launch` or a kill-buffer hook. Also
  `corral-scrape-bottom-non-empty-lines`, the region helper every
  classifier uses to look only at the live bottom of the screen. The
  tick also binds `corral-scrape-title` to the buffer's
  `corral-vterm-title` around each classifier call, so a classifier
  can use the title without its `(tail -> state)` signature changing.
  `corral-scrape-state-now` classifies one session's live screen on
  demand (the tick uses the same code), so a caller never trusts the
  stored `:state`, which is as old as the last tick.
  `corral-scrape-before-tick-hook` runs at the start of each tick, so an
  observer can change a session's state before it is classified; the
  tick skips a `disconnected` session, whose screen is a bare local
  shell until it is reattached.
- `corral-antigravity.el` — the Antigravity harness (scrape strategy,
  `agy` has no hook system): `corral-antigravity--classify`,
  ported from a real captured PoC (see
  `../emacs-herd/antigravity-plan.md`) and pinned to one `agy` version
  -- must be re-verified against a live session before being trusted
  further, per `.agents/rules/harness-design.md`'s evidence-based-
  detection principle. Also `corral-antigravity--prompt-state` (the last
  `>` line of the bottom lines; text after it is a draft) and
  `corral-antigravity--paste-placeholder`.
- `corral-kiro.el` — the Kiro CLI harness (scrape strategy). Kiro
  CLI (`kiro-cli`) does have agent-lifecycle hooks, but they only fire
  for a named agent config file (not the built-in default a plain
  `kiro-cli chat` runs) and none of its triggers maps to
  blocked-on-permission, so this uses screen-scraping like
  antigravity: `corral-kiro--classify`, ported from herdr's
  `kiro.toml` manifest. Same caveat as antigravity -- the rules were
  captured by herdr, not corral, and must be re-verified against a
  live `kiro-cli` before being trusted further. Deliberately omits
  kiro.toml's OSC-title/progress working rules: those match terminal
  escape sequences, not rendered buffer text, and corral's scrape
  strategy only ever sees the buffer tail. Also `corral-kiro--prompt-state`
  (the last `›` line of the bottom lines; its placeholder text means
  empty, any other text a draft) and `corral-kiro--paste-placeholder`.
  Current Kiro also sets a terminal title (`◐ kiro: …` while busy); the
  classifier does not need it.
- `corral-remote.el` — remote sessions, with no state and no I/O:
  `corral-remote-target` parses a TRAMP directory lexically (refusing
  several hops, a port and non-ssh methods), `corral-remote-quote` is
  the one quoting rule for a POSIX or tcsh remote shell, and
  `corral-remote-command` / `corral-remote-attach-command` build the
  typed ssh lines. Also the persistence-tool registry
  (`corral-persist-tools`, four templates per tool) and per-host
  settings (`corral-remote-hosts`, `corral-default-persist`), resolved
  by `corral-remote-persist-for`, and `corral-remote-new-name` for a
  session's name inside the tool.
- `corral-persist.el` — keeps remote sessions on a persisting host
  alive. It remembers them in `corral-remote-sessions-file`, synced on
  `corral-session-change-hook` and written only when the text changes;
  offers them on `corral-recover-interactive-hook` after a restart; ends
  one on its host from the buffer's `kill-buffer-hook`; and answers
  `corral-adopt-remote-function`. On `corral-scrape-before-tick-hook`,
  the link watch reads each such session's shell children in `/proc`:
  ssh gone means `disconnected`, then background `:exists` checks with
  backoff (`corral-reattach-intervals`) and a reattach typed into the
  same buffer. Every host call goes through `corral-persist-run-function`
  (async ssh with BatchMode), so nothing blocks Emacs and tests replace
  it. Core and harness never require this file. Also on
  `corral-session-change-hook`, `corral-persist--resolve-home` runs one
  background `cd <dir> && pwd` for a remote session registered at a `~`
  directory and stores the absolute answer as its `:directory`; on
  failure the `~` stays.
- `corral-comments.el` — review comments over any file-visiting buffer:
  the comment store (in memory, overlays, global numbering), note and
  fringe rendering, add/edit/delete/next/previous/list commands,
  anchoring after a file changes on disk (stale and re-anchor),
  `corral-comments-mode` and the prefix map `corral-comments-map`. It
  knows nothing about sessions.
- `corral-owner.el` — which session owns a file: `corral-owner-default`
  (deepest live session on the file's machine whose real directory
  contains it, compared on local names; sessions tied in one folder own
  nothing; directories, names and the machine rule come from core's
  `corral-session-directory-of`, `corral--real-name` and
  `corral--same-machine-p`: same user and host, any TRAMP method),
  assignments
  of a file or folder to a session (`corral-owner-of-file`,
  `corral-owner-ensure`, `corral-comment-assign-owner`,
  `corral-comment-list-assignments`),
  pruned on `corral-session-change-hook` when a session closes. The
  assign prompt (`corral-owner--read-session` with a path) offers only
  sessions that can read the path (`corral-owner--can-read-p`: its own
  machine, or a local session for a remote file) and refuses with the
  reason when none can. Binds
  `o` and `O` in `corral-comments-map`. Assignments are in memory only.
  A remote session launched at `~` cannot own a file by default until
  `corral-persist.el` resolves that directory.
- `corral-send.el` — the only code that types into a session's prompt.
  `corral-send--deliver` refuses when the session is gone, disconnected,
  blocked (read
  fresh with `corral-scrape-state-now`), or its prompt holds a draft or
  is not visible (the harness's `prompt-state`); otherwise it fills the
  prompt with `corral--vterm-fill` and never submits. It then waits
  (`corral-send--await-landing`, polling the screen for 20 seconds) until
  the message shows, in full or as the harness's collapsed-paste
  placeholder (`paste-placeholder`), judged by `corral-send--landed-p`.
  `corral-comment-send` (key `s` in `corral-comments-map`) is the user
  command: it picks the session (the file's owner, asked for when there
  is none, or from a non-file buffer one of the sessions with pending
  comments), builds one message from that session's pending comments
  only (`corral-send--message`: path from `corral-send--entry-path`,
  line or range, text, the first 20 characters of the passage), hands it
  to `corral-send--deliver` once, and removes those comments only when
  it returned. Control characters in the text are replaced, never sent.
  `corral-send--entry-path` gives the path relative to the session
  directory, else the path on the session's machine (the local name,
  never a TRAMP name, for a remote session); for a remote file sent to
  a local session it gives an `ssh -o BatchMode=yes … 'cat …'`
  instruction, quoted with `corral-remote-quote`. No entry opens a
  connection.
- `test/` — ERT tests, kept out of MELPA's default glob on purpose.
- `examples/setup-corral.el.example` — the short recommended setup the
  user copies and edits (install, launch variants, keys, comments mode),
  kept out of the installed package the same way `test/` is; corral
  never reads it. `setup-corral-devel.el.example` is the long variant
  with the rationale.

## Reload vs. persistence

`corral--sessions` is pure in-memory state, never written to disk.
For a local session, restarting Emacs loses it along with the actual
tracked process (vterm's child processes die with the Emacs process
itself, so there's nothing worth persisting across a real restart).
A remote session on a host with a persistence tool is the exception:
its agent outlives Emacs on the host, so `corral-persist.el` remembers
it in `corral-remote-sessions-file` and `corral-recover-sessions`
offers it in the next Emacs. Local sessions are never written there.

`corral-reload-from-source` (see the devel example above) is a
different case: it calls `unload-feature` on every `corral-*` symbol to
pick up uncommitted source changes mid-session, which leaves the vterm
buffers and their processes running untouched but wipes
`corral--sessions` *and* every buffer-local variable a reloaded file
defined -- verified directly, not assumed: a buffer-local variable's
per-buffer value does NOT survive its defining file being unloaded and
reloaded, even though the buffer itself is never touched. That rules
out recovering a session's identity from anything `defvar`/`defvar-local`
based, including the pane-id variable itself.

What does survive is a live process's own property list -- entirely
outside any file's `load-history`, so `unload-feature` has no way to
touch it. `corral--register` therefore also stashes
pane-id/harness/variant/suffix as process properties (`process-put`),
together with a remote session's host, user, directory, persistence
tool and that tool's session name,
and `corral-recover-sessions` walks `(process-list)` afterward to
re-`corral--register` any live one whose properties aren't yet back in
`corral--sessions`. Recovered sessions start at state `unknown` -- only
identity survives, not last-known state -- and resync from there via
each harness's own detection strategy (next scrape
tick once `corral-scrape--sync-timer` notices the reconstructed
session and restarts the shared timer).

Review comments and file-to-session assignments are in memory only,
like `corral--sessions`: they are lost with
`corral-reload-from-source` and on restart, and
`corral-recover-sessions` restores sessions, not assignments.
