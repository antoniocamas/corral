# Launch command for a remote target

Source form: study/mechanism.md, PRT-01 ran `ssh -t host 'cd dir && kiro-cli chat'` on remote-host (login shell tcsh) with Kiro 3.10.0.

Rule (worked by hand, `not yet run`; implementation verifies):

| Directory prompt answer | Parsed host | Parsed remote dir | Command typed into the local vterm |
|---|---|---|---|
| `/ssh:remote-host:/home/me/proj` | `remote-host` | `/home/me/proj` | `ssh -t remote-host 'cd /home/me/proj && kiro-cli chat'` |
| `/ssh:remote-host:/home/me/my proj` | `remote-host` | `/home/me/my proj` | `ssh -t remote-host 'cd '\''/home/me/my proj'\'' && kiro-cli chat'` — the directory is shell-quoted for the remote login shell, which may be tcsh |
| `/ssh:hostb:/home/me/proj`, variant `kiro-hostb` = `/opt/kiro/bin/kiro-cli chat` | `hostb` | `/home/me/proj` | `ssh -t hostb 'cd /home/me/proj && /opt/kiro/bin/kiro-cli chat'` — the variant's command is typed unchanged (UC-002-02) |
| `/ssh:remote-host:~/proj` | `remote-host` | `~/proj` | `ssh -t remote-host 'cd ~/proj && kiro-cli chat'` — tilde must expand on the remote, so it is left unquoted (`not yet run`, quoting rule open for design) |
