# Requirements — WP-002-remote-machines-support

## 1. Use Case Audit

Component: corral's launch, tracking and comment-send for harness sessions. Variants (study/variants-and-launch.md, Q-08): harnesses `claude`, `kiro`, `antigravity`; named launch variants (plain command strings); hosts reached over plain ssh, each with its own binary path, wrapper, version and login shell.

Covered: remote sessions in a local vterm running ssh (mechanism per PRT-01), remote files through TRAMP, parity with every local capability.
Not covered: machines without a harness; cloud sessions with no ssh; any capability corral lacks locally, except surviving a dropped link or an Emacs restart (author decision, 2026-12-20); persistence for local sessions.

| Need (VISION.md) | Use cases |
|---|---|
| N1 remote sessions behave as local ones | UC-002-01 to UC-002-07, UC-002-09 |
| N2 minimum lag | UC-002-01, UC-002-03, UC-002-08, UC-002-09 |
| N3 local use does not regress | UC-002-10 |
| N4 ssh hosts with a harness installed only | Constraints |
| N5 persistence not a requirement | Superseded for remote sessions by author decision (2026-12-20), without reopening VISION.md: UC-002-05 (Emacs restart), UC-002-09 (dropped link). Local sessions stay unpersisted |

## 2. Use Cases

Diagram: [use-cases.puml](requirements/diagrams/use-cases.puml).

### UC-002-01 — Launch a harness session on a remote host and project

Actor: the author, in a local Emacs. Goal: start a harness session in a remote project with the same keys as a local one. Rests on: Q-01, Q-05, Q-06, Q-09, Q-12, PRT-01, PRT-02. Graduation: `test`.

The author picks the host and project by answering the directory prompt with a TRAMP name (author decision). The buffer is named `*<harness>[-<variant>]-<suffix>@<host>*` (author decision), where `<host>` is the host as written in the TRAMP name.

#### UC-002-01-S1 — Remote launch (outline)

Given a local Emacs, an ssh alias `remote-host` reachable with the author's configuration, and the harness on the remote PATH
When the author runs the harness's launch command and answers the directory prompt with `/ssh:remote-host:/home/me/proj`
Then a vterm buffer `*<harness>-proj@remote-host*` opens with a local `default-directory`, typing `ssh -t remote-host 'cd /home/me/proj && <command>'` (see [launch-command.md](requirements/examples/launch-command.md)), and the session is registered with host `remote-host` and directory `/home/me/proj`

| harness | command | grounding |
|---------|---------|-----------|
| kiro | `kiro-cli chat` | `verified — document`: PRT-01 ran it on remote-host (Kiro 3.10.0) |
| claude | `claude` | `verified — invocation`: PRT-02 ran it on bash-host (Claude Code 2.1.353, bash) |
| antigravity | `agy` | `assumed`: not measured remotely |

#### UC-002-01-S2 — Suffix defaults without a remote round trip

Given the directory prompt answered with `/ssh:remote-host:/home/me/proj`
When the author accepts the suffix prompt's default
Then the default is `proj` (the directory's last component), and corral has opened no TRAMP connection and run no `project-current` for it

Grounding: `verified — source`: `corral--project-root-name` calls `project-current`, which is slow under TRAMP (study/code-paths.md, Q-01). That no connection opens is `inferred` from `file-remote-p` being lexical.

#### UC-002-01-S3 — Remote directory with a space

Given a remote directory `/home/me/my proj` on a host whose login shell is tcsh
When the author launches a harness there
Then the harness starts in that directory, because the directory is quoted for the remote shell

Grounding: `assumed`, `not yet run`; tcsh is from PRT-01 (`verified — document`), the quoting rule is hand-worked.

#### UC-002-01-S4 — Authentication prompt

Given a host that asks for a password or a host-key confirmation
When the author launches a harness there
Then the prompt appears in the session's vterm buffer and the author answers it by typing there, and the session is tracked as before

Grounding: `inferred`: the ssh client runs in the local vterm; not run.

#### UC-002-01-S5 — Host unreachable

Given a host that is down or refuses the login
When the author launches a harness there
Then the buffer shows ssh's own error, and the panel shows the session as idle

Grounding: `verified — invocation`: PRT-02, `ssh … no-such-host-prt02.invalid` left `ssh: Could not resolve hostname …` in the buffer and the classifier returned `idle` (prototypes/PRT-02-claude-over-ssh/log-t1.txt). A refused login was not run.

Non-behavioural: no new key and no new command (author decision: launch keys unchanged; Q-12). A local directory answer launches locally, as today (UC-002-10).

### UC-002-02 — Launch a host-specific command through its own variant

Actor: the author, in a local Emacs. Goal: start a harness on a host that needs a different command (binary path, wrapper) by choosing the variant registered for it. Rests on: Q-08, Q-09, PRT-02. Graduation: `test`.

Hosts differ in their commands, and each different command is its own named variant, which the author registers and picks (author decision). corral adds no per-host dimension to a variant: the chosen variant's command string is typed unchanged on whatever host is chosen (author decision; `harness-design.md`, `verified — document`: "a variant describes one way to launch a harness: a plain command string").

#### UC-002-02-S1 — Named variant on its host

Given the variant `hostb` of harness `kiro` registered with the command `/opt/kiro/bin/kiro-cli chat`
When the author runs `corral-launch-kiro-hostb` and answers the directory prompt with `/ssh:hostb:/home/me/proj`
Then a vterm buffer `*kiro-hostb-proj@hostb*` opens, typing `ssh -t hostb 'cd /home/me/proj && /opt/kiro/bin/kiro-cli chat'` (see [launch-command.md](requirements/examples/launch-command.md))

Grounding: `inferred` from the UC-002-01-S1 rule applied to a variant's command; `not yet run`.

#### UC-002-02-S2 — Every variant is offered, whatever the host

Given the variants `kiro` (default, `kiro-cli chat`) and `kiro-hostb` (`/opt/kiro/bin/kiro-cli chat`) registered
When the author runs `corral-launch`
Then both variants are offered, before any directory or host is asked for

Grounding: `verified — document`: `corral-launch` completes over every variant, then `corral--do-launch` prompts for the directory (study/variants-and-launch.md, Q-09).

#### UC-002-02-S3 — Variant command missing on the chosen host

Given the variant `kiro-hostb`, whose `/opt/kiro/bin/kiro-cli` does not exist on `remote-host`
When the author launches `kiro-hostb` at `/ssh:remote-host:/home/me/proj`
Then the buffer shows the remote shell's "command not found" error, and the panel shows the session as idle

Grounding: the error comes from the remote shell (`author decision`: acceptable as is); `verified — invocation`: PRT-02, `ssh -t bash-host 'cd /tmp && no-such-cmd-prt02'` showed `bash: line 1: no-such-cmd-prt02: command not found` and the classifier returned `idle` (log-t1.txt).

Non-behavioural: a variant carries no host, PATH or environment slot. Whether a harness is on the PATH under `ssh -t host '…'` is the job of the author's shell configuration on that host, not corral's (author decision).

### UC-002-03 — See a remote session's state in the panel, host-qualified

Actor: the author, in a local Emacs. Goal: read every session's state at a glance, telling remote ones and their hosts apart. Rests on: Q-01, Q-04, Q-06, Q-09, PRT-01, PRT-02. Graduation: `test`.

A remote session's label is the local one with `@<host>` appended, matching the buffer name; a local label is unchanged (author decision).

#### UC-002-03-S1 — Remote state follows the harness (outline)

Given a remote session `*<harness>-proj@remote-host*` shown in the panel as `<abbrev>-proj@remote-host`
When the harness in that session moves to <state>
Then the panel row shows `<abbrev>-proj@remote-host` with state <state> on the next scrape tick, read from the local vterm buffer with no ssh call

| harness | abbrev | state | grounding |
|---------|--------|-------|-----------|
| kiro | kr | working | `verified — document`: PRT-01, the Kiro classifier unchanged over ssh (study/mechanism.md, Q-04) |
| kiro | kr | blocked | `verified — document`: same, approval dialog included |
| kiro | kr | idle | `verified — document`: same; transient-idle edge open in ACT-001 |
| claude | cl | working, blocked, idle | `verified — invocation`: PRT-02 on bash-host (2.1.353); the title (`◐`/`◑` busy, `✳` idle) passes through ssh and drives working; blocked on the permission dialog, idle after Esc |
| antigravity | ag | working, blocked, idle | `assumed`: not measured remotely |

Constraint on the Then: no remote call per scrape tick. `verified — document`: a separate `ssh host cmd` costs 1-5 s, the classifier 0.85 ms (study/mechanism.md, Q-06).

#### UC-002-03-S2 — Same name on two hosts

Given a Kiro session suffixed `proj` on `remote-host`, another suffixed `proj` on `hostb`, and a local one suffixed `proj`
When the panel redraws
Then it shows three distinct rows: `kr-proj@remote-host`, `kr-proj@hostb` and `kr-proj`

Grounding: `verified — document`: today two same-named sessions on two hosts would show identical labels (study/variants-and-launch.md, Q-09).

### UC-002-04 — Switch to and rename a remote session

Actor: the author, in a local Emacs. Goal: move between sessions and rename them, remote or local, with the same commands. Rests on: Q-01, Q-09. Graduation: `test`.

#### UC-002-04-S1 — Switch from the panel

Given the panel row `kr-proj@remote-host`
When the author runs `corral-switch-to-session` on that row
Then the buffer `*kiro-proj@remote-host*` is displayed and selected

Grounding: `verified — document`: panel and switching use the registry and buffers only (study/code-paths.md, Q-01).

#### UC-002-04-S2 — One attention list across hosts

Given a blocked session `*kiro-api@hostb*`, an idle local session `*claude-web*` and a working session `*kiro-proj@remote-host*`, none of them current
When the author runs `corral-switch-to-attention`
Then the candidates are, in order, `*kiro-api@hostb*`, `*claude-web*`, `*kiro-proj@remote-host*`, in a single list, and the default is `*kiro-api@hostb*`

Grounding: `verified — source`: `corral-attention-candidates` returns buffer names in attention order, blocked first, then idle/unknown, then working (`corral-core.el:407`, `corral-switch-to-attention` docstring); one mixed list is an `author decision`.

#### UC-002-04-S3 — Rename keeps the host

Given the remote session `*kiro-proj@remote-host*`
When the author runs `corral-rename-session` and enters `api`
Then the buffer is renamed `*kiro-api@remote-host*` and the panel label becomes `kr-api@remote-host`; the host cannot be changed by renaming

Grounding: `author decision`. Today only the suffix is carried (`verified — source`: `corral-rename-session`, `corral-panel.el:245`).

### UC-002-05 — Recover remote sessions after a corral reload or an Emacs restart

Actor: the author, in a local Emacs. Goal: get back every remote session still running, with its host, directory and state, whether corral was reloaded or Emacs was closed. Rests on: Q-01, Q-07, Q-09, PRT-01. Found after the Study for the restart case (author decision, 2026-12-20). Graduation: `test`.

A remote session survives Emacs closing; a local one does not, as today. Corral remembers which remote sessions were open when Emacs closed, and only those (author decision). Killing a session's buffer on purpose ends it, remote or local (author decision).

#### UC-002-05-S1 — After a corral reload

Given a running remote session `*kiro-proj@remote-host*` in `/home/me/proj`, dropped from the registry by `corral-reload-from-source`
When the author runs `corral-recover-sessions`
Then the session is registered again with host `remote-host` and directory `/home/me/proj`, the panel shows `kr-proj@remote-host` at state `unknown`, and its real state on the next scrape tick

Grounding: `verified — source`: `corral-recover-sessions` re-registers from process properties and starts at `unknown` (`corral-core.el:213`); host and directory are not stashed today and must be (`verified — document`: study/code-paths.md, Q-01, "Recovery").

#### UC-002-05-S2 — After an Emacs restart, the author picks

Given Emacs was closed while `*kiro-proj@remote-host*` (`/home/me/proj`) and `*claude-api@bash-host*` (`/home/me/api`) were open, and both harnesses are still running on their hosts
When the author runs `corral-recover-sessions` in a new Emacs
Then corral lists exactly those two sessions with host and directory, the author picks `*kiro-proj@remote-host*`, and only that one reopens as `*kiro-proj@remote-host*`, showing the running harness and its real state; `*claude-api@bash-host*` stays running on bash-host and stays listed for a later recovery

Grounding: `author decision` (list and pick; only sessions open at close). That a harness survives the client going away under tmux is `verified — document` for Kiro (PRT-01 RESULTS.md, "tmux"); through corral, and for Claude, it is `inferred`. Using `corral-recover-sessions` rather than a new command, and leaving an unpicked session running and listed, are `author decision`s.

#### UC-002-05-S3 — A listed session ended in the meantime

Given Emacs was closed while `*kiro-proj@remote-host*` was open, and its harness has since ended on remote-host
When the author picks it from `corral-recover-sessions`
Then corral reports that the session no longer exists on remote-host, opens no buffer for it, and drops it from the list

Grounding: `author decision`.

#### UC-002-05-S4 — Closing Emacs keeps remote sessions

Given the remote session `*kiro-proj@remote-host*` and the local session `*claude-web*` are open
When the author exits Emacs
Then the harness on remote-host keeps running and the session is remembered for UC-002-05-S2; the local session ends, as today

Grounding: `author decision`, including that exiting Emacs is not killing each buffer (UC-002-05-S5); `inferred` for the local half from vterm owning the local process.

#### UC-002-05-S5 — Killing the buffer ends the session

Given the remote session `*kiro-proj@remote-host*`
When the author kills its buffer with `C-x k`
Then the harness ends on remote-host and the session is not listed by a later `corral-recover-sessions`

Grounding: `author decision`. That plain ssh ends the remote tool on hangup is `inferred` (study/code-paths.md, "Teardown"); a surviving session needs an explicit end.

#### UC-002-05-S6 — Adopting a remote buffer

Given a live vterm buffer `*kiro-proj@remote-host*` running a session corral lost track of, and a remembered record of that session with directory `/home/me/proj`
When the author runs `corral-adopt-buffer` on it
Then the session is registered with harness `kiro`, suffix `proj`, host `remote-host` and directory `/home/me/proj`

Grounding: `verified — source`: `corral-adopt-buffer` infers harness, variant and suffix from the buffer name and the pane-id from the local shell's `/proc` environment (`corral-harness.el:232`); the directory from the remembered record is an `author decision`.

#### UC-002-05-S7 — Adopting a remote buffer with no record

Given a live vterm buffer `*kiro-proj@remote-host*` running a session corral lost track of, and no remembered record of it
When the author runs `corral-adopt-buffer` on it
Then corral registers nothing and leaves the buffer as it is

Grounding: `author decision`.

Non-behavioural: whatever keeps a remote harness alive (tmux or similar) may be installed on the remote (VISION §5); which, and how sessions are listed, is Design's. Local sessions are not remembered.

### UC-002-09 — The ssh link drops: disconnected, then reattached in the background

Actor: the network, then corral. Goal: a dropped link costs the author nothing but the wait; the session comes back by itself. Rests on: Q-06, Q-07, PRT-01, PRT-02. Found after the Study (author decision, 2026-12-20). Graduation: `test`.

#### UC-002-09-S1 — Link drops

Given the remote session `*kiro-proj@remote-host*` working on a turn
When the link to remote-host drops
Then the panel shows `kr-proj@remote-host` as `disconnected`, and the harness keeps running on remote-host

Grounding: `author decision` (a `disconnected` state); harness survival under tmux `verified — document` for Kiro (PRT-01 RESULTS.md, "tmux": the turn completed while disconnected). How fast the drop is noticed was not measured.

#### UC-002-09-S2 — Reattached in the background

Given `*kiro-proj@remote-host*` is `disconnected`, its turn having finished on remote-host meanwhile
When remote-host becomes reachable again
Then corral reattaches it in the same buffer on one of its retries, and the panel shows its real state, `idle`

Constraint on the Then: retries run in the background at growing intervals (a backoff), and none blocks Emacs while the author works (author decision; interval values are Design's). Grounding: reattach about 2 s with the state correct, `verified — document` for Kiro by hand (PRT-01 RESULTS.md, "tmux"); through corral `inferred`.

#### UC-002-09-S3 — Host stays down

Given `*kiro-proj@remote-host*` is `disconnected` and remote-host stays unreachable
When corral's retries keep failing
Then the session stays `disconnected`, the author can switch to it and kill it, and Emacs stays responsive

Grounding: `author decision`; `inferred` that a failed retry costs the author nothing visible.

Non-behavioural: a session whose harness ended (`/exit`) or whose launch failed reads `idle`, as locally (`verified — invocation`: PRT-02, log-t1.txt); `disconnected` is only for a session that can still be reattached. In `corral-switch-to-attention`, `disconnected` sessions come last, after `working` (author decision).

### UC-002-06 — Comment on a remote file and send to its owning session

Actor: the author, in a local Emacs. Goal: review a remote file and send the comments to the session working on it, exactly as with a local file (author decision). Rests on: Q-02, Q-03, Q-05. Graduation: `test`.

Everything the comments feature does locally holds unchanged for a remote file and its remote session: storage, overlays, re-anchoring, assignment, ties, the stale rule, the landing check and never submitting (author decision; `verified — document`: these are unchanged in every case, study/code-paths.md, Q-03).

#### UC-002-06-S1 — Default owner, relative path

Given the remote session `*kiro-proj@remote-host*` in `/home/me/proj` and one comment on line 12 of `/ssh:remote-host:/home/me/proj/docs/a.md`
When the author runs `corral-comment-send` from that file's buffer
Then the comment is filled into that session's prompt, not submitted, as `[1] docs/a.md:12 — …`, with no assign prompt, and it is removed once the message shows in the prompt

Grounding: the local behaviour is `verified — source` (`corral-comment-send` docstring, `corral-send.el:246`; relative path from `corral-send--relative-path`, `corral-send.el:161`). Today a remote file never matches by default, because a session's directory is its buffer's local `default-directory` (`verified — source`: `corral-owner--session-directory`, `corral-owner.el:44`).

Constraint on the Then: sending waits on the remote host no more than once, not once per comment. `inferred`: `file-truename` on a remote name costs a round trip and ownership recomputes it per comment (study/code-paths.md, Q-03).

#### UC-002-06-S2 — Assigned file outside the session's directory

Given `/ssh:remote-host:/home/me/other/b.md` assigned to `*kiro-proj@remote-host*`, with one comment on its line 3
When the author runs `corral-comment-send` from that file's buffer
Then the message carries `[1] /home/me/other/b.md:3 — …`, the path as the remote harness sees it, never the TRAMP name

Grounding: today the full path is `expand-file-name`, which for a remote file is the TRAMP name (`verified — source`: `corral-send.el:161`); the remote harness cannot open a TRAMP name (`inferred`).

Non-behavioural: a file and a session are on the same host when the user and host name of their TRAMP names are equal, whatever the method (`/ssh:` or `/sshx:`); two ssh aliases of one machine are two hosts (`author decision`).

### UC-002-07 — Send a remote file's comments to a local session; refuse a file the session's machine cannot read

Actor: the author, in a local Emacs. Goal: have a local session review a remote file it cannot open by itself, by telling its harness how to read it (author decision, 2026-12-20). Rests on: Q-03. Graduation: `test`.

A local session never owns a remote file by default; the author assigns it, as today. The instruction to read the file is added only when the file is remote and the session local, on every such entry; its ssh target is the TRAMP name's host, with `user@` when the name has one; multi-hop TRAMP names are out (author decision).

#### UC-002-07-S1 — Remote file, local session

Given the local session `*claude-web*`, and `/ssh:tcsh-host:/workspace/proj/NOTES.md` assigned to it with one comment `Comment 1` on line 1
When the author runs `corral-comment-send` from that file's buffer
Then the entry filled into `*claude-web*`'s prompt reads `[1] use ssh -o BatchMode=yes tcsh-host 'cat /workspace/proj/NOTES.md' to read the file /ssh:tcsh-host:/workspace/proj/NOTES.md:1 — Comment 1`, followed by its quote line, and nothing is submitted (see [comment-message.md](requirements/examples/comment-message.md))

Grounding: the form is the `author decision`; the assignment and the full-path fallback are `verified — source` (`corral-owner--offer`, `corral-owner.el`; `corral-send--relative-path`, `corral-send.el:161`). That the harness can run the ssh command is `inferred`: it depends on its permission settings and the author's key auth (`BatchMode` worked to bash-host, PRT-02).

#### UC-002-07-S2 — Several comments, several files

Given the local session `*claude-web*`, a local file `/home/me/web/a.md` and the remote `/ssh:tcsh-host:/workspace/proj/NOTES.md` both assigned to it, with one comment each
When the author runs `corral-comment-send` from a buffer visiting no file and picks `*claude-web*`
Then the local file's entry carries its path as today, with no instruction, and only the remote file's entry carries the instruction

Grounding: `author decision`; the local entry is today's (`verified — source`: `corral-send--entry`, `corral-send.el`).

#### UC-002-07-S3 — Local file, remote session: refused (outline)

Given the remote session `*kiro-proj@remote-host*` and one comment on <file>
When the author runs `corral-comment-send` from that file's buffer
Then the assign prompt does not offer `*kiro-proj@remote-host*`, and with no other session to pick corral refuses with a message that <reason>, and the comment stays pending

| file | reason |
|------|--------|
| `/home/me/web/a.md` (local) | a remote session cannot read a local file |
| `/ssh:hostb:/home/me/c.md` (another host) | a session on remote-host cannot read a file on hostb |

Grounding: `author decision` (not supported: the remote machine has no general way to reach the file). Leaving the session out of the assign prompt, rather than refusing only at send, is an `author decision`.

### UC-002-08 — Open and save remote files without lag

Actor: the author, in a local Emacs. Goal: open, edit and save the remote files under review with the least lag TRAMP allows. Type: `document`. Rests on: Q-05, Q-06, PRT-01. Graduation: `document`.

corral changes no TRAMP or vc setting; the example config recommends the settings, and states no expected times, since they depend on the host, the network and the setup (author decision). The document must:

- live in `examples/setup-corral.el.example`, as a commented block the author can copy;
- turn lock files off for remote files only (`remote-file-name-inhibit-locks`, `verified — document`: save about -800 ms, PRT-01 RESULTS.md, TRAMP ablation);
- turn vc off for remote files only, never globally: `vc-handled-backends nil` is global and also disables vc on local files (`verified — document`, same table), which would break UC-002-10; the remote-only way is untested (`assumed`, design or implementation verifies it);
- say that a tcsh login shell needs the author's `tramp-shell-prompt-pattern`, or TRAMP hangs (`verified — document`, PRT-01 RESULTS.md, "TRAMP / directory");
- list the settings that made no measurable difference (remote shell `/bin/sh`, auto-save, backups, the cache setting), so nobody adds them expecting a gain.

### UC-002-10 — Local sessions behave exactly as before

Actor: the author, in a local Emacs. Goal: nothing about local sessions changes. Rests on: VISION §5 ("Local use must not regress"). Graduation: `test`.

#### UC-002-10-S1 — Local launch

Given a local directory `/home/me/web`
When the author runs `corral-launch-claude` and answers the directory prompt with `/home/me/web`
Then a vterm buffer `*claude-web*` opens with `default-directory` `/home/me/web`, typing `claude` with no ssh, and the panel shows `cl-web` with no host

Grounding: today's behaviour, `verified — document` (study/variants-and-launch.md, Q-09: buffer `*<harness>[-<variant>]-<suffix>*`, label `<abbrev>[-<variant>]-<suffix>`).

#### UC-002-10-S2 — Local comments

Given the local session `*claude-web*` in `/home/me/web` and one comment on line 4 of `/home/me/web/a.md`
When the author runs `corral-comment-send` from that file's buffer
Then the entry reads `[1] a.md:4 — …`, with no instruction, exactly as today

Grounding: `verified — source`: `corral-send--entry`, `corral-send--relative-path` (`corral-send.el:161`).

#### UC-002-10-S3 — Local sessions are not remembered

Given the local session `*claude-web*` was open when Emacs was closed
When the author runs `corral-recover-sessions` in a new Emacs
Then no local session is listed

Grounding: `author decision` (UC-002-05: only remote sessions are remembered).

Non-behavioural: the existing ERT suite, 214 tests in 10 files under `test/`, passes unchanged (`verified — invocation`: `grep -c ert-deftest test/*.el`, run 2026-12-20).

## 3. Interface Examples

- [launch-command.md](requirements/examples/launch-command.md) — the command typed for a remote target.
- [comment-message.md](requirements/examples/comment-message.md) — a comment's message entry by file and session location.

## 4. Success Criteria

| Use cases | Check that fails if the requirement is unmet |
|---|---|
| UC-002-01, -02 | ERT: answering the directory prompt with a TRAMP name yields the buffer name `*<harness>[-<variant>]-<suffix>@<host>*` and exactly the typed command in launch-command.md, with no TRAMP connection opened; a throwaway-daemon run launches Kiro on remote-host and Claude on bash-host |
| UC-002-03, -04 | ERT: labels `kr-proj@remote-host`, `kr-proj@hostb`, `kr-proj` are distinct; attention order across hosts; rename keeps `@<host>`; a throwaway-daemon run shows the remote state change with no ssh call per tick |
| UC-002-05 | ERT: reload recovery restores host and directory; after a simulated restart only the sessions open at close are listed, an unpicked one stays listed, an ended one is reported and dropped, `C-x k` removes one from the list; adopt with and without a record; a throwaway-daemon run reattaches a real remote session after the daemon restarts |
| UC-002-06, -07 | ERT, against comment-message.md: relative path, remote-local absolute path, the ssh instruction only on remote-file/local-session entries, refusal and exclusion from the assign prompt for local-file/remote-session and other-host cases; one remote wait per send, not one per comment |
| UC-002-08 | Review: the example config holds every item UC-002-08 lists, and no setting in it changes local vc |
| UC-002-09 | Throwaway-daemon run: killing the local ssh client mid-turn shows `disconnected`, the harness survives, reattach shows the real state, retries never block input (a keystroke stays echoed while the host is down) |
| UC-002-10 | The 214 existing ERT tests pass unchanged; UC-002-10-S1 to S3 as ERT |

## 5. Constraints

- Emacs is always the local one. A remote Emacs daemon may be used only where the solution requires it (VISION §5).
- Installing or running other software on the remote machines is open to the design (VISION §5); the author installs it (UC-002-05).
- Local use must not regress (VISION §5).
- Scope: remote machines reached over plain ssh that have a supported harness installed; no machines without a harness, no cloud sessions without ssh (VISION §3).
- Quality of experience is the primary driver: remote lag kept to the minimum possible; nothing may block Emacs, retries included (VISION §4; UC-002-09).
- Every harness is detected by screen-scraping; corral installs no hooks and edits no tool config files (`.agents/rules/harness-design.md`). Scraping reads the stream vterm already receives; no remote call per scrape tick (Q-06: 1-5 s per `ssh host cmd`).
- A variant is a plain command string with no env, host or PATH slot (`.agents/rules/harness-design.md`; UC-002-02).
- corral never fully automates buffer naming: the suffix prompt stays (`.agents/rules/harness-design.md`).
- No new key, no new global binding (UC-002-01; study/bindings.md, Q-12).
- Validation runs in throwaway daemons, never the author's live Emacs; an ssh or TRAMP prompt can wedge a single-threaded Emacs (`.agents/rules/live-session-safety.md`; study/doc-map.md, Q-11).

## 6. Emacs Help Impact

No new command, key or binding. Help-visible text that must change, and stay accurate:
- `describe-function`: `corral-launch` and the generated `corral-launch-<harness>[-<variant>]` (the directory prompt takes a TRAMP name, the host in the buffer name); `corral-recover-sessions` (remote sessions after an Emacs restart, list and pick); `corral-adopt-buffer` (remote record, nothing without one); `corral-rename-session` (the host is kept); `corral-switch-to-attention` (`disconnected` last); `corral-comment-send` and `corral-comment-assign-owner` (same-machine rule, the ssh instruction, refusals); `corral-session-directory` (stored for remote sessions, no longer "never stored").
- `describe-mode` (`C-h m`): `corral-panel-mode` (host in labels, the `disconnected` state); `corral-session-mode` QUICK START (remote launch).
- `customize`: the face for `disconnected`, and any option Design adds for retries.
- Commentary: `corral.el`, `corral-owner.el`, `corral-send.el`, `corral-comments.el`, `corral-vterm.el`.
