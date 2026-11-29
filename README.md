# corral

A side panel inside Emacs that tracks your coding-agent sessions (Claude Code,
Kiro, Antigravity) running in `vterm` buffers, color-coded by state:

| State     | Face                    | Meaning                       |
|-----------|-------------------------|-------------------------------|
| `working` | `corral-state-working`  | agent is busy                 |
| `blocked` | `corral-state-blocked`  | waiting for your input/approval |
| `idle`    | `corral-state-idle`     | done, prompt is free          |

Run several agents, glance at the panel, jump to the one that needs you.

Detection works by reading the terminal screen of each `vterm` buffer; corral
never wraps or replaces your agent. Inspired by [herdr](https://herdr.dev), but
lives inside Emacs.

## Requirements

- Emacs 29.1+
- [`vterm`](https://github.com/akermu/emacs-libvterm) (needs a working
  build: cmake, libtool, libvterm)
- The agent CLI you want to use on your `PATH`: `claude`, `kiro-cli`, or `agy`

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
   A `vterm` opens running the agent.
3. The panel opens automatically (`corral-auto-show-panel`); `M-x corral-show-panel` toggles it. Each session is
   listed with its state and elapsed time.
4. When an agent turns `blocked`, `M-x corral-switch-to-attention` jumps to it.

Already have an agent running in a `vterm`? `M-x corral-adopt-buffer` starts
tracking it. After restarting Emacs or reloading corral, `M-x corral-recover-sessions`
re-attaches sessions that are still alive.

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

- A file's owner is the session whose directory contains it; otherwise you
  assign one (`o`).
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
- Faces: `corral-state-working`, `corral-state-blocked`, `corral-state-idle`,
  `corral-panel-focused`.

## Troubleshooting

- **State never changes / stays `unknown`**: the agent's screen format may have
  changed with a CLI update; detection is screen-scraping. Open an issue with
  the agent version.
- **`No harness registered for ...`**: stale compiled files after an update.
  Restart Emacs, or recompile (`M-x byte-recompile-directory` on the install
  dir).
- **Keys do nothing inside a session**: add them to `vterm-keymap-exceptions`
  (see above).
- `M-x corral-version` shows the installed version.

## Contributing

See [`AGENTS.md`](AGENTS.md) and [`docs/`](docs/) for architecture and
development workflow.

## License

GPL-3.0-or-later. See [`LICENSE`](LICENSE).
