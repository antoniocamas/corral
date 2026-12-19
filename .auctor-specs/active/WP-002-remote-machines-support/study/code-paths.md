# Code paths: what assumes a local session (Q-01, Q-03)

Searched: every `.el` at the repo root, `docs/architecture.md` and the harness rules, for executable lookup, process calls, `file-truename`, `default-directory`, `project-*`, `/proc` and TRAMP/ssh handling. Result: the package has no `executable-find`, `shell-command`, `call-process`, `process-lines`, `getenv`, `file-remote-p` or TRAMP call anywhere, and no existing remote handling. Local assumptions are few and concentrated. Classifier bodies were not read for host or cwd text (unverified).

## Q-01: verdict per capability

| Capability | Verdict | What changes |
|---|---|---|
| Scrape and classification (`corral-scrape--tick`, classifiers) | unchanged | Reads vterm buffer text only. Re-verify each harness over ssh (the evidence-based rule). |
| Title capture (`corral--vterm-record-title`) | unchanged | A remote shell or ssh prompt could overwrite a harness title; matters most for Claude, whose working signal is the title. `inference`. |
| Prompt fill and send (`corral-send--deliver`, `corral--vterm-fill`) | unchanged | Bracketed paste into the local vterm. `corral-send--landing-timeout` (20 s) may need tuning under latency. |
| Panel, switching, rename | unchanged | Registry and buffers only. A host in the label is optional (see variants-and-launch.md). |
| Teardown | unchanged | Killing the buffer kills the local ssh client; the remote tool ends on hangup. `inference`. |
| Launch: directory prompt (`corral--do-launch`) | adapt | `read-directory-name` already accepts a TRAMP name. The host and remote cwd must come from it or a host step. |
| Launch: spawn (`corral--vterm-spawn`) | adapt | Pass a LOCAL directory so vterm starts a local shell; the remote cwd travels inside the command. Whether vterm would try a remote shell from a TRAMP `default-directory` was not tested. `CORRAL_PANE_ID` stays in the local environment and does not reach the remote. |
| Launch: typing the command (`corral--vterm-send-command`) | adapt | A fixed 0.3 s timer types one string and waits for nothing, so the command must be self-contained, for example `ssh -t host 'cd dir && tool'` (the form PRT-01 ran on remote-host). Variants are plain strings with no host or cwd slot. |
| Launch: project name (`corral--project-root-name`) | adapt | Calls `project-current` under a TRAMP directory: slow and may prompt. Skip it for remote targets or accept the latency. |
| Session directory (`corral-session-directory`, `corral-owner--session-directory`) | replace | Both derive the directory from the buffer's `default-directory`, which is local for an ssh vterm. A remote session's directory must be stored, which contradicts the docstring's "never stored". Two copies of the same logic. |
| Recovery (`corral--register`, `corral-recover-sessions`) | adapt | The host and cwd are not stashed on the process; they must be stashed with `process-put` and restored. |
| `corral-adopt-buffer`, `corral--process-environ-value` | unchanged | Reads the local shell's `/proc` environment, which holds `CORRAL_PANE_ID`. |
| ssh exit | unknown | The local shell stays alive, so the session stays tracked; the state the classifier gives for a bare shell is not known, and there is no process sentinel. |

## Q-03: comment send

Path today: `corral-comment-send` -> `corral-send--target` (the file's owner via `corral-owner-ensure`, or a choice among sessions with pending comments) -> `corral-send--pending-for` (comments the session owns, not stale) -> `corral-send--message` (a path, line and text per comment) -> `corral-send--deliver` (fills the prompt, never submits, removes comments after the landing check).

Ownership (`corral-owner-of-file`) is the most specific stored assignment, else the deepest live session whose real directory is a string prefix of the file's `file-truename`; equal depth is a tie. The message path (`corral-send--relative-path`) is relative to the session directory when inside it, else `expand-file-name`.

| Case | What breaks |
|---|---|
| Remote file, remote session, same host | Default ownership never matches, because the session directory is local; the user gets the assign prompt every time. Manual assignment works lexically. Fix: store the session's remote directory (TRAMP form). Compare host and user, not just a string prefix, since the same host can appear as ssh, sshx, scp or an alias. A relative path is valid for the remote agent; the fallback absolute path would be a TRAMP name the agent cannot read, so send `file-local-name`. |
| File on another host | Nothing checks the host today. Ownership must require the same host. `corral-send--relative-path` has no valid answer; refuse or warn. `corral-owner--assign` lets the user assign any path to any session, unchecked. |
| Local file, remote session | The session's local `default-directory` makes `corral-owner-default` claim local files under the launch directory, and the sent relative path means nothing on the remote. A remote session must not default-own local files. |

Unchanged in every case: comment storage, overlays, re-anchoring, and the send mechanics.
Unknown: whether `corral-owner--levels` ends cleanly at a TRAMP root. Inference: `file-truename` on a remote name costs a round trip, and ownership recomputes it per comment.
