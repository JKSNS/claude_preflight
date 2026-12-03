# scripts/governance/

These scaffold governance into a project, check it, promote memory into rules, and stage
rule changes for a human to ratify.

| File | What it does |
|---|---|
| `governance-init.sh` | Scaffolds the governance layer into a project from `governance/templates/`. |
| `governance-check.sh` | Audits a project's governance state: missing files, unbacked rules, policy-map drift. |
| `govern-onboard.sh` | Runs the 20-question intake that fills a new project's doctrine. |
| `project-ingest.sh` | Indexes what a project already says, before anyone drafts doctrine. |
| `cross-project-ingest.sh` | Seeds promotion candidates from memory in your other projects. |
| `memory-promote.sh` | Moves captured instructions through the promotion queue. |
| `ratify-queue.sh` | Stages strict-class changes that only a human can apply. |
| `promote-skill.sh` | Turns a repeatable method into an invocable skill stub. |
| `council.sh` | Multi-lens model council for high-stakes decisions. Makes model calls. |
| `adversarial-audit.sh` | Runs the configured adversarial reviewers on a git ref. |
| `audit-context-pack.sh` | Assembles the design record an outside auditor model needs. |
| `codex-pair.sh`, `dual-vendor-check.sh` | Second-model review and its soft gate. Optional. |
| `snapshot.sh` | Snapshot and rollback of project state before risky operations. |
| `staleness-scan.sh` | Finds stale or unreferenced files. |
| `upstream-entry-from-intake.sh` | Drafts an `UPSTREAM.md` entry from an intake run. |

Only needed if you use the governance workflows. The gate runs without them.
