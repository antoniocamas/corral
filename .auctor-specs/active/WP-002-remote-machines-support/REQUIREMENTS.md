# Requirements — WP-002-remote-machines-support

## 1. Use Case Audit

Component: corral's launch, tracking and comment-send for harness sessions. Variants (study/variants-and-launch.md, Q-08): harnesses `claude`, `kiro`, `antigravity`; named launch variants (plain command strings); hosts reached over plain ssh, each with its own binary path, wrapper, version and login shell.

Covered: remote sessions in a local vterm running ssh (mechanism per PRT-01), remote files through TRAMP, parity with every local capability.
Not covered: machines without a harness; cloud sessions with no ssh; any capability corral lacks locally; sessions surviving a dropped link (a design decision, not a requirement).

| Need (VISION.md) | Use cases |
|---|---|
| N1 remote sessions behave as local ones | UC-002-01 to UC-002-07, UC-002-09 |
| N2 minimum lag | UC-002-01, UC-002-03, UC-002-08 |
| N3 local use does not regress | UC-002-10 |
| N4 ssh hosts with a harness installed only | Constraints |
| N5 persistence not a requirement | Constraints |

## 2. Use Cases

### UC-002-01 — Launch a harness session on a remote host and project

Actor: the author, in a local Emacs. Goal: start a harness session in a remote project with the same keys as a local one. Rests on: Q-01, Q-05, Q-06, Q-09, Q-12, PRT-01. Graduation: `test`.

The author picks the host and project by answering the directory prompt with a TRAMP name (author decision). The buffer is named `*<harness>[-<variant>]-<suffix>@<host>*` (author decision), where `<host>` is the host as written in the TRAMP name.

#### UC-002-01-S1 — Remote launch (outline)

Given a local Emacs, an ssh alias `remote-host` reachable with the author's configuration, and the harness on the remote PATH
When the author runs the harness's launch command and answers the directory prompt with `/ssh:remote-host:/home/me/proj`
Then a vterm buffer `*<harness>-proj@remote-host*` opens with a local `default-directory`, typing `ssh -t remote-host 'cd /home/me/proj && <command>'` (see [launch-command.md](requirements/examples/launch-command.md)), and the session is registered with host `remote-host` and directory `/home/me/proj`

| harness | command | grounding |
|---------|---------|-----------|
| kiro | `kiro-cli chat` | `verified — document`: PRT-01 ran it on remote-host (Kiro 3.10.0) |
| claude | `claude` | `assumed`: not measured remotely (study/blind-spots.md) |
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
Then the buffer shows ssh's own error, and the panel does not report the session as working

Grounding: `assumed`: the state the classifier gives a bare shell after ssh exits is unknown (study/code-paths.md, "ssh exit").

Non-behavioural: no new key and no new command (author decision: launch keys unchanged; Q-12). A local directory answer launches locally, as today (UC-002-10).

## 3. Interface Examples

- [launch-command.md](requirements/examples/launch-command.md) — the command typed for a remote target.
