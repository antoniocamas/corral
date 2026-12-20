# Binding collisions (Q-12)

Searched all `.el`, `.md` and `.example` files for binding forms, the generator in `corral-harness.el`, the author's `~/.emacs.d` (read-only, `C-c` bindings) and vterm's defaults. Nothing was run.

Corral's bindings: `corral-launch-map` (`l` chooser plus one generated letter per harness, currently `a`, `c`, `k` by computation); `corral-comments-map` (`a e d n p l r S`, plus `s` from `corral-send.el` and `o`/`O` from `corral-owner.el`); `corral-session-mode-map` (`C-c C-SPC`); `corral-panel-mode-map` (`g r RET`); the owner-assignments and comments-list maps. Suggested globals in README: `C-c p`, `C-c l`, `C-c C-SPC`, `C-c c`.

Findings that bind the design:
- `corral--rebuild-launch-map` clears the map on every harness or variant registration, so a key added by `define-key` elsewhere is erased. A new launch-map key must be added inside the rebuild and its letter put in `taken`, or `corral--launch-key-for` can hand it to a future harness.
- The generator only assigns lowercase letters. Capitals, digits and punctuation are never auto-assigned, so a capital (`H`, `R`) cannot collide with a future harness and matches the `S` and `O` style in `corral-comments-map`. Lowercase `h`, `r`, `s` are free today but could be taken by a harness name.
- Anything under `C-c l` is already covered by the vterm exception for `C-c l`. A new global key would need its own `vterm-keymap-exceptions` entry or be unreachable inside a session.
- The author's `C-c k` is a prefix for their Kiro config and `C-c g` is taken; `C-c h`, `C-c r`, `C-c s` are unbound in the author's config but are user-reserved letters. Do not add a new global key; the package binds nothing globally by convention.
- An alternative to a second set of keys is a host-picking command that applies to the next launch, so the existing harness keys work remotely. That is a design choice, not settled.

Unknown: the author's non-`C-c` global bindings, `another setup file of the author that launches ssh in vterm (not read in full), the panel's parent keymap, whether `C-c l` and `C-c p` need the vterm exceptions.
