# Vision — WP-002-remote-machines-support

## 1. Problem Statement

Corral only tracks harness sessions running in local vterm buffers. The author's repositories and harness installs (Kiro, Claude Code) live on remote machines reached over plain ssh, so corral cannot serve the author's actual workflow.

## 2. Key Stakeholder or User Needs

The author, working from a local Emacs, needs remote harness sessions to behave in corral as local ones do today: nothing more, nothing less. Persistence across disconnects or restarts is not a user requirement; it may only appear as a design decision.

## 3. Scope

In: remote machines reached over plain ssh that have a supported harness installed, driven from the local Emacs. Parity with the capabilities corral has for local sessions today.
Out: machines without a harness installed; cloud sessions with no ssh access; any capability corral lacks locally.

## 4. Quality Ranges

Quality of experience is the primary driver and the reason this work package exists. Remote lag must be kept to the minimum possible; a remote experience that feels laggy or unreliable kills the work package.

## 5. Constraints

Emacs is always the local one. A remote Emacs daemon may be used only where the solution requires it. Installing or running other software on the remote machines is open to the design. Local use must not regress.

## 6. Assumptions and Dependencies

- Mechanism (TRAMP, ssh in vterm, remote Emacs daemon or other) is not chosen; prototypes decide, with code reuse preferred wherever QoE allows — `unverified`.
- Remote machines run Linux with harness versions compatible with the local detection — `unverified`.
- Remote machines are reachable over ssh with the author's existing configuration — `unverified`.
- Harness detection by screen-scraping, as used locally, can be applied to remote sessions with acceptable latency — `unverified`.
