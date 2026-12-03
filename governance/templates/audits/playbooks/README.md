# audits/playbooks/

Prompts for adversarial review. Each file describes one way of attacking work that already looks
finished.

## Why it exists

Tests check what you thought to test. These playbooks exist to find what you did not think of,
by giving a reviewer a specific hostile posture rather than asking for general feedback.

`scripts/governance/adversarial-audit.sh` reads them on demand. Nothing runs them automatically.

## The playbooks

| File | Posture |
|---|---|
| `security-auditor.md` | Assumes an attacker. Looks for what the controls do not cover |
| `regression-hunter.md` | Assumes the change broke something. Looks for what stopped working |
| `devil-advocate.md` | Assumes the decision is wrong. Argues the opposite case |
| `council/` | Seven review lenses for multi-angle review of a decision. See its own README |

## Do you need this?

No. These are practice, not machinery. Nothing in the policy gate, the test suite or the session
bundle depends on them. Delete the directory and `adversarial-audit.sh` has no playbooks to run.

They are worth keeping if you want a repeatable way to review your own work when there is no
second person available, which is the situation they were written for.
