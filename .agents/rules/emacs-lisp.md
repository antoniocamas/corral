CODENAME: DC-EMACS-LISP-531

# Emacs Lisp coding standards

Applies to every `*.el`, tests included.

- **Comments: almost never.** Add one only when the code cannot say it,
  at most two lines. No block, banner or narrative comments.
- File skeleton: `lexical-binding: t` header, `;;; Commentary:` /
  `;;; Code:`, `(provide 'x)`, `;;; x ends here`.
- Names: public `corral-…`, private `corral--…`. Never define an
  unprefixed symbol.
- Docstring on every public defun, defvar and defcustom: first line a
  full sentence, args in CAPS, symbols as `foo'. Two spaces after a
  period.
- Tunables are `defcustom` with `:type` and `:group 'corral`;
  buffer-local state is `defvar-local`.
- Never bind reserved keys (`C-c <letter>`, `F5`–`F9`).
- `;;;###autoload` only on user entry points.
- `cl-lib` only, never `cl`. `require` everything you use.
- No side effects at load time beyond definitions.
- `user-error` for user mistakes, `error` for bugs.
- Spaces, no tabs; aim for 80 columns.
- Tests: `ert-deftest` named `<file>-test-<behavior>`.

## Related Skills

- **`corral-lint`** — when editing any `*.el` file
- **`corral-compile`** — when editing any `*.el` file
