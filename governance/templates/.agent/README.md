# governance/templates/.agent/

Template YAML config that `scripts/governance/governance-init.sh` copies into a target
project's `.agent/` directory when the governance bundle is installed.

## Why it exists

Doctrine files (`CONSTITUTION.md`, `AGENTS.md`) say what an agent may do. These
files say how strict *this particular repo* is, which reviewers exist, and which
actions an agent may take without stopping to ask. That is per-project tuning,
not rule-of-law, so it lives in YAML a project can edit without amending prose.

## Files

| File | Declares | Read by | Installed at |
|---|---|---|---|
| `project-tier.yaml` | Project tier (0-3) and the artifacts each tier requires | `governance-check.sh`, `govern-onboard.sh`, `context-pack.sh` | all tiers |
| `action-tiers.yaml` | Four reversibility tiers (low / medium / high / critical) and whether each auto-continues or pauses for consent | Advisory. No script parses it today; the agent reads it | tier 1+ |
| `audit-agents.yaml` | The adversarial reviewer roster: purpose, inputs, outputs, and how to invoke each | `scripts/governance/adversarial-audit.sh` loads it as the roster | tier 1+ |
| `review-gates.yaml` | Required and optional review gates per change class (doc, code, dependency, policy, security, deployment) | Declarative. `governance-check.sh` checks that it exists at tier 3 | tier 1+ |

Both install paths skip a destination that already exists, so edits in an
adopting project survive re-running the installer. This README is not copied.

## Do you need it?

`project-tier.yaml` is required: `governance-check.sh` fails without it. The
other three are optional. Delete `audit-agents.yaml` and `adversarial-audit.sh`
falls back to its built-in roster. Delete `action-tiers.yaml` or
`review-gates.yaml` and nothing breaks at tier 0-2; at tier 3 the
`governance-check.sh` artifact check fails until they are restored.

## Preferences, not requirements

- **`tier: 1` is an opinion.** The template assumes a shipping product. Set your
  own with `scripts/governance/governance-init.sh --tier N`, or edit the `tier:` field.
  Tier 0 is doctrine only and installs no policies.
- **The reviewer roster is an opinion.** `audit-agents.yaml` names the `codex`
  CLI and a local `ollama` model (`qwen3.6:35b`). Swap the `invocation` block
  for whatever reviewer you actually run, or drop entries you do not want.
- **The gate lists are opinions.** `review-gates.yaml` requires human approval
  for dependency, policy, security, and deployment changes. Trim the `required`
  lists to loosen them, add to them to tighten.
