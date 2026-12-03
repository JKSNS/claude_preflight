# skills/codex/

The `/codex:rescue` skill: run the Codex CLI as a second-opinion reviewer over a
git range, normalize what it finds, and route critical findings to a human.

## Why this exists

The repo's review rule is that a non-trivial change should be read by a model from
a *different vendor* than the one that wrote it. This skill is the Claude-side
wrapper for that: it pins the git range, the doc-only skip rule, the finding
schema, and the condition under which the agent may call work done. Without it the
agent tends to use the wrong reviewer or declare success on a RED verdict.

Invoke it after finishing a change, before reporting it done. Aliases `/codex` and
`/codex review` resolve here.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The full reference: usage, the round-2 plan/review chain, output schema, refusal conditions. |

The work is done by `scripts/governance/adversarial-audit.sh --reviewer codex_reviewer`;
nothing here executes on its own.

## Do you need this

No. It is optional and ships as source only - `install.sh` does not copy it into
`~/.claude/skills/`. It needs a third-party CLI (`npm i -g codex-cli`) and an
account with that vendor.

Deleting the folder breaks nothing; `/govern audit` still runs the Ollama-based
reviewers over the same diff. Drop the `skills/codex/SKILL.md` line in
`governance/templates/memory/active/workflow.md` too, so it does not dangle.

**Personal preference:** the different-vendor rule is the repo owner's, not a
technical requirement. To invert it, point `.agent/audit-agents.yaml` at whatever
reviewer you prefer and keep using `/govern audit`.
