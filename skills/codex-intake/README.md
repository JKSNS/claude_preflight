# skills/codex-intake/

The `/codex:intake` skill: a six-gate quarantine pipeline that external code,
tools, or datasets pass through before anything enters the tree.

## Why this exists

Adding a dependency is the easiest way to import someone else's supply-chain
problem. The skill forces the steps an agent skips when it is eager to use a
package: record what was asked and by whom (G0), check provenance and advisories
(G1), clone into quarantine and read the source and install hooks (G2), run the
declared commands under a default-deny sandbox (G3), and derive a recommendation
from a fixed decision table rather than agent judgment (G4). G5, the doctrine and
allowlist update, is human-required by design.

Invoke it when a new upstream artifact is proposed, before installing it.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The full reference: per-gate behavior, the G4 decision table, output paths under `.agent/intake/`, and the refusal conditions (no URL, local path, pre-compiled binaries, missing sandbox). |

The G5 helper is `scripts/governance/upstream-entry-from-intake.sh`. Nothing here runs on its
own.

## Do you need this

No. It is optional and ships as source only - `install.sh` does not copy it into
`~/.claude/skills/`. It expects a `methodology/` tree and an `UPSTREAM.md` ledger
to land its output in, and degrades without the `codex` CLI.

Deleting the folder breaks nothing else. Remove the `skills/codex-intake/SKILL.md`
line in `governance/templates/memory/active/workflow.md` at the same time.

**Personal preference:** treating every external artifact as hostile until proven
otherwise is a stance, not a necessity. Lighter alternative: keep G1 and G2 as a
manual checklist and drop the sandbox stage.
