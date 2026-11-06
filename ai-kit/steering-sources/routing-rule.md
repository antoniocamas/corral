# Context Discovery Guide

**BEFORE ADDRESSING ANY TASK, FOLLOW THESE GUIDELINES.**

When you need to read or modify ANY file, you MUST first discover and read
relevant guidelines. This is the procedure you MUST use for every file involved
in a task.

If no specific file is being accessed (general question), do NOT trigger this rule.

---

## Discovery of rules — Walk (filesystem traversal)

Run this command from the workspace root for each file you are about to work on:

```bash
d=$(dirname <relative/path/to/file>); while true; do [[ -d "$d/.agents/rules" ]] && echo "$d/.agents/rules"; [[ "$d" == "." ]] && break; d=$(dirname "$d"); done
```

This walks the ancestor chain from the file's directory up to the workspace
root, printing every `.agents/rules/` folder it finds. Each folder contains
files with rules that might be relevant for your task.

Example: to modify `my-project/backend/src/handlers/auth.py`, check:
- `my-project/backend/src/handlers/.agents/rules/`
- `my-project/backend/src/.agents/rules/`
- `my-project/backend/.agents/rules/`
- `my-project/.agents/rules/`

## Discovery of AGENTS.md — Walk (filesystem traversal)

Run this command from the workspace root for each file you are about to work on:

```bash
d=$(dirname <relative/path/to/file>); while true; do [[ -f "$d/AGENTS.md" ]] && echo "$d/AGENTS.md"; [[ "$d" == "." ]] && break; d=$(dirname "$d"); done
```

This walks the ancestor chain from the file's directory up to the workspace
root, printing every `AGENTS.md` it finds. Read each one that exists, then
extract two things: the navigation mappings relevant to your task, and every
standing instruction or prohibition it states. Quote prohibitions verbatim — a
reworded prohibition is your wording, not the rule's.

Example: to modify `my-project/backend/src/handlers/auth.py`, check:
- `my-project/backend/src/handlers/AGENTS.md`
- `my-project/backend/src/AGENTS.md`
- `my-project/backend/AGENTS.md`
- `my-project/AGENTS.md` (root)

An `AGENTS.md` may contain a navigation section that maps task types to
relevant documents. Use any such mappings to discover additional files that
apply to your task (rules, system documents, etc.). Navigation sections
typically look like this example:

```markdown
## Navigation Guide
### Nested AGENTS.md
- `backend/src/handlers/AGENTS.md` — Read when working on request handlers

### System Docs
- `backend/doc/architecture.md` — Read when designing cross-component changes or understanding the architecture
- `backend/doc/api-overview.md` — Read when working on API design or endpoint handlers

### Rules
- `backend/.agents/rules/auth-rules.md` — Read when modifying authentication or authorization
- `backend/.agents/rules/c-cpp-style.md` — Read when writing or reviewing C/C++ code
- `backend/.agents/rules/python-style.md` — Read when writing or reviewing python code

### Hints
- Navigation aids or clarifications live here.
```

## What to read

After both mechanisms have run (rules + AGENTS.md), you will have a combined set
of discovered documents. Read them following these criteria:

1. **By language** — read the file named after the programming language
   (e.g., `c-cpp-style.md` for `.c`/`.h` files, `python.md` for `.py`).
2. **By task** — read files whose name matches what you are working on
   (e.g., `database-access.md` if touching DB code).
3. **Ignore not relevant files** — Read only the files that might be relevant to
   your task. Never load files unrelated to what you're doing.
4. **Read root to leaf** — start from the shallowest directory and work down.

**Troubleshooting:** List every candidate file found by the discovery mechanism (rules + AGENTS.md). For each one, state
whether you read or skipped it, and why.

## Rules

- Applies to BOTH reading and writing operations.
- Run discovery for EVERY file involved in the task.
- Never read the same document twice in a session. An instruction you already
  quoted stays in force even though you will not re-read its file.
- This is mandatory and non-negotiable, even for urgent tasks.
- **NEVER EDIT CODE OR LAUNCH TESTS WITHOUT READING GUIDELINES FOR THAT LANGUAGE.**
