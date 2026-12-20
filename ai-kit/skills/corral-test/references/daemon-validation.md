# Validating a change against a live Emacs

The safety constraint — never run against the author's daily-driver
Emacs — lives in `.agents/rules/live-session-safety.md`. Read it first;
this is the *how*, that is the *why and the boundary*.

Validate against an isolated throwaway daemon:

```sh
scripts/daemon-validate.sh '(corral-harness-get (quote kiro))'
scripts/daemon-validate.sh path/to/checks.el
```

The script starts a fresh daemon, confirms it is reachable (retrying,
since a fresh `--daemon` often races and no-ops on the first attempt),
evaluates the form, and force-kills the daemon on exit. It is
disposable.

## Return values, not printed output

`princ`/`message` output does NOT come back through `emacsclient
--eval` — the daemon writes it to its own stdout, and you get an empty
string. A validation form must **return** what it wants seen.

- A bare form: its value is returned directly.
- A file of forms: it must set `corral-validate-result` to a string;
  the script returns that. Accumulate check lines into it, e.g.:

```elisp
(setq corral-validate-result
      (concat (format "harness: %S\n" (and (corral-harness-get 'kiro) t))
              (format "classify idle: %S\n"
                      (corral-kiro--classify "> ask a question or describe a task"))))
```

Only touch the real session for a step that genuinely needs the
author's live confirmation, and only after the change is verified in
isolation here.

## Two different needs: verify in isolation vs. diagnose live

The daemon above **verifies a change** before it lands. A separate,
rarer need is **diagnosing a session that misbehaves in the live
Emacs** when the code on disk looks correct — e.g. scrape tracking has
frozen. Isolation cannot answer that: the fault is in the running
session's state (is `corral-scrape--timer` actually live in
`timer-list`, are the load-time hooks on `corral-session-change-hook`,
does each session's recorded `:state` match a fresh classify), not in
the source.

Prefer to make such a break impossible to miss in isolation instead —
`corral-scrape-test-wiring-invariants-hold-after-register` asserts the
timer-and-hook wiring so a regression fails ERT, not a live session.
When a live look is genuinely unavoidable, it is bound by
`.agents/rules/live-session-safety.md`.

## Remote sessions

A remote check needs a daemon the author can see, since ssh prompts and
harness screens are read by eye. `scripts/daemon-validate.sh` loads
corral before it evaluates anything, so start this daemon by hand, binding
`corral-remote-sessions-file` to a temp file first. Without that binding
the daemon reads and rewrites the author's remembered sessions.

```sh
tmp=$(mktemp -d)
emacs -Q --daemon=corral-remote \
  --eval "(setq corral-remote-sessions-file \"$tmp/sessions.eld\")" \
  --eval "(progn (package-initialize) (add-to-list 'load-path \"$PWD\") (require 'corral))"
emacsclient -c -s corral-remote
```

To simulate a restart, kill this daemon and start another with the same
`$tmp`. Afterwards, check that the author's own
`corral-remote-sessions.eld` in `user-emacs-directory` is unchanged or
absent, then `pkill -9 -f daemon=corral-remote`.

- Hosts: one with a tcsh login shell and one with bash, each with tmux
  installed by the author and key authentication working
  (`ssh -o BatchMode=yes HOST true` exits 0). Test both: a tcsh
  login shell changes quoting and needs the TRAMP prompt pattern below.
- A tcsh host needs the author's `tramp-shell-prompt-pattern` (see the
  TRAMP block in `examples/setup-corral.el.example`) before any remote
  file is opened, or TRAMP hangs the daemon.
- Simulate a dropped link by killing the local ssh client:
  `pkill -f 'ssh -t HOST'`. The harness keeps running under tmux on the
  host. Blocking the host's network is a separate step that needs the
  author's agreement.
- Inspect or clean up the host side with `tmux -L corral ls` and
  `tmux -L corral kill-session -t NAME`, run on the host.
