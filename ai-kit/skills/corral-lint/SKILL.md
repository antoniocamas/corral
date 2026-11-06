---
name: corral-lint
description: Run corral's Elisp linters (checkdoc, package-lint) and fix what they report. Use for "lint", "checkdoc", "package-lint", "run the linters", "style check".
---

CODENAME: SKILL-CORRAL-LINT-203

Run from the repo root:

1. Run `emacs -Q --batch -l scripts/lint-bootstrap.el`.
2. Run `emacs -Q --batch -L . -l scripts/lint-check.el`.
3. If `lint-check: clean` is not shown, fix each `checkdoc:` and `package-lint:` line in the code. Do not silence a checker.
4. Re-run step 2. If a diagnostic persists after a fix, show it and ask; otherwise repeat step 3.
