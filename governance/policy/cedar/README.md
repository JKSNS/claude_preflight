# Cedar policies - full-bundle migration target

Per user directive 2026-05-15: complete migration to Cedar for all gateable policy classes. Default engine in `scripts/gate/agent-gate.sh` is now `cedar`. OPA bundle has since been fully purged (ADR 0006); Cedar is the sole engine.

This is broader than the LLM Council's narrow-scope verdict (which recommended `review.rego` only). User override rationale: codebase reflects the intended future state, not the constraint set. Tradeoffs accepted: Cedar adds ~50ms fork+exec overhead per call vs in-process OPA eval; shell-regex matching moves from policy into `cedar-eval.sh` tokenizer.

## Files

- `agent.cedar` - combined policy file (all classes, used by `cedar authorize`)
- `agent.cedarschema` - unified schema; one action per class under `Agent::Action::*`
- `entities.json` - empty entity store (all our policies are stateless)
- `shell.cedar` / `filesystem.cedar` / `network.cedar` / `secrets.cedar` / `dependencies.cedar` / `git.cedar` / `deployment.cedar` / `upstream.cedar` / `review.cedar` - per-class policy sources (concatenated into `agent.cedar`)

## Engine selection

```
PREFLIGHT_POLICY_ENGINE=cedar    # DEFAULT - every gateable class evaluates via Cedar
# (historical) the OPA rollback path was removed in ADR 0006 - Cedar is sole
PREFLIGHT_POLICY_ENGINE=shadow   # Run BOTH; enforce OPA; log Cedar divergences to .agent/parity-divergence.jsonl

PREFLIGHT_POLICY_ENGINE_REVIEW=<engine>   # Per-class override for review only (legacy)
```

## Tokenizer

`scripts/gate/cedar-eval.sh` does per-class input transformation:

| Class | Tokenizer responsibility |
|---|---|
| **shell** | Regex/substring match shell.rego's danger/privilege/network/pkg/container/cloud/env-disclosure patterns into typed boolean flags. Cedar evaluates flags. (Cedar has no regex by design - this is the only place the matching lives.) |
| **filesystem** | Classify path against secret_filename_patterns, sensitive_paths, deny_write_paths, approval_paths. |
| **network** | Check host against allowlist (suffix + exact match). |
| **secrets** | Pass through `op` + `reference_only`. |
| **dependencies** | Compute `pinned` (op != add OR version present). |
| **git** | Compute `is_protected_branch` against {main, master, release, production, prod}. |
| **deployment** | Pass through `environment`, `tests_passed`, `security_findings_open`, `rollback_plan`, `human_approved`. |
| **upstream** | Compute `has_vendor_paths` and `has_precompiled_binary` from added file list. |
| **review** | Pull from `request.reviews.*` (nested) or flat `request.*` (depending on caller shape). |

## Parity

`opa test governance/policy/` (OPA bundle): 90/90 PASS - kept passing as the rollback path stays valid.

`agent-gate.sh` live parity: 18/18 PASS across all 8 classes (Cedar = OPA = expected). Test corpus covers hard-deny / approval-gated / allow paths per class.

## Migration status

- [x] Cedar CLI v4.10.0 installed (`cargo install cedar-policy-cli`)
- [x] 9 Cedar policy files + unified schema (`cedar validate`: passed, no errors or warnings)
- [x] `scripts/gate/cedar-eval.sh` tokenizer + per-class response mapper
- [x] `scripts/gate/agent-gate.sh` routes all gateable classes through Cedar by default
- [x] Live parity 18/18 via actual dispatcher
- [x] Rollback path (`PREFLIGHT_POLICY_ENGINE=opa`) preserved
- [x] Shadow mode (`PREFLIGHT_POLICY_ENGINE=shadow`) for production divergence logging
- [ ] SymCC formal verification (`cargo install cedar-policy-symcc-cli`) - recommended; not run in this session
- [ ] 1-week shadow mode in real production traffic; verify zero divergences in `.agent/parity-divergence.jsonl`
- [x] OPA/Rego files dropped - completed in ADR 0006 (Cedar sole engine).

## Caveats

- **Single-model council confidence**: the original Cedar council ran on Claude Opus 4.7 across all 5 lenses. Their narrow-scope verdict (migrate review.rego only) was overridden by direct user instruction. Re-running the council on multi-model (`--via codex` or `--via ollama:Qwen/Qwen-AgentWorld-35B-A3B`) is recommended if any production divergence surfaces.
- **Empirical equivalence ≠ formal equivalence**: 18/18 parity on the test corpus does not prove the Cedar and Rego policies are mathematically equivalent. SymCC analysis would. Until then, shadow mode in production is the strongest available signal.
- **shell.rego regex semantics in tokenizer**: the destructive-command regex patterns now live in `scripts/gate/cedar-eval.sh:tokenize_shell()`. Any future tightening of those patterns lands in cedar-eval.sh, not in a `.rego` file. This is intentional but worth flagging.
