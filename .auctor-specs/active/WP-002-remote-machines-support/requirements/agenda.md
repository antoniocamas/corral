# Requirements agenda — WP-002-remote-machines-support

Status: approved

| UC | Name | Need | Checkpoint-worthy | Increment | Status |
|----|------|------|-------------------|-----------|--------|
| UC-002-01 | Launch a harness session on a remote host and project | N1 parity, N2 QoE | yes | 1 | settled |
| UC-002-02 | Per-host launch command (binary path, wrapper) | N1 parity | no (close relative of 01) | 1 | pending |
| UC-002-03 | See remote session state in the panel, host-qualified | N1 parity, N2 QoE | no | 2 | pending |
| UC-002-04 | Switch to and rename a remote session | N1 parity | no | 2 | pending |
| UC-002-05 | Recover remote sessions after an Emacs restart | N1 parity | no | 2 | pending |
| UC-002-06 | Comment on a remote file and send to its owning session | N1 parity | yes | 3 | pending |
| UC-002-07 | Guard against cross-host and local/remote mismatch in ownership and send | N1 parity | no (close relative of 06) | 3 | pending |
| UC-002-08 | Open and save remote files without lag | N2 QoE | no | 4 | pending |
| UC-002-09 | The ssh link ends: session shows the right state | N1 parity | no | 4 | pending |
| UC-002-10 | Local sessions behave exactly as before | N3 no regression | no | 4 | pending |

Needs, from VISION.md: N1 remote sessions behave as local ones, nothing more, nothing less (§2, §3); N2 quality of experience, minimum lag (§4); N3 local use does not regress (§5); N4 scope is ssh hosts with a harness installed, no cloud sessions, no machines without a harness (§3); N5 persistence across disconnects is not a requirement (§2).
N4 and N5 are limits, not use cases: they land in Constraints, not in a use case.
