# POLICY MAP

Rule → enforcement table. The bridge between doctrine and executable checks. Every rule that the project considers binding belongs here, with a clear pointer to whatever enforces it.

## Format

| Rule | Source | Canonical doc | Memory pointer | Enforced by | Status |
|---|---|---|---|---|---|

- **Rule** - one-line plain statement.
- **Source** - `human` | `incident` | `external-requirement` | `derived`.
- **Canonical doc** - file path under this repo where the rule lives in prose.
- **Memory pointer** - file under `memory/active/` that loads it into agent context.
- **Enforced by** - `governance/policy/cedar/<file>.cedar` | `scripts/<file>.sh` | `hooks/<name>` | `manual`.
- **Status** - `enforced` | `partial` | `prose-only` | `proposed`.

## Starter rows

| Rule | Source | Canonical doc | Memory pointer | Enforced by | Status |
|---|---|---|---|---|---|
| Agents may not access secrets | derived | `CONSTITUTION.md` | `memory/active/security.md` | `governance/policy/cedar/secrets.cedar` | enforced |
| Commands must not disclose secret-shaped environment values | derived | `AGENTS.md` | `memory/active/security.md` | `governance/policy/cedar/shell.cedar` | enforced |
| Destructive `rm` of cwd, wildcards, or with `--no-preserve-root` is forbidden | derived | `AGENTS.md` | `memory/active/security.md` | `governance/policy/cedar/shell.cedar` + `hooks/pre-bash-firewall.sh` | enforced |
| Dependency changes require approval | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/dependencies.cedar` + `governance/policy/cedar/review.cedar` | enforced |
| Production deployment requires human approval and rollback plan | derived | `CONSTITUTION.md` | `memory/active/deployment.md` | `governance/policy/cedar/deployment.cedar` | enforced |
| Security-sensitive changes require human approval | derived | `CONSTITUTION.md` | `memory/active/workflow.md` | `governance/policy/cedar/review.cedar` | enforced |
| The reviewer agent may not equal the author agent for non-doc changes | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/review.cedar` | enforced |
| Author and reviewer must be named (empty-string bypass closed) | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/review.cedar` | enforced |
| Force push to a protected branch is forbidden | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/git.cedar` | enforced |
| Skipping git hooks is forbidden | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/git.cedar` | enforced |
| Audit log paths must resolve inside the project tree | derived | `AGENTS.md` | `memory/active/security.md` | `scripts/gate/agent-gate.sh` | enforced |
| Outbound network requests must hit an allowlisted host or be approved | derived | `AGENTS.md` | `memory/active/security.md` | `governance/policy/cedar/network.cedar` | enforced |
| Writes to secret-shaped files are denied | derived | `CONSTITUTION.md` | `memory/active/security.md` | `governance/policy/cedar/filesystem.cedar` | enforced |
| Writes to high-impact files (lockfiles, CI, Dockerfiles, policy/, governance/) require approval | derived | `AGENTS.md` | `memory/active/workflow.md` | `governance/policy/cedar/filesystem.cedar` | enforced |
| Privilege escalation (sudo) and package installs require approval | derived | `AGENTS.md` | `memory/active/security.md` | `governance/policy/cedar/shell.cedar` | enforced |
| Vendor-in commits require matching UPSTREAM.md entry with 5-Q METHODOLOGY | derived | `methodology/PROTOCOLS.md` | `memory/active/workflow.md` | `governance/policy/cedar/upstream.cedar` + `scripts/governance/governance-check.sh` | partial |
| Durable human instructions must be promoted, not repeated | human | `PROJECT_MEMORY_CONTRACT.md` | `memory/active/workflow.md` | `scripts/governance/governance-check.sh` | enforced |
| Duplicate capture of the same durable instruction is a defect | derived | `PROJECT_MEMORY_CONTRACT.md` | `memory/active/workflow.md` | `scripts/governance/governance-check.sh` | enforced |
| Architecture claims must match repo state | derived | `ANTI_PATTERNS.md` | `memory/active/workflow.md` | `scripts/governance/governance-check.sh` | enforced |
| Agents may propose amendments; agents may not ratify them | human | `CONSTITUTION.md` | `memory/active/workflow.md` | `governance/policy/cedar/review.cedar` | enforced |
| Doctrine drafted from session context (without running the ingest script) is forbidden | human | `AGENTS.md` | `memory/active/workflow.md` | `scripts/governance/project-ingest.sh` + `scripts/governance/governance-check.sh` | enforced |

## Maintenance

- Every entry must be updatable by `scripts/governance/memory-promote.sh` when a candidate is promoted.
- `scripts/governance/governance-check.sh` warns on rows where Status is `enforced` but the Enforced-by file does not exist.
- `scripts/governance/governance-check.sh` warns on rows where Status is `prose-only` for a rule whose Source is `human` or `incident` (those should usually escalate).
