# Doc map (Q-11)

Searched README, AGENTS.md, `docs/`, `.agents/rules/`, `.el` headers and docstrings, `examples/`, `ai-kit/`. No text mentions TRAMP, ssh or remote sessions; every entry is untrue by omission or by an unstated local assumption. `defcustom` docs, `docs/deployment.md` and `docs/inspiration.md` produced nothing that becomes untrue.

Load-bearing:
- `docs/architecture.md`, `corral-core.el` entry and `corral-session-directory` docstring: "the session's real directory, never stored" becomes untrue for remote sessions.
- `docs/architecture.md`, `corral-owner.el` entry and the owner Commentary: ownership by directory prefix needs a host rule.
- `docs/architecture.md`, `corral-send.el` entry, `corral-send--relative-path`: how a remote path is sent.
- `docs/architecture.md`, `corral-vterm.el` entry and its Commentary: how the ssh command is built; where the environment goes.
- `docs/architecture.md`, "Reload vs. persistence": the stashed identity fields must include the host.
- `corral-harness.el`: `corral--do-launch`, `corral-launch` and `corral--project-root-name` docstrings; the buffer-name shape in `corral--session-buffer-name`; `corral-rename-session` in `corral-panel.el`.
- `.agents/rules/harness-design.md`: the variant-as-plain-command and no-env-slot bullets need a remote statement (is a variant host-neutral?); the detection-only rule still holds.
- `.agents/rules/live-session-safety.md`: needs a remote addendum. An ssh password, host-key or TRAMP prompt can wedge a single-threaded Emacs on network I/O; remote validation should use a throwaway daemon and localhost or a container as the remote (`inference`). The `corral-test` daemon-validation reference and script need a remote variant (not read in full).
- `.agents/rules/adding-a-harness.md`: add a "works over ssh" item.
- `README.md`: Requirements (the CLI on the remote's PATH), Quickstart (host step), Keybindings and Launch map, the vterm exceptions snippet, Review comments ("owner is the session whose directory contains it"), Customization, Troubleshooting.

One line each: `corral.el` Commentary; `corral-session-mode` docstring (QUICK START text; the launch map is generated into it); `corral-comments.el` and `corral-send.el` Commentary on relative paths; `corral-panel.el` label docs; `examples/*.example` (host list, new defcustoms; `corral-reload-from-source` probes with `file-exists-p` from a possibly remote `default-directory`); `AGENTS.md` profile (line count, file list if a new file is added); `docs/architecture.md` launch-map sentence; version in `corral.el`. Testing rules may need a note on testing TRAMP paths without a real host (`inference`).
