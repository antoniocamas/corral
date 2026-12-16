## Interface Specification

auctor```
operation: extend
```
Commands and key bindings are corral's user interface; give them special attention. List every command added, changed or removed with its name, interactive form, binding and keymap, and show for each binding that it does not collide with an existing one (global, `C-c` prefix, vterm and other active modes) and respects the reserved-key rule in `.agents/rules/emacs-lisp.md`. Say how each appears in Emacs help (docstring, `C-h m`).
