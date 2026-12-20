# Design — WP-002-remote-machines-support

Depth: **medium** (agreed). At stake: Emacs Lisp in one package, mostly cheap to reverse and checked fast by ERT; three parts cost more when wrong and are found late, only in a throwaway daemon against a real host: keeping remote harnesses alive with a remembered-sessions file, the `disconnected` state with background reattach, and a stored session directory. Budget: about 8 to 10 pages with the LLD; ask before going past it.

Artifact types: source code (Emacs Lisp functions and modules, one module per `.el` file), tests (ERT), documents.

Author decisions taken into this design (2026-12-20): PRT-04's verdict (tmux with title passthrough; no dtach); PRT-03 shape D (per-host persistence tool, default tmux); a host entry carries `:persist` only, so UC-002-02 stands and PRT-03's `:command-prefix` and `:variant` keys are dropped; a host with persistence `none` is not remembered, reads `idle` when its link drops and is never reattached; the persistence tool's configuration is documented for the author; the command typed on a persisting host wraps the harness in the tool, which the requirements' launch examples do not decide against, since they fix behaviour, not the implementation; background reattach and the restart check need key authentication (BatchMode), and a password-only host stays `disconnected`; corral adds no ssh option, and the README recommends `ServerAliveInterval` in `~/.ssh/config`.

## 1. Current Implementation

Approach-scoped; the discovery is in `study/code-paths.md` and `study/mechanism.md`.

- **Launch** (`corral-harness.el`). `corral--do-launch` reads a directory with `read-directory-name`, suggests a suffix with `corral--project-root-name` (which runs `project-current`), names the buffer with `corral--session-buffer-name`, spawns with `corral--vterm-spawn` in that directory and types the variant's command with `corral--vterm-send-command` after 0.3 s (`verified — source`). Nothing parses a host.
- **Session record** (`corral-core.el`). `corral--sessions` maps a pane-id to `:buffer :harness :variant :suffix :state :updated-at`; `corral--register` stashes pane-id, harness, variant and suffix as process properties, and `corral-recover-sessions` rebuilds sessions from them (`verified — source`). Both example configs call `corral-recover-sessions` non-interactively after `corral-reload-from-source` (`verified — source`: `examples/setup-corral.el.example`, `examples/setup-corral-devel.el.example`), so it must never prompt when called from Lisp.
- **Directory, two copies.** `corral-session-directory` (core) and `corral-owner--session-directory` (owner) each return the `file-truename` of the buffer's `default-directory` (`verified — source`). `file-truename` also runs in `corral-owner-default`, `corral-owner-of-file`, `corral-owner--levels` and `corral-send--relative-path` (`verified — source`, grep of `*.el`). For an ssh vterm the buffer directory is local (`verified — document`: PRT-01 RESULTS.md, "TRAMP / directory").
- **State model.** States are symbols set by `corral--set-state`; the panel maps them to faces in `corral--state-face`, defaulting to `default` for an unknown symbol; `corral--attention-rank` sorts a state missing from `corral-attention-order` after every listed one (`verified — source`). A new `disconnected` therefore sorts last with no change to the default order.
- **Scrape tick** (`corral-scrape.el`). One shared timer classifies every scrape session's buffer tail; it has no hook and skips no state (`verified — source`).
- **Ownership and send** compare a session directory with a file name by string prefix; outside the directory the message carries `expand-file-name` (`verified — source`).
- **Teardown.** `corral--register` adds `corral--unregister-current-buffer` to the buffer's `kill-buffer-hook` (`verified — source`). `kill-emacs` runs `kill-emacs-hook` but no buffer's `kill-buffer-hook` (`verified — invocation`: `emacs -Q --batch`, a probe buffer's `kill-buffer-hook` wrote nothing, the `kill-emacs-hook` file appeared). So exiting Emacs and killing a buffer are already told apart.
- **Environment.** Emacs 31.1; `file-remote-p` returns host, user and localname with no connection opened (`verified — invocation`: `(file-remote-p f nil t)` nil and `(process-list)` empty after the calls); a port shows inside the host (`hostb#2222`) and a multi-hop name has a non-nil `hop`; the parent loop of `corral-owner--levels` ends at `/ssh:remote-host:/` (`verified — invocation`, same probe). `/proc/<pid>/task/<pid>/children` exists (`verified — invocation`). ssh "exits with the exit status of the remote command or with 255 if an error occurred" (`verified — document`: `man ssh`, EXIT STATUS). tmux is not installed locally and was not run here (`verified — invocation`: `tmux: command not found`); it is needed only on the remote. The local shell is bash (`verified — invocation`: `$SHELL`).

## 2. High Level Design

### 2.1 Architecture

| Component | Units | State |
|-----------|-------|-------|
| Remote | `corral-remote.el`: TRAMP target parsing, remote shell quoting, the ssh command, the persistence-tool registry and per-host settings | Create |
| Persistence | `corral-persist.el`: remembered-sessions file, restart recovery, link watch, `disconnected`, background reattach, ending a remote session on `C-x k` | Create |
| Launch | `corral-harness.el`: `corral--do-launch`, buffer names, adopt, rename | Modify |
| Session core | `corral-core.el`: session record keys, process properties, recovery, `corral-session-directory`, the real-name rule | Modify |
| Scrape | `corral-scrape.el`: before-tick hook, skips `disconnected` | Modify |
| Panel | `corral-panel.el`: host in labels, the `disconnected` face | Modify |
| Ownership | `corral-owner.el`: same-machine rule, assign prompt filter | Modify |
| Send | `corral-send.el`: remote path and the ssh read instruction | Modify |
| Entry point | `corral.el`: requires, Commentary | Modify |
| Docs and config | `README.md`, `docs/architecture.md`, `AGENTS.md`, `examples/*.example`, `.agents/rules/*.md`, `ai-kit/skills/corral-test/` | Modify |
| Tests | `test/corral-remote-tests.el`, `test/corral-persist-tests.el`; additions to the core, harness, panel, scrape, owner and send test files | Create / Modify |

Diagram: [components](design/diagrams/components.puml). Each component is one file, as the project lays out (`docs/architecture.md`); Remote and Persistence are separate because one is pure string building with no state and the other owns timers, a file and async processes.

### 2.2 Approach

A remote session is a local vterm whose shell runs `ssh -t host 'cd dir && <command>'`, the mechanism PRT-01 chose. Two new files carry it: Remote (new) turns a TRAMP directory answer into a host, a remote directory and the exact command, wrapping the harness in the host's persistence tool (PRT-03); Persistence (new) remembers the open remote sessions in a local file, `corral-remote-sessions.eld` in `user-emacs-directory`, rewritten whenever a remote session opens, is renamed or is killed, so the list survives closing Emacs and is read back by `corral-recover-sessions` in the next one; it also notices a dropped link from the local process tree, marks the session `disconnected` and reattaches it in the background. Launch, Session core, Scrape, Panel, Ownership and Send are modified to carry host, user and a stored remote directory, and to compare files and sessions by machine.

Why this shape. Detection needs nothing new: classifiers read the local vterm buffer, which ssh fills (PRT-01, PRT-02), and no ssh call runs per tick (Q-06). The variant stays a plain command string (UC-002-02); what differs per host is only the persistence tool, held in `corral-remote-hosts`. Core stays ignorant of ssh: Persistence reaches the tick through a generic `corral-scrape-before-tick-hook` and the registry through `corral--set-state` and the change hook, as the panel does. Remote file names are compared lexically, never with `file-truename`, so ownership and send cost no round trip (UC-002-06-S1 constraint); sacrificed: a symlinked remote directory is not resolved. Every background ssh call is an async process with `-o BatchMode=yes`, so no prompt can wedge Emacs (VISION §4, `live-session-safety.md`); sacrificed: background reattach needs key authentication.

Decisions that would be hard to undo:

- **Noticing a dropped link: watch the vterm shell's children in `/proc`.** Each tick, for each live remote session on a persisting host, read `/proc/<shell>/task/<shell>/children`; a child seen then gone means ssh exited. Then one async `ssh -o BatchMode=yes host '<exists>'` decides: 0 alive (reattach), 255 unreachable (retry later), anything else ended (`idle`, forgotten). One local file read per remote session per tick.
  - Alternative: an exit marker typed after ssh (`ssh …; printf '\e]2;corral-exit:%d\a' $?`), read back through the recorded title. Entails a second shell syntax in the typed command. Advantage: the exit code without any ssh call. Disadvantages: depends on the local shell's syntax (`$?` versus fish's `$status`) and the shell prompt may overwrite the title. Risk: a missed marker leaves a session wrongly `idle`. Scope: same. Rejected.
  - Alternative: vterm runs ssh directly as its process, with a sentinel. Advantage: exact exit status. Disadvantage: when the process exits vterm's buffer has no shell to type a reattach into, so reattach would need a new buffer, against UC-002-09-S2 ("in the same buffer"). Risk: `CORRAL_PANE_ID` and recovery change shape. Scope: larger. Rejected.
  - Alternative: poll the remote each tick. Rejected by Q-06 (1-5 s per call).
- **Remembering remote sessions in a local file, rewritten whenever the set or identity of remote sessions changes** (`corral-remote-sessions-file`, one Lisp form). The file is loaded before the first write, so entries left by an earlier Emacs and not yet recovered are kept (UC-002-05-S2: an unpicked session stays listed).
  - Alternative: write it only from `kill-emacs-hook`. Advantage: one write. Disadvantage: a crash or a killed daemon leaves nothing. Rejected.
  - Alternative: list the tool's sessions on each configured host at recovery. Advantage: no local file. Disadvantages: one ssh call per host (1-5 s each, Q-06), cannot tell sessions open at close from older ones, and loses harness, variant, suffix and directory. Rejected.
- **A remote session's directory is stored**, as the TRAMP directory of the launch answer, in `:directory` and on the process. `corral-session-directory` returns it when set and computes today's real directory otherwise. It cannot be derived: the buffer's directory is local (Q-02). This retires "never stored" for remote sessions only.
- **The persistence tool is a registry of four templates per tool** (`:launch :attach :exists :kill`, with `%n` and `%c`). PRT-03 named one launch template; reattach, the restart check and `C-x k` each need their own command, so the entry carries all four. tmux runs on its own socket (`-L corral`), so `-f /dev/null` always applies and the author's own tmux server is never touched; its options were run on tmux 3.6 and 2.7 (`verified — invocation`: PRT-04).

### 2.3 Impacted Units (Component level)

| Unit | Type | Location | Action | Notes |
|------|------|----------|--------|-------|
| `corral-remote.el` | module | repo root | Create | F3: persistence-tool registry, host settings, quoting, expansion, names |
| `corral.el` | module | repo root | Modify | F3: `(require 'corral-remote)` |
| `test/corral-remote-tests.el` | test module | `test/` | Create | F3: registry, quoting, expansion, names; F1: target, command |
| `corral-harness.el` | module | repo root | Modify | F1: `corral--do-launch`; F2: `corral--session-buffer-name`, `corral--infer-session-info`, `corral--rename-session`, `corral-adopt-buffer` (host from the name) |
| `corral-core.el` | module | repo root | Modify | F2: `corral--register`, `corral-recover-sessions` (reload half), `corral-session-get`, `corral-session-directory` |
| `corral-panel.el` | module | repo root | Modify | F2: `corral--panel-label` |
| `test/corral-harness-tests.el`, `test/corral-core-tests.el`, `test/corral-panel-tests.el` | test modules | `test/` | Modify | F1, F2 |
| `corral-persist.el` | module | repo root | Create | F6: sessions file, restart recovery, ending, adopt lookup |
| `test/corral-persist-tests.el` | test module | `test/` | Create | F6; F7: the link watch |
| `corral-scrape.el` | module | repo root | Modify | F7: `corral-scrape-before-tick-hook`, the tick skips `disconnected` |
| `corral-send.el` | module | repo root | Modify | F7: `corral-send--deliver` refuses a `disconnected` session |
| `test/corral-scrape-tests.el`, `test/corral-send-tests.el` | test modules | `test/` | Modify | F7; F9: entries |
| `corral-owner.el` | module | repo root | Modify | R1: real names, `corral-owner--session-directory` removed; F8: same-machine ownership, filtered assign prompt |
| `test/corral-owner-tests.el` | test module | `test/` | Modify | F8 |

### 2.4 Interface Specification

Shapes: [remote-config.el.example](design/interfaces/remote-config.el.example).

| Name | Kind | File | Values |
|------|------|------|--------|
| `corral-persist-tools` | defcustom | `corral-remote.el` | alist `(NAME . (:launch :attach :exists :kill))`; ships `tmux` and `none`; no `dtach` entry (PRT-04: its reattach leaves a wrong state) |
| `corral-default-persist` | defcustom | `corral-remote.el` | `"tmux"` |
| `corral-remote-hosts` | defcustom | `corral-remote.el` | alist `(HOST . (:persist NAME-OR-PLIST))`; exact HOST first, then HOST as a whole-host regexp |
| `corral-remote-sessions-file` | defcustom | `corral-persist.el` | file, default `corral-remote-sessions.eld` in `user-emacs-directory` |
| `corral-reattach-intervals` | defcustom | `corral-persist.el` | seconds, default `(2 5 10 30 60)`, last repeats |
| `corral-state-disconnected` | face | `corral-core.el`, beside the other state faces, so the panel maps it without requiring persist | inherits `warning` |
| `corral-persist-child-function` | variable | `corral-persist.el` | function `(PID) -> non-nil when PID has a child process`; replaced in tests |
| `corral-scrape-before-tick-hook` | hook variable | `corral-scrape.el` | run at the start of each tick |
| `corral-recover-interactive-hook` | hook variable | `corral-core.el` | run by `corral-recover-sessions` only when called interactively, after the reload half |
| `corral-adopt-remote-function` | variable | `corral-harness.el` | function `(HOST BASE-NAME) -> REMOTE plist or nil`, set by `corral-persist.el` |
| `corral-persist-run-function` | variable | `corral-persist.el` | function `(TARGET COMMAND CALLBACK)`; runs a background ssh, calls CALLBACK with the exit code and the trimmed stdout; replaced in tests |
| `disconnected` | state symbol | core | not in `corral-attention-order`, so last |
| session keys `:host :user :directory :persist :persist-name :link` | registry | core | `:link` is runtime only |

Directory answers corral refuses with a `user-error`: a multi-hop TRAMP name (`hop` non-nil), a host with a port (`#` in the host), and a method that is not ssh-based (anything but `ssh`, `sshx`, `scp`, `scpx`, `rsync`); the port belongs in `~/.ssh/config` (PRT-03). Everything else about the connection is the author's ssh configuration.

**Commands and bindings.** No command, key or binding is added or removed, so nothing can collide (UC-002-01, Q-12). Changed behaviour, each docstring updated (REQUIREMENTS §6):

| Command | Interactive form | Change | In help |
|---------|------------------|--------|---------|
| `corral-launch`, `corral-launch-<harness>[-<variant>]` | unchanged | the directory prompt takes a TRAMP name; `@host` in the buffer name | docstring; `corral-session-mode` QUICK START |
| `corral-recover-sessions` | `(interactive)` | interactively, after today's reload recovery, offers the remembered remote sessions with no buffer; from Lisp it never prompts | docstring |
| `corral-adopt-buffer` | unchanged | a remote buffer needs a remembered record, else nothing is registered | docstring |
| `corral-rename-session` | unchanged | keeps `@host` | docstring |
| `corral-switch-to-attention` | unchanged | `disconnected` last | docstring; `corral-session-mode` CONCEPTS |
| `corral-comment-send`, `corral-comment-assign-owner` | unchanged | same-machine rule, the ssh read instruction, refusals | docstrings |

`corral-panel-mode` and `corral-session-mode` (`C-h m`) gain the host in labels and the `disconnected` state.

### 2.5 Unit Communication

Diagram: [remote-lifecycle](design/diagrams/remote-lifecycle.puml) — launch, a tick, a dropped link with its retries, and recovery after a restart.

- Launch → Remote: `(corral-remote-target DIR)` returns nil for a local directory, else host, user, remote directory and persistence entry; `(corral-remote-command TARGET COMMAND NAME)` returns the string typed. Launch spawns the vterm in a local directory (`~/`) so vterm never starts a TRAMP shell.
- Launch → Core: `corral--register` with the new keys; Core stashes them on the process; the change hook tells Persistence, which rewrites the file when the remote set changed.
- Scrape tick → Persistence (hook) → Core: the link watch runs first; a session it marks `disconnected` is skipped by the classifier, so a bare local shell never reads as `idle` while it can be reattached.
- Persistence → remote host: background async ssh only (confirm, exists, kill, `~` resolution); the foreground ssh is always the one typed into the vterm.
- Ownership and Send → Core: `corral-session-directory` and the session's host and user; no remote I/O.

### 2.6 Refactors

| # | Refactor | Component | Artifact type | Units | Scenarios | Status | Verification | Mandatory Reading |
|---|----------|-----------|---------------|-------|-----------|--------|--------------|-------------------|
| R1 | One place for real names and the session directory: a core helper gives `file-truename` for a local name and the lexical `expand-file-name` for a remote one; `corral-owner--session-directory` is removed in favour of `corral-session-directory` | Session core, Ownership, Send | source code | `corral-session-directory`, new `corral--real-name`, `corral-owner-default`, `corral-owner-of-file`, `corral-owner--levels`, `corral-send--relative-path` | UC-002-10-S2 (enables UC-002-06) | terminal | the existing ERT suite passes unchanged | this HLD; R1 LLD |

### 2.7 New Functionality

| # | Feature | Component | Artifact type | Units | Scenarios | Status | Verification | Mandatory Reading |
|---|---------|-----------|---------------|-------|-----------|--------|--------------|-------------------|
| F1 | Remote launch target and command: parse the TRAMP answer, refuse multi-hop and ports, quote for a POSIX or tcsh remote shell, wrap in the host's persistence tool, suffix default without a round trip | Remote, Launch | source code | `corral-remote-target`, `corral-remote-command`, `corral--do-launch` | UC-002-01-S1 to S5, UC-002-02-S1 to S3, UC-002-10-S1 | terminal | ERT against launch-command.md; throwaway-daemon launch on remote-host and bash-host | this HLD; F1 LLD |
| F2 | Host in session identity: record keys and process properties, `@host` in buffer name and label, parse back, rename keeps the host, reload recovery restores host and directory | Session core, Launch, Panel | source code | `corral--register`, `corral-recover-sessions` (reload half), `corral--session-buffer-name`, `corral--infer-session-info`, `corral--panel-label`, `corral--rename-session` | UC-002-03-S1, S2, UC-002-04-S1 to S3, UC-002-05-S1 | terminal | ERT | this HLD; F2 LLD |
| F3 | Persistence-tool registry and per-host settings: `corral-persist-tools`, `corral-default-persist`, `corral-remote-hosts`, resolution of a host's tool, remote-shell quoting, `%n`/`%c` expansion, persistent name generation | Remote | source code | `corral-remote-persist-for`, `corral-remote-quote`, `corral-remote-expand`, `corral-remote-new-name` | enables UC-002-05, UC-002-09 | terminal | ERT | this HLD; F3 LLD |
| F4 | The tmux templates | Remote | source code | `corral-persist-tools` `tmux` entry | UC-002-05-S2, UC-002-09-S1, S2 | terminal | PRT-04 runs t2, t3; ERT on the shipped entry | this HLD; F4 LLD |
| F6 | Remembered remote sessions: the file, recovery after a restart by list and pick, an ended session reported and dropped, `C-x k` ends the remote session, adopt with and without a record | Persistence, Session core, Launch | source code | `corral-persist--save`, `corral-persist--load`, `corral-recover-sessions` (restart half), `corral-persist--end`, `corral-adopt-buffer` | UC-002-05-S2 to S7, UC-002-10-S3 | terminal | ERT with a temp file and a fake async runner; throwaway-daemon restart | this HLD; F6 LLD |
| F7 | Link watch, `disconnected`, background reattach with backoff | Persistence, Scrape, Panel, Session core | source code | `corral-persist--watch`, `corral-persist--check`, `corral-persist--reattach`, `corral-scrape--tick`, `corral--state-face` | UC-002-09-S1 to S3 | terminal | ERT driving the watch with fake children and exit codes; throwaway-daemon drop | this HLD; F7 LLD |
| F8 | Host-aware ownership: same machine is equal user and host, any method; remote sessions own only same-machine files; the assign prompt offers only sessions that can read the file, and refuses with the reason when none can; a `~` session directory is resolved once in the background | Ownership, Persistence | source code | `corral--same-machine-p`, `corral-owner-default`, `corral-owner--can-read-p`, `corral-owner--read-session`, `corral-owner--offer`, `corral-persist--resolve-home` | UC-002-06-S1, UC-002-07-S3 | terminal | ERT | this HLD; F8 LLD |
| F9 | Remote message entries: path relative to the remote directory, else the remote local name; for a remote file sent to a local session, the ssh read instruction | Send, Remote | source code | `corral-send--relative-path`, `corral-send--entry` | UC-002-06-S1, S2, UC-002-07-S1, S2, UC-002-10-S2 | terminal | ERT against comment-message.md | this HLD; F9 LLD |

F5 (the dtach templates) is retired: after reattach dtach does not replay the terminal title, so the session reads `working` forever (PRT-04). Nothing replaces it.

### 2.8 Documents

| # | Document | New or modified | What | Status |
|---|----------|-----------------|------|--------|
| F3 | `README.md` §Remote sessions (new section) | modified | configuring the persistence tool: what it is for, `corral-remote-hosts`, `corral-default-persist`, `corral-persist-tools`, each shipped tool and its options, installing tmux on a remote, `none` | — |
| F7 | `README.md` §Remote sessions | modified | `ServerAliveInterval` in `~/.ssh/config` so a drop is noticed; key authentication for background reattach | — |
| F1 | `README.md` §Requirements, §Quickstart, §Troubleshooting | modified | the harness on the remote PATH; a TRAMP directory answer; tcsh `tramp-shell-prompt-pattern` | — |
| F8 | `README.md` §Review comments | modified | same-machine ownership, the ssh read instruction, refusals | — |
| F2 | `docs/architecture.md` | modified | new files, new session keys, stored remote directory, "Reload vs. persistence" for remote sessions, Kiro now sets a title | — |
| F10 | `examples/setup-corral.el.example` | modified | a commented block of TRAMP settings for remote files (UC-002-08) and a `corral-remote-hosts` example | terminal |
| F11 | `.agents/rules/harness-design.md`, `.agents/rules/live-session-safety.md`, `.agents/rules/adding-a-harness.md`, `.agents/rules/testing.md`, `ai-kit/skills/corral-test/references/daemon-validation.md` | modified | a variant is host-neutral; remote validation in a throwaway daemon with its own sessions file; "works over ssh" check; testing TRAMP names without a host | terminal |
| F2 | `AGENTS.md` | modified | file count and line count | — |

### 2.9 Risks

| Risk | Handling |
|------|----------|
| tmux hides Claude's OSC title, so Claude never reads `working` on a tmux host | found by PRT-04 (t1 A); the F4 template sets `set-titles` and `set-titles-string '#{pane_title}'`, which carries the title on both hosts |
| A throwaway validation daemon overwrites the author's remembered-sessions file | the file is a defcustom; the daemon-validation reference (F11) binds it to a temp file |
| A dropped link is noticed only when ssh gives up, minutes without keepalive | README (F7) recommends `ServerAliveInterval`; corral adds no ssh option, per PRT-03 |
| A host that needs a password is never reattached in the background (BatchMode) | stays `disconnected`; the author kills and relaunches; README states key auth is needed (`author decision`) |
| `C-x k` while the host is unreachable leaves the harness running there | the session is still forgotten; a message names the host and the tool's session name |
| Several Emacs instances sharing one sessions file | last writer wins; only the author's main Emacs uses the default file |
| `corral-reload-from-source` leaves retry timers pointing at unloaded code | `corral-persist-unload-function` cancels them; reload recovery re-registers at `unknown` and the watch confirms the session again (F7) |
| A symlinked remote directory does not own files reached by their real path | accepted for zero round trips; files are matched as written |

### 2.10 Test Methodology

ERT per `.agents/rules/testing.md`: pure functions directly (target parsing, quoting, command building, names, labels, entries, ownership), the tick and the watch against fake buffers with injected child-check and async-runner functions, the sessions file against a temp file; never a real timer, ssh or TRAMP connection. Real ssh runs only in a throwaway daemon (`corral-test` skill), with a temp sessions file, against remote-host (Kiro, tcsh) and bash-host (Claude, bash), with tmux installed by the author. Success: the 214 existing tests pass unchanged, the new ones pass, `corral-compile` and `corral-lint` are clean, and REQUIREMENTS §4's daemon runs pass.

Testability Assessment:

| # | Element | Fully automatable? | Manual verification needed |
|---|---------|--------------------|----------------------------|
| R1 | One place for real names | Yes | — |
| F1 | Remote launch | No | the harness starts on each host in the right directory; a password prompt answered in the buffer |
| F2 | Host in identity | Yes | — |
| F3 | Persistence registry | Yes | — |
| F4 | tmux templates | No | the states and title through tmux on a bash and a tcsh host (done once in PRT-04; repeated in the throwaway-daemon runs of F6 and F7) |
| F6 | Remembered sessions | No | daemon restart reattaches a real session; `C-x k` ends it on the host |
| F7 | Link watch and reattach | No | killing the local ssh client mid-turn shows `disconnected`, reattach shows the real state, a keystroke stays echoed while the host is down |
| F8 | Host-aware ownership | Yes | — |
| F9 | Remote message entries | Yes | — |

### 2.11 Patterns and Conventions

- Observer: Persistence hooks `corral-session-change-hook` and `corral-scrape-before-tick-hook`; core and scrape never call it (the panel's pattern).
- Pure builders: Remote has no state and no I/O; every string it returns is unit-tested against the worked examples.
- Injected effects: Persistence calls its async runner and child check through variables, so ERT replaces them (the scrape-tests pattern of fake buffers).
- Registries as alists of plists, like `corral--variants`; options as `defcustom` with `:group 'corral`.
- One remote-shell quoting function, used for launch and for the ssh read instruction.
- Every new file follows `.agents/rules/emacs-lisp.md`; no new global binding.

### Completeness detectors

- **D1 grounding.** Every claim about existing code cites the function it read; tool behaviour cites an invocation in this environment (TRAMP name functions, `kill-emacs`, `/proc`, quoting through a stub, the vc regexp) or a document (`man ssh`, `unload-feature`, the TRAMP manual, vterm's source). Findings: tmux's behaviour (title passthrough, `prefix None`, `has-session` exit codes, session-name characters), tcsh quoting and dtach could not be run locally; PRT-04 ran them on bash-host and tcsh-host, which settled F4, retired F5 and upgraded the F3 and F7 claims. My first reading of `unload-feature` ("timers survive") overstated its docstring and was corrected in F7.
- **D2 assumption register.** From the study (Q-13 blind spots): Claude over ssh, now `verified` by PRT-02; Claude under tmux, `verified — invocation` (PRT-04); a real network outage, open — F7's manual plan simulates it by killing the client and blocking the host; how fast a drop is noticed, handled by the ssh keepalive recommendation (F7 document); classifier bodies holding host or cwd text, not relevant since the classifier reads the screen, unchanged (PRT-01, PRT-02); `corral-owner--levels` on TRAMP names, `verified — invocation`; vterm with a remote `default-directory`, avoided by spawning locally (`verified — source`); killing the buffer ending the remote tool, replaced by an explicit `:kill` (F6); the interaction of ssh prompts with a single-threaded Emacs, handled by BatchMode on every background call. The design's own: an interactive bash forks the typed `ssh` and `C-u` clears the shell line, both `verified — invocation` (PRT-04); a visited TRAMP file has an expanded name (`inferred`, F8). The doc map's note on `corral-reload-from-source` reading a TRAMP `default-directory` needs no change: a remote session's buffer keeps a local directory (F1), and the prompt is the author's to answer.
- **D3 breakdown reachability.** Every element names its units down to the function and its tests; no unit is described as "figure out". F4's templates are the strings PRT-04 ran; F5 is retired.
- **D4 pre-mortem.** F1: a TRAMP `~` answer connecting — found, so F1 never expands it and F8 resolves it in the background. F2: a suffix with `@` read as a host — accepted, documented (F6). F6: a validation daemon overwriting the author's file — the file is a defcustom and F11 binds it in validation; an Emacs exit firing `kill-buffer-hook` — ruled out by invocation. F7: a failed launch on a tmux host retried forever — found, resolved by the confirm step; the classifier reading a bare shell as `idle` while `disconnected` — resolved by the skip; timers left by a reload — resolved by the unload function. F8: the same machine under two methods — resolved by comparing user and host. F9: a TRAMP name sent to a remote harness — resolved by the local name. No finding is left unhandled.

Deferrals: none. F4 settled and F5 was retired on PRT-04's outcome; the 2 document elements (F10, F11) are terminal.

## 3. Low Level Design

#### F3 — Persistence-tool registry and per-host settings

**Current Implementation.** Nothing exists: no file mentions a host, ssh or a persistence tool (`verified — document`: study/code-paths.md). The nearest pattern is `corral--variants`, a table filled from the author's config and read at launch (`verified — source`: `corral-harness.el`). `format-spec` expands `%n`, `%c` and `%%` (`verified — invocation`: `(format-spec "a %n b %c %%" …)` gave `"a N b C %"`, Emacs 31.1).

**Approach.** Four pure functions in `corral-remote.el`, with no state and no I/O:

- `(corral-remote-persist-for HOST)` returns `(SPEC . PLIST)` or nil. The entry for HOST in `corral-remote-hosts` is the one whose key is `string=` to HOST, else the first whose key, wrapped as `\`\(?:KEY\)\'`, matches HOST. Its `:persist` is SPEC; with no entry or no `:persist`, SPEC is `corral-default-persist`. SPEC is turned into PLIST by `(corral-remote-persist-resolve SPEC)`, which F6 also calls with a SPEC read back from the sessions file: A string SPEC is looked up in `corral-persist-tools` (`user-error` "Unknown persistence tool `NAME' for HOST" when absent); a plist SPEC is the PLIST itself. A PLIST without `:launch` (the `none` entry) returns nil: the host keeps nothing alive. SPEC is returned so the sessions file (F6) stores what the author wrote, a name or the inline plist.
- `(corral-remote-quote WORD)` returns WORD unchanged when it matches `\`[A-Za-z0-9_./=:,+@%-]+\'`, else WORD in single quotes with each `'` written `'\''`. A WORD holding a newline is a `user-error`: tcsh cannot carry one inside quotes (`inferred`). This one rule serves both shell levels — the local shell reading the typed line and the remote login shell reading ssh's command — and F1 and F9 reuse it.
- `(corral-remote-expand TEMPLATE NAME COMMAND)` is `format-spec` with `?n` NAME and `?c` `(corral-remote-quote COMMAND)`, so the harness command reaches the tool as one word.
- `(corral-remote-new-name SUFFIX)` returns `corral-` + SUFFIX with every character outside `[A-Za-z0-9_-]` turned into `-`, cut to 24 characters, + `-` + 6 lowercase hex digits from `random`. It never contains `.` or `:`, which tmux 2.7 refuses and tmux 3.6 refuses or rewrites (`verified — invocation`: PRT-04 t0). The name is fixed for the session's life; a rename changes the suffix, never this name.

Worked by hand and then run through a stub (`verified — invocation`: a local `bash` reading the typed line, a stub `ssh` running the remote string with `bash -c`, a stub tool printing its arguments):

| Directory | Command | Typed line | Arguments the tool received |
|---|---|---|---|
| `/home/me/proj` | `kiro-cli chat` | `ssh -t remote-host 'cd /home/me/proj && tmux … -s corral-proj-3f9a1c '\''kiro-cli chat'\'' \; set-option prefix None'` | `<-s><corral-proj-3f9a1c><kiro-cli chat><;><set-option>…` |
| `/home/me/my proj` | `claude --flag 'it''s'` | (`'\''` nested twice) | `<claude --flag 'it''s'>` as one word, the directory entered |
| `~/proj` | `agy` | `ssh -t remote-host 'cd ~/proj && tmux … -s corral-proj-3f9a1c agy \; …'` | `<agy>`, `~` expanded by the remote |

The same quoting holds under tcsh (`verified — invocation`: PRT-04 t3 on tcsh-host, tmux reported `pane_start_command` `kiro-cli chat` and the path `/tmp/corral prt04`).

Lifetime: the three options are the author's; corral reads them at each launch and at each recovery, never caches them. Changing `corral-remote-hosts` affects the next launch only; a running session keeps the SPEC stored with it (F6).

**Impacted Units.** `corral-remote.el`: `corral-persist-tools`, `corral-default-persist`, `corral-remote-hosts` (defcustoms), `corral-remote-persist-for`, `corral-remote-persist-resolve`, `corral-remote-quote`, `corral-remote-expand`, `corral-remote-new-name`. `corral.el`: the require.

**Test Methodology.** Per §2.10, ERT only, in `test/corral-remote-tests.el`:
- resolution: exact key beats an earlier regexp key; a regexp key matches the whole host only (`remote` does not match `remote-host`); no entry gives `corral-default-persist`; `none` gives nil; an inline plist is returned as SPEC; an unknown name signals `user-error`;
- quoting: safe words unchanged; space, `'`, `$`, `;`, `*` quoted; newline signals; the three rows above give exactly those typed lines;
- expansion: `%n`, `%c`, `%%`; a command with a quote stays one word;
- names: prefix, sanitising, the 24-character cut, 6 hex digits, two calls differ.

**Data Contract Verification** *(for LLMs)*. Stored: nothing by F3. User-editable shapes: `corral-remote-hosts` `(HOST . (:persist NAME|PLIST))`, `corral-persist-tools` `(NAME . (:launch S :attach S :exists S :kill S))`. Read by `corral-remote-persist-for` only; consumers F1 (`:launch`), F6 (`:attach`, `:exists`, `:kill`, and SPEC into the file), F7 (`:exists`, `:attach`). Create/update: the author's `setq` or Customize; the `:type` of each defcustom accepts both NAME and PLIST. Read: every key may be absent; absent `:launch` means no persistence; absent `:attach`/`:exists`/`:kill` with a `:launch` is a broken entry — `corral-remote-persist-for` signals `user-error` naming the missing key, so F6 and F7 never meet a half entry. Delete: removing a host entry falls back to the default.

**Patterns and Conventions** *(for LLMs)*. Pure functions, `corral-remote-` public prefix (F1, F6, F7, F9 call them across files); `defcustom` with `:type` and `:group 'corral`; `user-error` for configuration mistakes; no load-time side effects; docstrings name `%n` and `%c`; `format-spec` required.

**File Changes** *(for LLMs)*.
- Create: `corral-remote.el` (header, Commentary on hosts and persistence tools, the three defcustoms, the four functions, `provide`).
- Modify: `corral.el` (require `corral-remote`).
- Tests: create `test/corral-remote-tests.el` with the cases above.

#### F4 — The tmux templates

**Current Implementation.** No entry exists; F3 defines the registry shape. PRT-04 ran the templates below on bash-host (bash, tmux 3.6, Claude 2.1.353) and tcsh-host (tcsh, tmux 2.7, Kiro) (`verified — invocation`: PRT-04 RESULTS.md, t0 to t3).

**Approach.** The shipped `tmux` entry of `corral-persist-tools`:

| Key | Template |
|---|---|
| `:launch` | `tmux -L corral -f /dev/null new-session -A -s %n %c \; set-option prefix None \; set-option status off \; set-option mouse off \; set-option set-titles on \; set-option set-titles-string '#{pane_title}' \; set-option -s focus-events on` |
| `:attach` | `tmux -L corral attach-session -t %n` |
| `:exists` | `tmux -L corral has-session -t %n` |
| `:kill` | `tmux -L corral kill-session -t %n` |

Why each option: `-L corral` and `-f /dev/null` keep the author's own tmux server and config out; `prefix None`, `status off` and `mouse off` keep tmux's keys and bar away from the harness and the scraped screen; `set-titles` with `'#{pane_title}'` carries the harness's title to vterm, without which Claude's title is lost (PRT-04 t1 A); `focus-events on` stops Claude drawing a tmux hint line. The session options persist in the session, so `:attach` needs none of them (PRT-04 t2, t3: the title and the bare screen survived reattach). `:exists` exits 0 for a live session and 1 for a missing one, and ssh 255 on its own errors, which is the contract F6 and F7 read. The `'#{pane_title}'` quotes become `'\''` in the typed line through F3's quoting, as PRT-04 typed them.

**Impacted Units.** `corral-remote.el`: the `tmux` entry in `corral-persist-tools`'s default value.

**Test Methodology.** Per §2.10, ERT in `test/corral-remote-tests.el`: `corral-remote-command` with the shipped entry gives exactly the typed line PRT-04 t3 ran (directory `/tmp/corral prt04`, command `kiro-cli chat`); the entry has all four keys. Manual: covered by F6's and F7's daemon runs on a tmux host.

**Data Contract Verification** *(for LLMs)*. Not relevant beyond F3's: the entry is a default value of F3's shape.

**Patterns and Conventions** *(for LLMs)*. Templates as plain strings in the defcustom's default, documented in its docstring; no tmux version check (2.7 and 3.6 both accept them).

**File Changes** *(for LLMs)*.
- Modify: `corral-remote.el` (the default value).
- Tests: `test/corral-remote-tests.el`.

#### F1 — Remote launch target and command

**Current Implementation.** `corral--do-launch` reads the directory, suggests a suffix through `corral--project-root-name` (`project-current`), spawns with `default-directory` bound to the answer and types the variant's command after 0.3 s (`verified — source`). vterm picks a TRAMP shell whenever `default-directory` is remote and `vterm-shell` otherwise (`verified — source`: `vterm--get-shell`, vterm 20260914.1641 in `~/.emacs.d/elpa`), so spawning in a local directory gives a local shell. `file-name-as-directory`, `directory-file-name`, `file-name-nondirectory` and `file-remote-p … 'localname` on a TRAMP name open no connection; `expand-file-name` on a TRAMP name holding `~` tries to connect and fails for an unknown host (`verified — invocation`: batch probe on `/ssh:no-such-host-x.invalid:~/proj`, `remote-file-error "Tramp failed to connect"`).

**Approach.**

- `(corral-remote-target DIR)` returns nil when `(file-remote-p DIR)` is nil, else `(:host H :user U :directory D :localname L)`: H, U and L from `file-remote-p` with no connection; D is `(file-name-as-directory DIR)`; L has its trailing slash removed unless it is `/`. `user-error` for a non-nil `hop`, a `#` in H, or a method outside `ssh sshx scp scpx rsync`. **It never calls `expand-file-name` on DIR**, so a `~` answer costs no round trip; D and L keep the `~` as typed (consequence for ownership: F8).
- `(corral-remote-ssh-target TARGET)` is `U@H`, or H when U is nil.
- `(corral-remote-command TARGET COMMAND PERSIST NAME)`: the remote part is `cd <dir> && <run>`, where `<dir>` is L through `corral-remote-quote`, except that a leading `~` or `~user` stays bare and only the rest after its `/` is quoted; `<run>` is `(corral-remote-expand (plist-get PERSIST :launch) NAME COMMAND)` when PERSIST is non-nil, else COMMAND verbatim. The typed line is `ssh -t <ssh-target> <remote part quoted>`.
- `corral--do-launch`, after the directory prompt: `target` from `corral-remote-target`. When non-nil: the suffix default is `(file-name-nondirectory L)`, or H when L is `~` or `/`, and `corral--project-root-name` is not called (UC-002-01-S2); `persist` is `(corral-remote-persist-for H)`; `name` is `(corral-remote-new-name suffix)` when `persist` is non-nil; the spawn directory is `(expand-file-name "~/")` (local); the typed command is `corral-remote-command`'s; the remote plist (`:host :user :directory :persist <SPEC> :persist-name`) goes to `corral--register` (F2). When nil: today's code path, unchanged (UC-002-10-S1).

Worked by hand against launch-command.md (`not yet run` beyond the F3 stub):

| Answer, variant, host setting | Typed line |
|---|---|
| `/ssh:remote-host:/home/me/proj`, `kiro`, `none` | `ssh -t remote-host 'cd /home/me/proj && kiro-cli chat'` |
| `/ssh:remote-host:/home/me/my proj`, `kiro`, `none` | `ssh -t remote-host 'cd '\''/home/me/my proj'\'' && kiro-cli chat'` |
| `/ssh:hostb:/home/me/proj`, `kiro-hostb`, `none` | `ssh -t hostb 'cd /home/me/proj && /opt/kiro/bin/kiro-cli chat'` |
| `/ssh:remote-host:~/proj`, `kiro`, `none` | `ssh -t remote-host 'cd ~/proj && kiro-cli chat'` |
| `/ssh:me@remote-host:/home/me/proj`, `kiro`, `tmux` | `ssh -t me@remote-host 'cd /home/me/proj && tmux -L corral -f /dev/null new-session -A -s corral-proj-<hex> '\''kiro-cli chat'\'' \; set-option prefix None \; set-option status off \; set-option mouse off \; set-option set-titles on \; set-option set-titles-string '\''#{pane_title}'\'' \; set-option -s focus-events on'` |

The four `none` rows equal launch-command.md's. UC-002-01-S4 (a password prompt) and S5 (unreachable host) need nothing here: ssh runs in the vterm, and the panel state after a failed launch on a persisting host is F7's to keep at `idle`.

**Impacted Units.** `corral-remote.el`: `corral-remote-target`, `corral-remote-ssh-target`, `corral-remote-command`. `corral-harness.el`: `corral--do-launch`; the generated launcher docstring and `corral-launch`'s mention the TRAMP answer and `@host`.

**Test Methodology.** Per §2.10, ERT in `test/corral-remote-tests.el`: every row of the table above as an exact string; refusal of a multi-hop name, `/ssh:hostb#2222:/x` and `/sudo::/x`; a `~` answer makes no connection (assert `(process-list)` unchanged and no `expand-file-name` call, with `expand-file-name` advised to fail on TRAMP names inside the test). In `test/corral-harness-tests.el`: `corral--do-launch` with `read-directory-name`, `read-string`, `corral--vterm-spawn`, `corral--vterm-send-command` and `corral--project-root-name` stubbed: a remote answer spawns in a local directory, types the table's line, registers host and directory, and never calls `corral--project-root-name`; a local answer does exactly today's calls. Manual Test Plan guidelines (throwaway daemon, F11's reference): launch `kiro` on remote-host and `claude` on bash-host; observe the harness prompt in the right directory (`pwd` through the harness, or its own header), the buffer name with `@host`, and the panel row moving from `idle` to the harness's state; launch on an unknown host and observe ssh's error and `idle`.

**Data Contract Verification** *(for LLMs)*. F1 stores the remote plist into the registry through `corral--register`; shape and consumers are F2's contract. `:persist` holds the SPEC from `corral-remote-persist-for` (a string or a plist), never the resolved templates, so F6 writes what the author configured.

**Patterns and Conventions** *(for LLMs)*. Pure builders in `corral-remote.el`; `corral--do-launch` keeps its shape with one branch on `target`; no new prompt, key or command; `user-error` texts name the refused part and where it belongs (`~/.ssh/config` for a port).

**File Changes** *(for LLMs)*.
- Modify: `corral-remote.el` (three functions); `corral-harness.el` (`(require 'corral-remote)`, `corral--do-launch`, launcher docstring in `corral-harness-add-variant`, `corral-launch` docstring).
- Tests: `test/corral-remote-tests.el` (target, command), `test/corral-harness-tests.el` (launch branches).

#### F2 — Host in session identity

**Current Implementation.** `corral--register` takes `(PANE-ID BUFFER HARNESS-ID VARIANT-NAME &optional SUFFIX)` and has 34 call sites, most in tests (`verified — invocation`: grep of `*.el`). It stores the plist and stashes four process properties; `corral-recover-sessions` rebuilds from them (`verified — source`). Buffer names come from `corral--session-buffer-name`, used by `corral--do-launch` and `corral--rename-session`; `corral--infer-session-info` parses a name back for `corral-adopt-buffer`; `corral--panel-label` is called only by `corral--panel-render` and the panel tests (`verified — invocation`: grep). Attention order reads only the state and time, so one list across hosts needs no change (`verified — source`: `corral--attention-sorted-pane-ids`).

**Approach.**

- `corral--register` gains a sixth optional argument REMOTE, the plist `(:host :user :directory :persist :persist-name)`, merged into the session plist, and each non-nil key stashed as a process property `corral-host`, `corral-user`, `corral-directory`, `corral-persist`, `corral-persist-name`. Every existing call stays valid.
- `corral-recover-sessions`, reload half: a helper `corral--process-remote (PROC)` rebuilds REMOTE from those properties (nil when `corral-host` is absent) and both `corral--register` calls pass it (UC-002-05-S1).
- `corral-session-directory` returns the session's `:directory` when non-nil, else today's computed real directory. `corral-session-get`'s docstring lists the new keys.
- `corral--session-buffer-name` gains optional HOST: `*<harness>[-<variant>]-<suffix>@<host>*`.
- `corral--infer-session-info` keeps its return shape. A new `(corral--split-host NAME)` strips the surrounding `*` (`corral--strip-buffer-name`) and returns `(BASE . HOST)`, HOST being the text after the last `@` when non-empty, else nil; `corral-adopt-buffer` calls it before inferring from BASE. What adopt does with HOST is F6's.
- `corral--panel-label` appends `@<host>` when `:host` is set (UC-002-03-S2: `kr-proj@remote-host`, `kr-proj@hostb`, `kr-proj`).
- `corral--rename-session` passes the session's `:host` to `corral--session-buffer-name`; the suffix prompt is unchanged, so the host cannot be renamed (UC-002-04-S3). The persistent name is not touched.

Worked by hand (`not yet run`):

| Session | Buffer name | Label | `corral--split-host` of the name |
|---|---|---|---|
| kiro, no variant, `proj`, `remote-host` | `*kiro-proj@remote-host*` | `kr-proj@remote-host` | `("kiro-proj" . "remote-host")` |
| kiro, `hostb`, `my-proj`, `hostb` | `*kiro-hostb-my-proj@hostb*` | `kr-hostb-my-proj@hostb` | `("kiro-hostb-my-proj" . "hostb")` |
| claude, local, `web` | `*claude-web*` | `cl-web` | `("claude-web" . nil)` |
| rename of the first to `api` | `*kiro-api@remote-host*` | `kr-api@remote-host` | — |

**Impacted Units.** `corral-core.el`: `corral--register`, new `corral--process-remote`, `corral-recover-sessions`, `corral-session-get` (docstring), `corral-session-directory`. `corral-harness.el`: `corral--session-buffer-name`, new `corral--split-host`, `corral--rename-session`, `corral-adopt-buffer` (calls the split). `corral-panel.el`: `corral--panel-label`; `corral-rename-session` docstring.

**Test Methodology.** Per §2.10, ERT: the table's names and labels; three same-suffix sessions give three distinct labels; `corral--split-host` on names with hyphens and with no `@`; rename keeps `@host` and the process property `corral-suffix` follows; reload recovery with fake processes carrying the new properties restores `:host`, `:user`, `:directory`, `:persist`, `:persist-name` and starts at `unknown`; `corral-session-directory` returns the stored TRAMP directory for a remote session and the truename for a local one; the existing tests pass unchanged.

**Data Contract Verification** *(for LLMs)*. Stored: session plist keys `:host` (string), `:user` (string or nil), `:directory` (TRAMP directory with a trailing slash), `:persist` (string or plist, the F3 SPEC), `:persist-name` (string); the same as process properties. Writers: `corral--register` only (from launch, reload recovery, F6's restart recovery and adopt). Readers: `corral--panel-label` (`:host`), `corral--rename-session` (`:host`), `corral-session-directory` (`:directory`), `corral--process-remote` (properties), F6 (all, to write the file), F7 (`:host :user :persist :persist-name`), F8 (`:host :user :directory`). A local session has none of the keys, and every reader treats nil as local. `:link` is written by F7 only and never stashed. Update: rename touches `:suffix` only. Delete: the plist and the process go with the buffer.

**Patterns and Conventions** *(for LLMs)*. Optional trailing arguments keep every caller unchanged; identity on the process property list, as "Reload vs. persistence" in `docs/architecture.md` requires; the panel stays a pure reader of the registry.

**File Changes** *(for LLMs)*.
- Modify: `corral-core.el`, `corral-harness.el`, `corral-panel.el` as listed under Impacted Units.
- Tests: `test/corral-core-tests.el` (register, recovery, directory), `test/corral-harness-tests.el` (names, split, rename), `test/corral-panel-tests.el` (labels).

#### F6 — Remembered remote sessions

**Current Implementation.** `corral-recover-sessions` is interactive and is also called from Lisp right after `corral-reload-from-source` by both example configs and by five calls in the core tests (`verified — source`: `examples/setup-corral.el.example`, `examples/setup-corral-devel.el.example`, `test/corral-core-tests.el`), so it may prompt only when called interactively. `kill-emacs` runs no buffer's `kill-buffer-hook` (`verified — invocation`, §1), so `C-x k` and exiting Emacs reach different code. `corral-adopt-buffer` recovers the pane-id from the local shell's `/proc` environment, which an ssh session keeps (`verified — document`: study/code-paths.md). No file is written by corral today apart from the opt-in scrape debug log (`verified — source`: `corral-scrape--log`).

**Approach.** All in the new `corral-persist.el`, which requires core, harness, remote and vterm; core and harness never require it.

- **The remembered list.** `corral-persist--remembered` holds one entry per remote session on a persisting host, `(:persist-name :host :user :directory :harness :variant :suffix :persist)`, keyed by `:persist-name`. `corral-persist--ensure-loaded` reads `corral-remote-sessions-file` once per load of the file (so again after a reload of corral's source) before anything reads or writes the list.
- **Writing.** `corral-persist--sync`, on `corral-session-change-hook`: ensure loaded; upsert an entry for every live session with a `:persist-name` (launch, rename and recovery all pass through here); print the list with `prin1`; write only when the text differs from the last text written. The write goes to a temporary file in the same directory, renamed over the target, with mode 600 (`with-file-modes`). State changes therefore cost one `prin1` and a string comparison, never a write.
- **Forgetting.** `corral-persist--forget NAME` removes the entry and syncs. Called by `C-x k` (below), by the restart check when the session ended (UC-002-05-S3), and by F7 when a reattach check finds it ended. Exiting Emacs calls nothing, so every open entry stays (UC-002-05-S4). A session on a `none` host has no `:persist-name` and is never written (UC-002-10-S3 for local sessions, and the author's decision for `none`).
- **Ending on `C-x k`.** The sync also adds `corral-persist--on-kill` to each such session buffer's local `kill-buffer-hook` (idempotent). It forgets the entry, cancels the session's F7 timers, and runs the tool's `:kill` through `corral-persist-run-function`; a non-zero exit gives the message "corral: could not end NAME on HOST (exit N); it may still be running there" (UC-002-05-S5, the §2.9 risk).
- **The background runner.** `corral-persist--run TARGET COMMAND CALLBACK` is `make-process` of `ssh -o BatchMode=yes -o ConnectTimeout=10 TARGET COMMAND`, no local shell, `:noquery t`, stdout collected in a private buffer killed after the sentinel, stderr discarded, and a sentinel calling CALLBACK with the exit code and the trimmed stdout (only F8's home resolution reads it). COMMAND is the expanded template; it is one ssh argument, so only the remote shell parses it and one level of quoting (F3's `%c`) suffices. BatchMode and ConnectTimeout apply only to these background calls; the ssh typed into the vterm carries no option (author decision). `corral-persist-run-function` holds the runner, so tests replace it.
- **Restart recovery.** Core's `corral-recover-sessions` runs `corral-recover-interactive-hook` after its reload half when `(called-interactively-p 'any)`; F6 adds `corral-persist-offer`. It lists the remembered entries with no live session of the same `:persist-name`, labelled by their buffer name and directory (`*kiro-proj@remote-host*  /home/me/proj/`), through `completing-read` with require-match; `C-g` or none listed ends it (message "No remote session to recover"). For the pick it messages "Checking NAME on HOST…" and runs `:exists` in the background. Exit 0: the session reopens through `corral--spawn-session` (below) with the attach line `ssh -t TARGET <:attach expanded, quoted>` (new `corral-remote-attach-command`), registered with the entry as REMOTE, state `unknown`, and is shown with `pop-to-buffer`. Exit 255: "HOST is unreachable; NAME stays listed". Any other exit: "NAME no longer exists on HOST", and the entry is forgotten. Nothing waits: the prompt returns at once and the callback acts later (VISION §4). An entry whose `:persist` no longer resolves (tool removed from `corral-persist-tools`) is reported and kept.
- **`corral--spawn-session`** (refactor inside `corral-harness.el`): the tail of `corral--do-launch` from spawn to the panel, `(BUFFER-NAME DIRECTORY HARNESS-ID VARIANT-NAME SUFFIX COMMAND REMOTE)` returning the pane-id. `corral--do-launch` calls it with today's arguments, so launching is unchanged; F6 calls it to reopen.
- **Adopt.** `corral-adopt-buffer` splits the host off the name (F2); with a host it calls `corral-adopt-remote-function` (set by F6 to `corral-persist--adopt-entry`), which returns the REMOTE plist of the one remembered entry with the same harness, variant, suffix and host. Found: registered with it (UC-002-05-S6). None: `user-error` "No remembered record for BUFFER; nothing registered" (UC-002-05-S7). A local suffix containing `@` reads as a host here, so such a buffer cannot be adopted; accepted, named in the docstring.

Worked by hand (`not yet run`): launch `*kiro-proj@remote-host*` (tmux) and `*claude-api@bash-host*` (tmux), then `*kiro-x@hostc*` (`none`) — the file holds the first two entries. `C-x k` on `*claude-api@bash-host*` — the file holds one, and `tmux -L corral kill-session -t corral-api-<hex>` runs on bash-host. Exit Emacs — the file is untouched. New Emacs, `M-x corral-recover-sessions` — one candidate, `*kiro-proj@remote-host*  /home/me/proj/`; picked, `has-session` exits 0, the buffer reopens typing `ssh -t remote-host 'tmux -L corral attach-session -t corral-proj-<hex>'`. Launching a local `*claude-web*` meanwhile writes nothing new.

**Impacted Units.** `corral-persist.el` (new): `corral-remote-sessions-file` (defcustom), `corral-persist--remembered`, `corral-persist--ensure-loaded`, `corral-persist--read`, `corral-persist--sync`, `corral-persist--write`, `corral-persist--forget`, `corral-persist--on-kill`, `corral-persist--run`, `corral-persist-run-function`, `corral-persist-offer`, `corral-persist--adopt-entry`. `corral-remote.el`: `corral-remote-attach-command`. `corral-core.el`: `corral-recover-interactive-hook`, `corral-recover-sessions` (runs it; docstring). `corral-harness.el`: `corral--spawn-session` (extracted), `corral--do-launch` (calls it), `corral-adopt-remote-function`, `corral-adopt-buffer`. `corral.el`: require `corral-persist`.

**Test Methodology.** Per §2.10, ERT in `test/corral-persist-tests.el`, with `corral-remote-sessions-file` bound to a temp file, `corral-persist-run-function` replaced by a recorder that answers a chosen exit code, and `corral--spawn-session` stubbed:
- write: a persisting remote session is written; a `none` and a local session are not; a state change does not rewrite (file mtime unchanged); rename rewrites the suffix;
- load-before-write: a file holding an entry for a session not open survives the first sync;
- forget: `C-x k` removes the entry and records the `:kill` command; a non-zero kill exit messages; killing Emacs is simulated by not killing buffers and the file keeps its entries;
- offer: from Lisp `corral-recover-sessions` never prompts (no `completing-read` call); interactively it lists only entries without a live session; exit 0 spawns with the attach line and the remembered identity; 255 keeps the entry; 1 drops it with the message;
- read: a corrupt file and an entry with a missing key are reported, not fatal;
- adopt: with a matching entry, registered with its REMOTE; without, `user-error` and nothing registered.
Manual Test Plan guidelines (throwaway daemon with a temp sessions file, a tmux host): launch, close the daemon, start a new one, recover; observe the harness screen as it was and the real state on the next tick; `C-x k` and check on the host that the tool's session is gone (`tmux -L corral ls`); recover a session killed on the host meanwhile and observe the "no longer exists" message.

**Data Contract Verification** *(for LLMs)*.
- Stored: `corral-remote-sessions-file`, UTF-8, a first line `;; corral remote sessions -*- lisp-data -*-`, then one `prin1`ed list of entry plists: `:persist-name` string, `:host` string, `:user` string or nil, `:directory` string (TRAMP, trailing slash), `:harness` symbol, `:variant` string or nil, `:suffix` string, `:persist` string or plist (F3 SPEC). Written with `print-length` and `print-level` bound to nil so nothing is elided.
- Loader/parser: `corral-persist--read` — `insert-file-contents`, `read` from `point-min` (the comment is skipped by the reader); a missing file is the empty list; a `read` error renames the file to `<file>.bad`, messages, and starts empty; each element is kept only if it is a plist whose keys have the types above, else dropped with a message naming it.
- Consumers: `corral-persist-offer` (labels via `corral--session-buffer-name`; `:persist` via `corral-remote-persist-resolve`; `:host`/`:user` via `corral-remote-ssh-target`), `corral--register` (REMOTE plist: the entry minus `:harness :variant :suffix`), `corral-persist--adopt-entry` (match on `:harness :variant :suffix :host`). Each reads only keys the parser has type-checked.
- CRUD: create — launch, through the sync; read — first sync, offer, adopt; update — rename, through the upsert by `:persist-name`; delete — `C-x k`, an ended check (here and F7). The author may edit the file by hand; the parser's type checks cover it.

**Patterns and Conventions** *(for LLMs)*. Observer on `corral-session-change-hook`; hook and function variables (`corral-recover-interactive-hook`, `corral-adopt-remote-function`) so core and harness never require persist, as `corral-attention-preferred-function` does today; effects behind `corral-persist-run-function`; `user-error` for the author's mistakes, `message` for background outcomes; atomic write; no load-time effect beyond `add-hook` and definitions.

**File Changes** *(for LLMs)*.
- Create: `corral-persist.el`.
- Modify: `corral-core.el` (hook, `corral-recover-sessions`), `corral-harness.el` (`corral--spawn-session`, `corral--do-launch`, `corral-adopt-remote-function`, `corral-adopt-buffer`), `corral-remote.el` (`corral-remote-attach-command`), `corral.el` (require).
- Tests: create `test/corral-persist-tests.el`; `test/corral-harness-tests.el` (launch still types today's command through `corral--spawn-session`).

#### F7 — Link watch, `disconnected`, background reattach

**Current Implementation.** The tick classifies every scrape session and skips none (`verified — source`: `corral-scrape--tick`); after ssh exits with no persistence tool, the bare local shell classifies `idle` (`verified — invocation`: PRT-02, log-t1.txt); after a drop under tmux the stale harness screen stays above the shell prompt and classifies `working` for Claude and `idle` for Kiro (`verified — invocation`: PRT-04 t2, t3). The send guard refuses a blocked session, then one whose prompt-state is not `empty` (`verified — source`: `corral-send--deliver`); a bare shell has no harness prompt, so it is already refused as "not visible" (`inferred`). `/proc/<pid>/task/<pid>/children` exists here (`verified — invocation`). The typed `ssh` is a child of the vterm's bash, listed in that file, and the list is empty once the client dies (`verified — invocation`: PRT-04 t2, t3). ssh exits 255 on its own errors (`verified — document`: `man ssh`). `unload-feature` cancels "timers held in variables defined by the library" and first calls `FEATURE-unload-function` when one is defined (`verified — document`: its docstring, Emacs 31.1); F7 keeps one timer per session in a hash table, not in a variable, which that rule does not reach (`inferred`) — so F7 defines the unload function.

**Approach.** In `corral-persist.el`, `corral-persist--watch` runs on `corral-scrape-before-tick-hook`, so it acts before the classifier in the same tick. It looks only at live sessions with a `:persist-name`, and per session at the runtime key `:link` and one local read, `(funcall corral-persist-child-function SHELL-PID)`.

| `:link` | Child seen | Child gone |
|---|---|---|
| nil (just launched or recovered) | `confirming`; run `:exists` in the background | stay nil (ssh not started yet, or a failed launch) |
| `confirming` | — | nil |
| `up` | — | `down`: state `disconnected`, run `:exists` now |
| `down` | — | (waiting on a check or a retry timer) |
| `attaching` | `up`: state `unknown`, so the classifier reads the real state this tick | after 15 s with no child: `down`, next retry |
| `ended` | — | — |

Check outcomes:

| Check | Exit 0 | Exit 255 | Other exit |
|---|---|---|---|
| confirm (from `confirming`) | `up`: this session can be reattached | `unconfirmed`: never watched again, a drop reads `idle` as on a `none` host (a host BatchMode cannot reach, the accepted limitation) | while the child lives, retry after 2 s, at most 5 times (the tool may not have created the session yet), then `unconfirmed` |
| reattach (from `down`) | `attaching`: type `C-u` then the attach line (F6's `corral-remote-attach-command`) into the local shell with `corral--vterm-send-command` | stay `down`; retry after the next value of `corral-reattach-intervals` (the last repeats) | `ended`: state `idle`, entry forgotten (F6) |

The confirm step is what keeps a failed launch `idle` (UC-002-01-S5): an unreachable host never reaches `up`, so its exit never shows `disconnected`. It costs one background ssh per launch, never on the tick. The retry index restarts only once a session has stayed `up` for 60 s, so a link that flaps keeps backing off. At most one check runs per session (`:checking`). `C-u` clears anything the author typed at the bare shell before the attach line (`verified — invocation`: PRT-04 t3, `bash-5.3$ garbage typed at the shell` became `bash-5.3$`).

Other units:
- `corral-scrape--tick` skips a session whose `:state` is `disconnected`, so the bare shell never reads `idle` while it can be reattached; the hook runs first.
- `corral-send--deliver` refuses a `disconnected` session first, with "The session is disconnected; wait for it to reattach", rather than leaning on the prompt-state refusal.
- `corral--state-face` maps `disconnected` to `corral-state-disconnected`. Attention order needs nothing: `disconnected` is not in `corral-attention-order`, so it sorts last (`verified — source`: `corral--attention-rank`; author decision). The `corral-switch-to-attention` docstring and `corral-session-mode`'s CONCEPTS name the state.
- Timers live in `corral-persist--timers` (pane-id to timer), cancelled by F6's `corral-persist--on-kill` and by `corral-persist-unload-function`, which also removes the hooks. After a reload, reload recovery registers sessions at `unknown` with no `:link`, and the watch confirms them again.

Worked by hand (`not yet run`), Kiro on remote-host, tmux, intervals `(2 5 10 30 60)`:

| t (s) | Event | `:link` | Panel |
|---|---|---|---|
| 0 | launch | nil | `idle` |
| 1 | ssh child seen; confirm runs | `confirming` | `idle`, then `working` from the screen |
| 2 | confirm exits 0 | `up` | `working` |
| 40 | link drops, ssh exits 255 | `down`; check runs | `disconnected` |
| 50 | check exits 255 (ConnectTimeout); retry at 52 | `down` | `disconnected` |
| 52, 57, 67 | checks exit 255 | `down` | `disconnected` |
| 97 | host back; check exits 0; `C-u` and attach line typed | `attaching` | `disconnected` |
| 98 | ssh child seen | `up` | `unknown`, then `idle` (the turn finished meanwhile) |

On a `/exit` in the harness on a tmux host, the session goes `down` and shows `disconnected` until its check exits 1, about a second later, then `idle` and is forgotten.

**Impacted Units.** `corral-persist.el`: `corral-persist-child-function`, `corral-persist--children-p` (the `/proc` read), `corral-persist--watch`, `corral-persist--check`, `corral-persist--reattach`, `corral-persist--schedule`, `corral-persist--timers`, `corral-reattach-intervals` (defcustom), `corral-persist-unload-function`. `corral-core.el`: `corral-state-disconnected` (face), `corral-session-mode` docstring, `corral-switch-to-attention` docstring. `corral-scrape.el`: `corral-scrape-before-tick-hook`, `corral-scrape--tick`. `corral-panel.el`: `corral--state-face`, `corral-panel-mode` docstring. `corral-send.el`: `corral-send--deliver`.

**Test Methodology.** Per §2.10, ERT driving `corral-persist--watch` by hand (never the timer), with `corral-persist-child-function` and `corral-persist-run-function` replaced and `corral--vterm-send-command` recorded: every row of both tables; the timeline above, with retry timers replaced by a recorder of the delays asked for; a failed launch never shows `disconnected`; an `unconfirmed` session is never watched; one check at a time; `C-x k` cancels the timer. In `test/corral-scrape-tests.el`: the tick runs the hook first and skips a `disconnected` session. In `test/corral-send-tests.el`: delivery to a `disconnected` session refuses and types nothing. Manual Test Plan guidelines (throwaway daemon, tmux host): mid-turn, kill the local ssh client (`pkill -f 'ssh -t remote-host'`) — observe `disconnected` within a tick, the turn finishing on the host, reattach in the same buffer and the real state; block the host (`sudo iptables` on a test host, or take its network down) — observe `disconnected` staying, typing in another buffer echoing at once while checks fail, and `C-x k` working; `/exit` in the harness — observe `idle` and the entry gone from the file.

**Data Contract Verification** *(for LLMs)*. F7 stores only runtime keys in the session plist — `:link` (one of the symbols above), `:checking` (boolean), `:retry` (index into `corral-reattach-intervals`), `:up-since` (time) — written by `corral-persist--watch` and its callbacks, read by them only, never stashed on the process or written to the file. `corral-reattach-intervals` is a user-editable list of positive numbers: an empty list or a non-number falls back to the default with a message.

**Patterns and Conventions** *(for LLMs)*. A table-driven state machine in one function, each transition one `pcase` arm; effects through `corral-persist-child-function`, `corral-persist-run-function` and `corral--vterm-send-command`; the observer hook keeps scrape ignorant of ssh; state changes only through `corral--set-state`; `FEATURE-unload-function` for cleanup on reload.

**File Changes** *(for LLMs)*.
- Modify: `corral-persist.el` (watch, checks, timers, unload function), `corral-core.el` (face, docstrings), `corral-scrape.el` (hook, skip), `corral-panel.el` (`corral--state-face`, docstring), `corral-send.el` (refusal).
- Tests: `test/corral-persist-tests.el`, `test/corral-scrape-tests.el`, `test/corral-send-tests.el`, `test/corral-panel-tests.el` (the face).

#### R1 — One place for real names and the session directory

**Current Implementation.** `file-truename` runs in `corral-session-directory`, `corral-owner--session-directory`, `corral-owner-default`, `corral-owner-of-file`, `corral-owner--levels` and `corral-send--relative-path`; the two session-directory functions are copies (`verified — source`, grep of `*.el`). `corral-owner--session-directory` takes a SESSION plist because `corral-owner-default` iterates an optional SESSIONS alist; its only caller is `corral-owner-default` (`verified — invocation`: grep). The core test "a session reached through a symlink reports the real path" pins the local behaviour (`verified — source`: `test/corral-core-tests.el`).

**Approach.** In `corral-core.el`:
- `(corral--real-name FILE)`: for a local FILE, `file-truename`, as today; for a remote FILE, FILE itself when its local name starts with `~`, else `expand-file-name` — both lexical, no connection (`verified — invocation`, F1's probe: only a `~` name connects).
- `(corral-session-directory-of SESSION)`: the SESSION plist's `:directory` when set (F2), else `(file-name-as-directory (corral--real-name <buffer default-directory>))`, nil for a dead buffer. `corral-session-directory PANE-ID` becomes a call to it.
- The six `file-truename` sites call `corral--real-name`; `corral-owner--session-directory` is deleted and `corral-owner-default` calls `corral-session-directory-of`.
For every local name the result is what it is today, so this is a pure refactor.

**Impacted Units.** `corral-core.el`: new `corral--real-name`, new `corral-session-directory-of`, `corral-session-directory`. `corral-owner.el`: `corral-owner--session-directory` (delete), `corral-owner-default`, `corral-owner-of-file`, `corral-owner--levels`. `corral-send.el`: `corral-send--relative-path`.

**Test Methodology.** Per §2.10: the existing ERT suite passes unchanged (it covers every local path above); one new test that `corral--real-name` of `/ssh:h:/a/../b` is `/ssh:h:/b` and of `/ssh:h:~/b` is unchanged, with no process started.

**Data Contract Verification** *(for LLMs)*. Not relevant: R1 stores nothing.

**Patterns and Conventions** *(for LLMs)*. Single source of truth for a rule used in two files; public `corral-session-directory-of` because owner calls it across files.

**File Changes** *(for LLMs)*.
- Modify: `corral-core.el`, `corral-owner.el`, `corral-send.el` as above.
- Tests: `test/corral-core-tests.el` (the `corral--real-name` test).

#### F8 — Host-aware ownership

**Current Implementation.** After R1, ownership compares `corral-session-directory-of` with `corral--real-name` of the file by string prefix (`corral-owner-default`, `corral-owner-of-file`). The assign prompt `corral-owner--read-session` offers every live session; it has two callers, `corral-owner--offer` (a file level) and `corral-owner--change` (a path in the assignments list) (`verified — invocation`: grep). `file-remote-p` gives user and host with no connection (`verified — invocation`, §1). A session launched at `/ssh:h:~/proj` stores `~` in its directory (F1), while a buffer visiting a file there has an expanded name, because visiting it already went through TRAMP (`inferred`).

**Approach.**
- `(corral--same-machine-p A B)` in `corral-core.el`: both local, or both remote with `equal` `(file-remote-p X 'user)` and `string=` `(file-remote-p X 'host)`; the method is ignored (author decision, UC-002-06).
- `corral-owner-default`: a session is a candidate only when `corral--same-machine-p` holds between its directory and the file; the prefix test then runs on the two local names (`file-remote-p … 'localname` for remote ones), so `/ssh:` and `/sshx:` names of one machine compare equal. A remote session's directory is never a prefix of a local file, so it never claims one (study/code-paths.md, "Local file, remote session"). Depth and ties are unchanged.
- `(corral-owner--can-read-p PATH PANE-ID)`: true when the session's directory and PATH are on the same machine, or PATH is remote and the session local (UC-002-07). `corral-owner--read-session` gains an optional PATH; with it, candidates are filtered by `corral-owner--can-read-p`. Both callers pass their path. With no candidate left it signals `user-error` with the reason: for a local PATH "A remote session cannot read a local file"; for a remote PATH with one live session on another host "A session on HOST1 cannot read a file on HOST2"; otherwise "No live session can read PATH". `corral-comment-send` lets it propagate, so the comment stays pending (UC-002-07-S3).
- Assignments stay a lexical path prefix, as today; a file reached by two TRAMP methods matches only the one it was assigned under.
- **Resolving `~`.** When a remote session registers with a `:directory` whose local name starts with `~`, `corral-persist.el` runs one background `cd <dir> && pwd` (F6's runner). On exit 0 with an absolute path, `:directory` and the `corral-directory` process property become `/method:user@host:<pwd>/` and the sessions file is synced; on failure (a password-only host), it stays `~` and that session owns no file by default — the author assigns. One background call per such launch, never during ownership or send (UC-002-06-S1 constraint).

Worked by hand (`not yet run`), sessions `R` = remote-host `/home/me/proj/`, `B` = hostb `/home/me/`, `L` = local `/home/me/web/`:

| File | Default owner | Assign prompt offers |
|---|---|---|
| `/ssh:remote-host:/home/me/proj/docs/a.md` | R | R, L |
| `/sshx:remote-host:/home/me/proj/docs/a.md` | R | R, L |
| `/ssh:me@remote-host:/home/me/proj/a.md` | none (user differs) | L |
| `/home/me/web/a.md` | L | L |
| `/ssh:hostb:/home/me/c.md` | B | B, L |
| `/home/me/web/a.md`, only R live | none | refused: "A remote session cannot read a local file" |
| `/ssh:hostb:/home/me/c.md`, only R live | none | refused: "A session on remote-host cannot read a file on hostb" |

**Impacted Units.** `corral-core.el`: new `corral--same-machine-p`. `corral-owner.el`: `corral-owner-default`, new `corral-owner--can-read-p`, `corral-owner--read-session`, `corral-owner--offer`, `corral-owner--change`; `corral-comment-assign-owner` docstring and the Commentary. `corral-persist.el`: new `corral-persist--resolve-home` on the change hook.

**Test Methodology.** Per §2.10, ERT in `test/corral-owner-tests.el`: every row of the table, with sessions registered with a stored `:directory` and no real TRAMP access; local ownership tests unchanged. In `test/corral-persist-tests.el`: a `~/proj` directory triggers one runner call with `cd ~/proj && pwd` (F1's tilde rule); exit 0 with `/home/me/proj` rewrites `:directory`, the process property and the file; a failure or a relative output leaves it; a non-`~` directory triggers none. The existing stub of `corral-owner--read-session` in `test/corral-owner-tests.el` takes `&rest _`, so the new optional argument leaves it valid (`verified — source`).

**Data Contract Verification** *(for LLMs)*. Stored: `:directory` rewritten once by `corral-persist--resolve-home`, same shape as F2's (TRAMP, trailing slash), written also to the `corral-directory` property and, through the sync, to the file; readers as F2 lists. Only an absolute `pwd` output is accepted; anything else leaves the stored value.

**Patterns and Conventions** *(for LLMs)*. The machine rule lives once in core and is used by owner and send; the prompt filter is an optional argument, so no caller loses behaviour; refusals are `user-error`s naming why.

**File Changes** *(for LLMs)*.
- Modify: `corral-core.el`, `corral-owner.el`, `corral-persist.el` as above.
- Tests: `test/corral-owner-tests.el`, `test/corral-persist-tests.el`.

#### F9 — Remote message entries

**Current Implementation.** `corral-send--entry COMMENT DIRECTORY` formats `[N] PATH:LINE — TEXT` and the quote line, PATH from `corral-send--relative-path`; `corral-comment-send` passes `(corral-session-directory id)` through `corral-send--message`; the entry is cleaned of control characters as a whole (`verified — source`: `corral-send.el`).

**Approach.** `corral-send--relative-path FILE DIRECTORY` becomes `corral-send--entry-path`, by the location of the file and of the session (a session is remote when `(file-remote-p DIRECTORY)`):

| File | Session | PATH |
|---|---|---|
| local | local | today's: relative inside DIRECTORY, else `expand-file-name` |
| remote | remote, same machine | relative to DIRECTORY's local name inside it, else the file's local name |
| remote | local | `use ssh -o BatchMode=yes <user@host> <quoted "cat <quoted local name>"> to read the file <TRAMP name>` |
| local, or remote on another machine | remote | not reached: F8 never lets such a session own the file |

Quoting is F3's `corral-remote-quote`, twice: once for the remote path inside `cat …`, once for the whole remote command. Signatures of `corral-send--entry` and `corral-send--message` are unchanged.

Worked by hand against comment-message.md (`not yet run`):

| File | Session | Entry's first line |
|---|---|---|
| `/home/me/web/a.md` | local `/home/me/web/` | `[1] a.md:4 — Fix the title` |
| `/ssh:remote-host:/home/me/proj/docs/a.md` | remote-host `/home/me/proj/` | `[1] docs/a.md:12 — Clarify` |
| `/ssh:remote-host:/home/me/other/b.md` | remote-host `/home/me/proj/` | `[1] /home/me/other/b.md:3 — Typo` |
| `/ssh:tcsh-host:/workspace/proj/NOTES.md` | local | `[1] use ssh -o BatchMode=yes tcsh-host 'cat /workspace/proj/NOTES.md' to read the file /ssh:tcsh-host:/workspace/proj/NOTES.md:1 — Comment 1` |
| `/ssh:tcsh-host:/workspace/my dir/x.md` | local | `[1] use ssh -o BatchMode=yes tcsh-host 'cat '\''/workspace/my dir/x.md'\''' to read the file /ssh:tcsh-host:/workspace/my dir/x.md:1 — …` |

All five equal comment-message.md's rows. In UC-002-07-S2, the local and the remote file's entries are built by the same loop, so only the remote one carries the instruction. No entry needs a remote call (UC-002-06-S1 constraint).

**Impacted Units.** `corral-send.el`: `corral-send--relative-path` renamed `corral-send--entry-path`, `corral-send--entry` (calls it), `corral-comment-send` docstring, the Commentary; `(require 'corral-remote)`.

**Test Methodology.** Per §2.10, ERT in `test/corral-send-tests.el`: every row of the worked table as an exact string; UC-002-07-S2's mixed message; the existing local tests pass unchanged (no test calls `corral-send--relative-path` by name, `verified — invocation`: grep of `test/`).

**Data Contract Verification** *(for LLMs)*. Not relevant: F9 stores nothing.

**Patterns and Conventions** *(for LLMs)*. One function decides the path by a table of cases, each a `cond` arm; quoting only through `corral-remote-quote`.

**File Changes** *(for LLMs)*.
- Modify: `corral-send.el` as above.
- Tests: `test/corral-send-tests.el`.

## 4. Document Design

Nothing written by these documents names this work package, an identifier from it, or a phase.

#### F3 — `README.md` §Remote sessions (the persistence tool)

**What it must cover** (a new section after §Launch variants):
- What a remote session is: answer the directory prompt with a TRAMP name (`/ssh:host:/path`); corral runs `ssh -t host 'cd … && …'` in a local vterm, and the buffer and panel label end in `@host`.
- What the persistence tool is for: it keeps the harness running on the host when the link drops or Emacs closes, so corral can reattach; without one, the harness ends with the link.
- `corral-remote-hosts`: one entry per host, the key as written in the TRAMP name, exact match first, then the key as a regexp matching the whole host; `:persist` names a tool or holds an inline plist; a copyable example with a tmux host and a `none` host.
- `corral-default-persist`: the tool for a host with no entry, `tmux` by default.
- `corral-persist-tools`: the four templates (`:launch`, `:attach`, `:exists`, `:kill`), `%n` and `%c`; how to add a tool.
- Each shipped tool: `tmux` (runs on its own socket `-L corral` with no config file, prefix key, status bar and mouse off, the harness's terminal title passed through and focus events on, so the author's own tmux setup is untouched, no tmux key reaches it and nothing of tmux shows; works from tmux 2.7; install it on the host from its package manager); `none` (plain ssh; nothing survives a drop; such sessions are not remembered and never reattached).
- What runs on the host and when: the launch line in the vterm; background `ssh -o BatchMode=yes -o ConnectTimeout=10` calls for the check after launch, reattach checks, recovery and `C-x k`; never one per second.
- Corral stores no connection data: user, port, keys and jump hosts go in `~/.ssh/config`; a TRAMP name with a port or several hops is refused.
- Recovery after a restart: `M-x corral-recover-sessions` lists the remote sessions open when Emacs closed; the list lives in `corral-remote-sessions-file`; `C-x k` ends a session on its host, closing Emacs does not.

**Mandatory Reading:** this design's F3, F6 and F7 subsections; `design/interfaces/remote-config.el.example`.

#### F7 — `README.md` §Remote sessions (links that drop)

**What it must cover:**
- The `disconnected` state: the link dropped and corral is retrying in the background at growing intervals (`corral-reattach-intervals`); Emacs stays usable; the session comes back in the same buffer.
- Set `ServerAliveInterval` (for example 15) and `ServerAliveCountMax` (3) for the hosts in `~/.ssh/config`, or ssh may take minutes to notice a dead link; corral adds no option to the interactive ssh.
- Background checks and reattach need key authentication (an agent or an unencrypted key): a host that asks for a password works for launching, where the prompt shows in the buffer, but is never reattached by itself — kill and relaunch.

**Mandatory Reading:** this design's F7 subsection.

#### F1 — `README.md` §Requirements, §Quickstart, §Troubleshooting

**What changes:**
- Requirements: for a remote session, the agent CLI on the host's `PATH` as `ssh -t host 'cmd'` sees it, and the persistence tool (tmux by default) installed there.
- Quickstart step 2: the directory may be a TRAMP name for a remote host, pointing to §Remote sessions.
- Quickstart's last paragraph: `corral-recover-sessions` re-registers sessions after a reload and, for remote sessions, reopens them after a restart; local sessions end with Emacs. Today's sentence claims restart recovery for all sessions, which was never true.
- Customization: the new options and the `corral-state-disconnected` face.
- Troubleshooting: TRAMP hangs on a host with a tcsh login shell until `tramp-shell-prompt-pattern` matches its prompt; a remote session stuck `idle` after a launch shows ssh's or the remote shell's own error in its buffer.

#### F8 — `README.md` §Review comments

**What changes:**
- The owner bullet: a file's owner is a session on the same machine whose directory contains it; a remote file can be assigned to a local session, which is then told how to read it over ssh; a local file cannot go to a remote session, nor a file to a session on another host.
- The path in a message is relative to the session's directory, or the path as the session's machine sees it.

#### F2 — `docs/architecture.md`

**What changes:**
- New entries for `corral-remote.el` (no state: TRAMP target, quoting, the ssh command, the persistence-tool registry and host settings) and `corral-persist.el` (the remembered-sessions file, restart recovery, the link watch, `disconnected`, reattach, ending on `C-x k`), each with what observes what.
- `corral-core.el` entry: `corral-session-directory` is stored for remote sessions and computed for local ones (retires "never stored" for remote sessions); `corral--real-name` and `corral--same-machine-p`; the `disconnected` state; `corral-recover-interactive-hook`.
- `corral-harness.el`: `corral--spawn-session`; `@host` in buffer names; `corral-adopt-remote-function`. `corral-scrape.el`: the before-tick hook and the `disconnected` skip. `corral-owner.el` and `corral-send.el`: the same-machine rule and remote paths.
- "Reload vs. persistence": the stashed identity includes host, user, directory, persistence tool and its session name; remote sessions on a persisting host outlive Emacs and are remembered in a file; local sessions still are not. The first paragraph's "nothing worth persisting across a real restart" becomes true of local sessions only.
- `corral-kiro.el` entry: current Kiro sets a terminal title (`◐ kiro: …` while busy); the classifier does not need it.

#### F2 — `AGENTS.md`

**What changes:** the Project Profile's file count (14 at the root) and line count, measured after implementation.

#### F10 — `examples/setup-corral.el.example`

**What it must cover** (two commented blocks, copied by the author, read by no code):
- `corral-remote-hosts` with a tmux host and a `none` host, as in §Remote sessions.
- TRAMP for remote files, no expected times:
  - `(setq remote-file-name-inhibit-locks t)` — remote files only by definition ("Whether to create file locks for remote files", its docstring, `verified — document`);
  - vc off for remote directories only, the TRAMP manual's recipe: `(setq vc-ignore-dir-regexp (format "\\(%s\\)\\|\\(%s\\)" vc-ignore-dir-regexp tramp-file-name-regexp))` (`verified — document`: tramp.info, "Frequently Asked Questions"); the combined regexp matches `/ssh:remote-host:/home/me/proj/` and not `/home/me/web/` (`verified — invocation`, Emacs 31.1), so local vc is untouched (UC-002-10); never `vc-handled-backends nil`, which is global;
  - a tcsh login shell needs `tramp-shell-prompt-pattern` to match its prompt, or TRAMP hangs, with a pattern the author adapts;
  - settings that made no measurable difference, so nobody adds them for speed: `tramp-default-remote-shell` `/bin/sh`, auto-save and backups for remote files, `remote-file-name-inhibit-cache`.
- Rule touched: UC-002-08 asked for vc off on remote files only; this resolves its open `assumed` with the recipe above.

**Mandatory Reading:** PRT-01 RESULTS.md, "TRAMP ablation" and "TRAMP / directory".

#### F11 — the governing rules

**What changes:**
- `.agents/rules/harness-design.md`: a variant is host-neutral, its command typed unchanged on any host; what differs per host is only the persistence tool, in `corral-remote-hosts`, never on the variant. Kept: no env slot, detection only, screen-scraping. Detection over ssh reads the same local buffer.
- `.agents/rules/live-session-safety.md`: an ssh, host-key or TRAMP prompt wedges a single-threaded Emacs like any other prompt; validate remote behaviour in a throwaway daemon, with `corral-remote-sessions-file` bound to a temp file so the author's remembered sessions are never overwritten; background ssh only with `BatchMode=yes`.
- `.agents/rules/adding-a-harness.md`: a step to verify the new harness over ssh and under the default persistence tool (title and classifier), before calling it done.
- `.agents/rules/testing.md`: test TRAMP names as strings with no host, never opening a connection; replace `corral-persist-run-function` and `corral-persist-child-function` instead of running ssh; drive the link watch by hand, never on the timer.
- `ai-kit/skills/corral-test/references/daemon-validation.md`: a remote section — the temp sessions file, which hosts were used (one with a tcsh login shell, one with bash), and how to simulate a drop (kill the local ssh client).

**Mandatory Reading:** the five documents as they stand.
