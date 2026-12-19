# Blind spots (Q-13)

What this Study cannot reveal, and which answers are inferred rather than measured.

Measured once, on one host (remote-host, Kiro 3.10.0, Linux, tcsh): everything in mechanism.md. Not measured:
- Claude Code and Antigravity over ssh. Claude's working signal is the terminal title, which a remote shell or ssh could overwrite.
- Any other host, shell or harness version.
- A real network outage, roaming, or a link that degrades; only a frozen client was tried.
- Typing feel beyond the author's one trial; tuning and file feel were not trialled by the author (the author tried typing only).
- A remote helper wired into Emacs file handling; sshfs behaviour on a dropped link; the remote-only way to switch vc off.

Inferred, not run: vterm's behaviour when handed a TRAMP `default-directory`; `file-truename` cost and `corral-owner--levels` termination on TRAMP names; what the classifier returns once ssh exits and a bare shell remains; that killing the buffer ends the remote tool; the interaction of ssh password, host-key and TRAMP prompts with a single-threaded Emacs; whether the classifier bodies contain host or cwd text; tmux integration with launch (measured by hand, not through corral).

Open edge findings: ACT-001 (transient idle, paste placeholder, trust dialog).
