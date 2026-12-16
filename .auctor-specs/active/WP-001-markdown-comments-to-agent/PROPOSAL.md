# Markdown Comments To Agent

Reviewing an agent's markdown output (plans, specs) means copying passages by hand into the agent's prompt.
Add a markdown comment mode: annotate lines/regions in a buffer, then send the collected comments to the prompt of a chosen corral session (vterm) with one command.
PoC done: vterm-send-string via emacsclient reaches the claude vterm buffer; remaining design is annotation UI, formatting, target selection, submit/blocked handling.