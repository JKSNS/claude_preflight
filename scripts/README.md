# scripts/

Every executable in the bundle, grouped by job. The PreToolUse hook shells out to a
script, that script shells out to Cedar, and a verdict comes back before the tool runs,
so the interesting logic lives here as files, not a service.

## Layout

| Directory | Job |
|---|---|
| `gate/` | Enforcement: `agent-gate.sh`, `cedar-eval.sh` |
| `adapters/` | Runtime-neutral shims (non-Claude pre-tool / session / stop) |
| `lifecycle/` | Adopt, upgrade, rollback, doctor, install helpers, uninstall |
| `session/` | SessionStart / compaction anti-forgetting bundle |
| `governance/` | Ratify, council, memory promote, ingest, audits |
| `measure/` | Prove, self-test, A/B, harden, premerge |
| `graph/` | Graphify rebuild/sync, soft-references, Ollama helpers |
| `extras/` | Personal workflow - optional, not installed by `install.sh` |

`./scripts/preflight` is the one-verb front door (stays at the top of `scripts/`).

```
./scripts/preflight prove      # fire representative calls through the live gate
./scripts/preflight doctor     # LIVE / DEGRADED / OFF; drift; staleness
./scripts/preflight list       # every verb and every script basename
./scripts/preflight internal <name>  # run any script by basename across groups
```

## The four files that make up the gate

If you only want enforcement, this is the whole thing. Everything else is optional.

| Part | Role |
|---|---|
| `hooks/pre-tool-policy-gate.sh` | PreToolUse hook -> gate -> block on deny |
| `gate/agent-gate.sh` | Normalized action JSON -> policy class -> fail-closed |
| `gate/cedar-eval.sh` | Tokenizer + Cedar context (largest file; most verdicts) |
| `governance/policy/cedar/` | The policies |

## Do you need this directory?

- **gate/** - yes, if you want enforcement. Delete it and the hook fails open (or denies in an adopted project).
- **lifecycle / session / governance** - only if you use those workflows.
- **measure/** - delete freely for day-to-day use; `self-test.sh` is what CI-less assurance runs.
- **graph/** - delete freely. Zero coupling to the gate.
- **extras/** - author habits (`soul`, `idea-log`, `continuum`, `milestone`, `wave`, `outcome-ledger`, ...). Deleting any of them affects nothing else. `install.sh` does **not** copy them.

`install.sh` copies the core groups into a target project (preserving the same subdirs). Optional features (`/goal`, `/soul`, ...) are added later via `lifecycle/preflight-feature.sh`.

## Caveats

- **Opinionated extras are separable.** Dual-vendor review (`governance/codex-pair.sh`, `dual-vendor-check.sh`) is a suggested process rule, not a technical requirement.
- **`extras/ab-validate.sh` is superseded** by `measure/ab-drive.sh` and `measure/ab-live.sh`.
- **Overlapping entry points.** `lifecycle/preflight.sh` is the older environment validator; prefer `lifecycle/preflight-doctor.sh`.
- **Cost.** Council, adversarial-audit, and session-synthesize make model calls; graph scripts may pin local VRAM via Ollama.
