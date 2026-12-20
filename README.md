# corral

A side panel inside Emacs that tracks your coding-agent sessions (Claude Code,
Kiro, Antigravity) running in `vterm` buffers, color-coded by state:

| State     | Face                    | Meaning                       |
|-----------|-------------------------|-------------------------------|
| `working` | `corral-state-working`  | agent is busy                 |
| `blocked` | `corral-state-blocked`  | waiting for your input/approval |
| `idle`    | `corral-state-idle`     | done, prompt is free          |
| `disconnected` | `corral-state-disconnected` | remote session whose ssh link dropped; reattaching |

Run several agents, glance at the panel, jump to the one that needs you.

Detection works by reading the terminal screen of each `vterm` buffer; corral
never wraps or replaces your agent. Inspired by [herdr](https://herdr.dev), but
lives inside Emacs.

## Requirements

- Emacs 29.1+
- [`vterm`](https://github.com/akermu/emacs-libvterm) (needs a working
  build: cmake, libtool, libvterm)
- The agent CLI you want to use on your `PATH`: `claude`, `kiro-cli`, or `agy`
- For a remote session (see [Remote sessions](#remote-sessions)): the agent
  CLI on the host's `PATH` as `ssh -t host 'cmd'` sees it, and the
  persistence tool (tmux by default) installed on the host

## Install

Emacs 29+ with `package-vc`:

```elisp
(package-vc-install "https://github.com/antoniocamas/corral")
(require 'corral)
```

Or with `use-package` (Emacs 30+):

```elisp
(use-package corral
  :vc (:url "https://github.com/antoniocamas/corral")
  :config
  (global-set-key (kbd "C-c p") #'corral-show-panel)
  (global-set-key (kbd "C-c l") corral-launch-map)
  (global-set-key (kbd "C-c C-SPC") #'corral-switch-to-attention))
```

A fuller config (auto-update on startup, key setup) is in
[`examples/setup-corral.el.example`](examples/setup-corral.el.example).

## Quickstart

1. `M-x corral-launch-claude` (or `corral-launch-kiro`, `corral-launch-antigravity`,
   or `M-x corral-launch` to pick from a list).
2. Answer the prompts: directory to start in, session name suffix.
   A `vterm` opens running the agent. A TRAMP directory such as
   `/ssh:host:/path` runs the agent on that host (see
   [Remote sessions](#remote-sessions)).
3. The panel opens automatically (`corral-auto-show-panel`); `M-x corral-show-panel` toggles it. Each session is
   listed with its state and elapsed time.
4. When an agent turns `blocked`, `M-x corral-switch-to-attention` jumps to it.

Already have an agent running in a `vterm`? `M-x corral-adopt-buffer` starts
tracking it. After reloading corral, `M-x corral-recover-sessions` re-registers
the sessions still running. After restarting Emacs, it also offers to reopen
the remote sessions that were open when Emacs closed; local sessions end with
Emacs.

## Keybindings

corral binds nothing globally; you choose. Suggested:

```elisp
(global-set-key (kbd "C-c p")     #'corral-show-panel)
(global-set-key (kbd "C-c l")     corral-launch-map)
(global-set-key (kbd "C-c C-SPC") #'corral-switch-to-attention)
(global-set-key (kbd "C-c c")     corral-comments-map)

;; so vterm doesn't swallow them:
(with-eval-after-load 'vterm
  (dolist (key '("C-c C-SPC" "C-c l" "C-c p"))
    (add-to-list 'vterm-keymap-exceptions key)))
```

`C-c C-SPC` is also active inside tracked sessions by default.

**Launch map** (`corral-launch-map`): `l` pick any variant; one letter per
harness for its default launcher (e.g. `c` Claude, `k` Kiro, `a` Antigravity).

**Panel buffer:**

| Key   | Command                  |
|-------|--------------------------|
| `RET` | switch to session at point |
| `r`   | rename session           |
| `g`   | refresh                  |

## Launch variants

Add your own launch commands (flags, wrapper scripts) per harness:

```elisp
(corral-harness-add-variant 'claude "yolo" "claude --dangerously-skip-permissions")
```

This creates `M-x corral-launch-claude-yolo` and adds it to `corral-launch`.

## Remote sessions

Answer a launch command's directory prompt with a TRAMP name, such as
`/ssh:host:/home/me/proj`, to run the agent on that host. corral types
`ssh -t host 'cd /home/me/proj && <command>'` into a local `vterm`, and the
buffer name and panel label end in `@host`. The variant's command runs
unchanged on every host; register a separate variant for a host that needs a
different command.

corral stores no connection data. Put the user, port, keys and jump hosts in
`~/.ssh/config`. corral refuses a TRAMP name with a port or with several hops.

### Persistence tool

A persistence tool keeps the agent running on the host when the link drops or
Emacs closes, so corral can reattach to it. Without one, the agent ends with
the link.

- `corral-remote-hosts` holds one entry per host, keyed by the host as written
  in the TRAMP name. An exact key wins; otherwise the first key that, read as a
  regexp, matches the whole host. `:persist` names a tool or holds an inline
  plist of the same shape as a tool.
- `corral-default-persist` is the tool for a host with no entry: `"tmux"`.
- `corral-persist-tools` defines each tool by four shell templates run on the
  host: `:launch` starts the agent inside it, `:attach` reattaches, `:exists`
  exits 0 while the session runs and 1 once it is gone, and `:kill` ends it.
  `%n` is the session's name in the tool and `%c` the agent command as one
  shell word. To add a tool, add an entry with all four.

```elisp
(setq corral-remote-hosts
      '(("build-box" :persist "tmux")
        ("scratch-.*" :persist "none")))
```

Shipped tools:

- `tmux` runs its own server (`tmux -L corral`) with no config file, so your
  own tmux setup is untouched. The prefix key, status bar and mouse are off, so
  no tmux key reaches the agent and nothing of tmux shows. The agent's terminal
  title is passed through and focus events are on, which detection needs. It
  works from tmux 2.7. Install tmux on the host from its package manager.
- `none` is plain ssh: nothing survives a dropped link. corral does not
  remember these sessions and never reattaches them.

The launch line is the only ssh you see. Everything else corral runs on a host
is a background `ssh -o BatchMode=yes -o ConnectTimeout=10` call: one check
after launch, one per reattach attempt, one when you recover a session and one
when you kill a buffer. Between those, corral only reads the local process
table, so it adds no ssh call per scrape tick.

### Restart and kill

corral remembers each open remote session on a host with a persistence tool in
`corral-remote-sessions-file`. After an Emacs restart, `M-x
corral-recover-sessions` lists them; the one you pick is checked on its host
and reopened in a new buffer. An unreachable host keeps the session listed; a
session that has ended is reported and dropped.

`C-x k` on a remote session's buffer ends the agent on its host and forgets it.
Closing Emacs does not.

### Links that drop

When the ssh link drops, the session shows `disconnected` and corral reattaches
it in the same buffer, retrying in the background at the intervals in
`corral-reattach-intervals`. Emacs stays usable meanwhile, and a session whose
agent ended reads `idle`.

- Set `ServerAliveInterval` (for example 15) and `ServerAliveCountMax` (3) for
  your hosts in `~/.ssh/config`, or ssh may take minutes to notice a dead link.
  corral adds no option to the ssh it types.
- Background checks and reattach need key authentication (an agent or an
  unencrypted key). A host that asks for a password works for launching, where
  the prompt shows in the buffer, but is never reattached by itself: kill the
  buffer and launch again.

## Review comments

Annotate files in any buffer and send the notes to the agent working there.

```elisp
(corral-comments-mode 1)
```

With the map bound (above, `C-c c`):

| Key         | Command                         |
|-------------|---------------------------------|
| `C-c c a`   | add comment on region / line    |
| `C-c c e` / `d` | edit / delete               |
| `C-c c n` / `p` | next / previous             |
| `C-c c l`   | list comments                   |
| `C-c c r`   | re-anchor a stale comment       |
| `C-c c S`   | next stale comment              |
| `C-c c s`   | send pending comments to session |
| `C-c c o` / `O` | assign owner session / list assignments |

- A file's owner is the session on the same machine whose directory contains
  it; otherwise you assign one (`o`). The same machine means the same user and
  host in the TRAMP name, whatever the method (`/ssh:` or `/sshx:`).
- You can assign a remote file to a local session; its message then tells the
  agent how to read the file over ssh.
- You cannot send a local file to a remote session, nor a file to a session on
  another host: the assign prompt leaves such sessions out, and corral refuses
  when no other session can read the file.
- A message names each file relative to the session's directory, or by its
  path on the session's machine.
- Sending **only fills the agent's prompt** — it never submits. Read it, then
  press `RET` yourself.
- Comments are in-memory only; the file is never modified.

## Customization

`M-x customize-group RET corral`. Main options:

- `corral-attention-order` — priority for `corral-switch-to-attention`
  (default `(blocked idle working)`).
- `corral-auto-show-panel` — open the panel when launching a session.
- `corral-panel-visible-marker` — gutter marker for sessions on screen.
- `corral-comments-bubble` — marker before a comment (set to plain text if the
  emoji doesn't render).
- `corral-remote-hosts`, `corral-default-persist`, `corral-persist-tools` —
  the persistence tool per host (see [Remote sessions](#remote-sessions)).
- `corral-remote-sessions-file` — where open remote sessions are remembered.
- `corral-reattach-intervals` — seconds between reattach attempts after a link
  drops; the last repeats (default `(2 5 10 30 60)`).
- Faces: `corral-state-working`, `corral-state-blocked`, `corral-state-idle`,
  `corral-state-disconnected`, `corral-panel-focused`.

## Troubleshooting

- **State never changes / stays `unknown`**: the agent's screen format may have
  changed with a CLI update; detection is screen-scraping. Open an issue with
  the agent version.
- **`No harness registered for ...`**: stale compiled files after an update.
  Restart Emacs, or recompile (`M-x byte-recompile-directory` on the install
  dir).
- **Keys do nothing inside a session**: add them to `vterm-keymap-exceptions`
  (see above).
- **A remote session stays `idle` right after launch**: its buffer shows ssh's
  or the remote shell's own error, such as an unknown host or `command not
  found`.
- **TRAMP hangs on a host whose login shell is tcsh**: set
  `tramp-shell-prompt-pattern` to match that shell's prompt.
- `M-x corral-version` shows the installed version.

## Contributing

See [`AGENTS.md`](AGENTS.md) and [`docs/`](docs/) for architecture and
development workflow.

## License

GPL-3.0-or-later. See [`LICENSE`](LICENSE).
