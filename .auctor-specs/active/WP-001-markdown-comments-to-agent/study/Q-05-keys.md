# Q-05 — Key bindings

Searched: installed `markdown-mode` (20260301.139) and `vterm` (20251119.1653) maps via `emacs -Q --batch`; `corral*.el` and `examples/` keymaps; PRT-01 `prototype.el`; rule `emacs-lisp.md`. All *grounded* unless marked.

- gfm-mode map = markdown-mode map plus the backquote key.
- markdown-mode uses `C-c C-<letter>` heavily: `C-n/p/f/b/u` outline, `C-d` markdown-do, `C-o` follow, `C-l` insert link, `C-k`, `C-j`, `C-]`; prefixes `C-c C-a` (links), `C-c C-s` (insert), `C-c C-t` (headers), `C-c C-x` (toggles), `C-c C-c` (export/preview).
- vterm-mode forwards nearly all keys to the terminal; binds `C-c C-t/p/n/r/l`. `C-c C-SPC` and `C-c M-s` unbound.
- corral: `corral-session-mode-map` binds `C-c C-SPC` (switch-to-attention) and `C-c C-o` (show-panel); `corral-panel-mode-map` g, r, RET; `corral-launch-map` from registered harnesses; the example setup binds `C-c C-SPC`, `C-c l`.

PRT-01 collisions in markdown/gfm-mode: `C-c C-a` (replaces link prefix), `C-c C-d`, `C-c C-n`, `C-c C-l`; `C-c C-s` bound to nil hides the insert map. Free: `C-c C-e`, `C-c M-s`.

Free families: `C-c M-<letter>` (unbound in markdown-mode and vterm), `C-c C-SPC` (already corral's). Cleanest: one key to a dedicated prefix map, like `corral-launch-map`, single letters inside. Rule `emacs-lisp.md` forbids `C-c <letter>` and F5–F9. `C-c M-c` checked in batch: unbound in markdown-mode, gfm-mode and vterm-mode (and `C-c C-SPC` also unbound there).

Consequence: PRT-01's bindings cannot be reused; the feature needs a prefix map on a key outside markdown-mode's `C-c C-<letter>` space.
