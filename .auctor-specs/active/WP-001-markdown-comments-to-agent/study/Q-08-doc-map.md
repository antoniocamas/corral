# Q-08 — Doc map

Searched: `docs/*.md`, `AGENTS.md`, `corral.el`, `corral-core.el`, `examples/`, rule `adding-a-harness.md`. Nothing is untrue yet; each entry becomes incomplete if a markdown-comment file and commands are added. *grounded*

- `docs/architecture.md`, per-file bullet list: add a bullet for the new file; the `corral-core.el` bullet on `corral-session-mode` if its help text changes.
- `AGENTS.md`, Project Profile / Repository Structure: "9 files at repo root" and "roughly 700–900 lines" go stale.
- `AGENTS.md`, System Documents / Rules indexes: only if a new doc or rule is created.
- `corral.el`, Commentary and `require` list: describes only sessions and the panel; `Package-Requires` must declare any markdown-mode dependency.
- `corral-core.el`, `corral-session-mode` docstring: its KEYS and CONCEPTS sections cover session and panel keymaps only, so `C-h m` would omit the feature.
- `examples/setup-corral.el.example`: new keys and where to enable the mode.
- README: `corral.el` refers to `README.md` but none exists in the repo (existing dangling reference).
- `docs/deployment.md`, `docs/inspiration.md`: no change.
