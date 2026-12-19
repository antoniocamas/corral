# ACT-001: Resolve the unresolved Q-04 findings from PRT-01

**Status:** open
**Raised:** 2026-12-19
**Origin:** WP-002-remote-machines-support, PRT-01 (study phase), Q-04
**Target:** WP-002 study/INDEX.md Q-04 answer; possibly the Kiro classifier and paste handling (`corral-kiro--classify`, `corral-kiro--paste-placeholder`)

## Action
Decide what to do with the three Q-04 findings PRT-01 left unresolved:
1. A transient `idle` seen once between `working` and the approval dialog, not reproduced. Unknown whether it is real or an artifact of the test loop.
2. A 5-line bracketed paste leaves prompt-state `draft`, but the `N lines` placeholder regexp from `corral-kiro--paste-placeholder` did not match within 10 s. Ctrl-U does not clear Kiro's draft. Same over ssh and mosh.
3. The "Trust, continue / Don't trust, exit" folder dialog classifies as `idle`, not `blocked`. Also true locally.
Each needs a ruling: in scope for WP-002, a separate work package, or accepted as known. The author sets the direction.

## Root cause
PRT-01 measured the existing classifier over ssh to see whether it works unchanged. Its checks covered the main states and did not cover these edge cases.

## What it cost
Q-04 cannot close as "classifier unchanged over ssh" with full confidence until the three findings are ruled on.

## Resolution
