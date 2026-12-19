# Study — WP-002-remote-machines-support

| Q | Question | Lens | Raised | Status | Closed | Signal | Answer |
|---|----------|------|--------|--------|--------|--------|--------|
| Q-01 | For each corral capability (launch, scrape, title capture, prompt fill and send, panel, switching, recovery), which code paths assume a local process, directory or buffer text, and what is the verdict per hop: unchanged, adapt or replace? | Reachability | 1 | closed | 1 | expected | code-paths.md |
| Q-02 | Where does a session's real directory come from, and what breaks when it is remote, including file-to-session ownership when file and session are on different hosts? | Reachability | 1 | closed | 1 | surprising | mechanism.md |
| Q-03 | How does comment send reach a session today, and which steps change when the commented file lives on the remote machine? | Reachability | 1 | closed | 1 | surprising | code-paths.md |
| Q-04 | Under vterm running ssh, do OSC titles, bracketed paste, cursor offset and TUI redraws survive, and does the existing classifier give the same states for a remote Kiro as for a local one? | Runtime | 1 | closed | 1 | expected | mechanism.md |
| Q-05 | How do TRAMP and `default-directory` behave for a vterm buffer running ssh, and what do find-file, project.el and ownership see? | Runtime | 1 | closed | 1 | surprising | mechanism.md |
| Q-06 | What are the measured latency and cost of each candidate mechanism (ssh in vterm, TRAMP, ControlMaster, remote tmux with capture-pane, remote Emacs or helper) against the QoE bar? | Runtime | 1 | closed | 1 | surprising | mechanism.md |
| Q-07 | What happens per mechanism on disconnect or a flaky link: does the session survive, does corral show the right state, can it re-attach? | Runtime | 1 | closed | 1 | expected | mechanism.md |
| Q-08 | Variant inventory: which harnesses and launch variants exist, and what per-host differences (binary path, wrapper, version, login shell) must the harness/variant split absorb? | Variants | 1 | closed | 1 | expected | variants-and-launch.md |
| Q-09 | How does the user pick a remote host and project, and how do panel and buffer names show the host? | Variants | 1 | closed | 1 | expected | variants-and-launch.md |
| Q-10 | Does herdr or another tool (ssh-oriented vterm, TRAMP, agent packages) already handle remote sessions, and what should corral reuse or avoid? | Reference completeness | 1 | carried forward | — | — | q10-research-brief.md |
| Q-11 | Doc map: which documents, docstrings, help output and examples does this work package make untrue? | Governing docs | 1 | closed | 1 | expected | doc-map.md |
| Q-12 | Do any new keys or commands clash with bindings in corral-launch-map, corral-comments-map, vterm or the global map? | Binding collisions | 1 | closed | 1 | surprising | bindings.md |
| Q-13 | What would this Study fail to reveal, and which answers are inferred rather than measured? | Blind spot | 1 | closed | 1 | expected | blind-spots.md |

