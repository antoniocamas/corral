# Variants and launch (Q-08, Q-09, Q-10)

## Q-08: variant inventory
Harnesses (detection only, all scrape): `claude` (command `claude`), `kiro` (command `kiro-cli chat`), `antigravity` (command `agy`). A variant is a plain command string in `corral--variants`, keyed by harness and variant name; `corral-harness-add-variant` registers it and creates `corral-launch-<harness>[-<variant>]`. No named variants ship in the repo; the author's own variants live in a config outside the repo (unknown). There is no env slot on a variant, by rule (`harness-design.md`).

Assumptions the code makes today, each a per-host difference once remote:
- Binary path: none is absolute; the interactive local shell's PATH decides. On a remote, PATH depends on how ssh starts the command (PRT-01 found `kiro-cli` on PATH over `ssh -t host 'cd dir && kiro-cli chat'` on remote-host; other hosts unmeasured).
- Wrapper scripts: a variant may be a user wrapper that exists on only some hosts, so one name could mean different commands per host.
- Environment: only `CORRAL_PANE_ID`, injected locally; it does not reach the remote and scraping does not need it.
- Version: detection is pinned (Claude 2.1.296, Kiro rules from herdr with a re-verify caveat, Antigravity v1.2.12); hosts may differ. Only Kiro 3.10.0 on remote-host was measured.
- Login shell: remote-host runs tcsh; the typed command must survive it.
- Working directory: must be passed in the command, since the vterm keeps the local directory.

Consequence: detection is host-independent (it reads the local screen), so only launch is host-dependent, which matches the harness/variant split.

Other users of the launch and session code: panel, attention switching, recovery and adoption, the scrape timer, and comment ownership and send. Cloud sessions and non-vterm launchers do not exist in the code. No variants beyond the prompting case for launchers; the list above is the inventory.

## Q-09: launch UI and naming today
`corral-launch` (completing-read over every variant) and `corral-launch-map` (a letter per harness, `l` for the chooser) both end in `corral--do-launch`, which prompts for a directory and then a suffix defaulting to the project or directory name. There is no host prompt and no project picker. Buffer name `*<harness>[-<variant>]-<suffix>*` (made unique by Emacs); `corral--infer-session-info` parses it back. Panel label `<abbrev>[-<variant>]-<suffix>`, with state and elapsed time on line two, no directory or host. Two same-named sessions on two hosts would show identical panel labels. `corral-rename-session` and recovery carry only the suffix.

To add a host, these need the same host-aware shape: `corral--session-buffer-name`, `corral--infer-session-info`, `corral--panel-label`, the process properties in `corral--register` and `corral-recover-sessions`.

How the user picks a host and a project is a requirement, decided in the requirements phase. Inputs for it: `read-directory-name` already takes a TRAMP path, and nothing in the repo lists hosts (`~/.ssh/config` or TRAMP completion are the candidate sources, `inference`).

## Q-10: prior art
The repo says nothing about remote handling, by herdr or anyone: `docs/inspiration.md` covers only herdr's detection engine, manifests and principles. `ssh|tramp|remote|host` hits in the repo are git remotes and one prompt fixture. WP-001 marked TRAMP sessions out of scope. No web research was done, so whether other tools (ssh-oriented vterm packages, TRAMP-based agent packages) already solve this is unknown. Carried forward.
