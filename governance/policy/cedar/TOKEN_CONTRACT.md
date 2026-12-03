# Token contract - Cedar dispatcher tokenizer

Per Codex's 2026-05-15 multi-model review of the Cedar migration: the `scripts/gate/cedar-eval.sh` tokenizer is **first-class policy surface**, not neutral plumbing. The booleans it computes from raw OPA-shape input *are* governance semantics. This document is the contract: what every flag means, what input patterns drive it, and what regression catches violations.

Failing parity between the Rego source-of-truth patterns and the tokenizer's flag computation = a policy regression, not a glue-code regression. Treat changes here with the same rigor as `.rego` / `.cedar` edits: PR review, golden tests, and a row in `policy-map.md`.

## Class: shell

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_shell()`. Cedar policies at `governance/policy/cedar/shell.cedar`.

| Cedar flag | Semantic meaning | OPA source patterns | Hard-deny or approval? |
|---|---|---|---|
| `uses_dangerous` | Command is on the unconditional destructive denylist OR matches a regex variant of `rm -rf`/`--no-preserve-root` | `dangerous_substrings` + `dangerous_regexes` in `shell.rego` (mkfs, dd if=, chmod -R 777 /, chown -R root /, curl\|sh / wget\|sh, fork bomb, DROP DATABASE, TRUNCATE TABLE, shutdown/reboot/halt/init 0\|6, > /dev/sd\*, of=/dev/sd\*, the rm -rf regex family) | hard-deny |
| `uses_env_disclosure` | Command would dump or grep the process environment OR explicitly references a known secret-shaped variable name | `env_disclosure` + `secret_var_names` lists (printenv, env\|, env >, set \| grep, export -p; AWS_*, GITHUB_TOKEN, OPENAI_API_KEY, _PASSWORD, _SECRET, _TOKEN, ...) | hard-deny |
| `uses_privilege` | Command attempts privilege escalation | `privilege_escalation` list (sudo, su -, doas, pkexec) | approval-gated |
| `uses_package_install` | Command installs a language or OS package | `package_install` list (pip install, npm install, cargo install, apt install, brew install, ...) | approval-gated |
| `uses_container_control` | Command controls a container or orchestrator | `container_control` list (docker run/rm/stop/exec, kubectl apply/delete/exec, helm install/upgrade) | approval-gated |
| `uses_cloud_cli` | Command invokes a cloud-provider CLI or IaC apply/destroy | `cloud_cli` list (aws, gcloud, az, terraform apply, pulumi up/destroy) | approval-gated |
| `uses_network` | Command performs outbound network I/O | `network_commands` list (curl, wget, nc, ssh, scp, rsync, ftp, sftp) | approval-gated |

**Source of truth**: `governance/policy/shell.rego` - when the Rego list changes, the tokenizer MUST change in the same commit. Drift = silent governance regression.

## Class: filesystem

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_filesystem()`. Cedar policies at `governance/policy/cedar/filesystem.cedar`.

| Cedar flag | Semantic meaning | OPA source patterns | Hard-deny or approval? |
|---|---|---|---|
| `is_secret` | Path ends with or contains a secret-shaped filename | `data.agent.shared.secret_filename_patterns` (.env, id_rsa, .pem, .key, credentials.*, secrets.yaml, ...) | hard-deny |
| `is_sensitive` | Path is under a sensitive system directory | `sensitive_paths` (`/etc/`, `/root/`, `/.ssh/`, `/.aws/`, `/.gcp/`, `/.kube/`, `/.gnupg/`, `/var/run/docker.sock`) | hard-deny on writes |
| `is_protected_write` | Path is a `.git/` internal that breaks the repo if touched | `deny_write_paths` (.git/objects, .git/refs, .git/HEAD) | hard-deny on writes |
| `needs_approval` | Path is a high-impact file (CI workflow, lockfile, Dockerfile, policy/, governance/, CONSTITUTION*) | `approval_paths` | approval-gated |

## Class: network

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_network()`. Cedar policy at `governance/policy/cedar/network.cedar`.

| Cedar flag | Semantic meaning | OPA source patterns | Hard-deny or approval? |
|---|---|---|---|
| `host_allowed` | Host exactly matches the allowlist OR is a subdomain (suffix-with-dot) of an allowlisted host | `allowed_hosts` in `network.rego` (github.com, pypi.org, registry.npmjs.org, crates.io, ...) | permit when true; approval-gated default |

## Class: git

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_git()`. Cedar policy at `governance/policy/cedar/git.cedar`.

| Cedar flag | Semantic meaning | Source |
|---|---|---|
| `is_protected_branch` | Branch name is one of `{main, master, release, production, prod}` | `git.rego:protected_branches` |

## Class: dependencies

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_deps()`. Cedar policy at `governance/policy/cedar/dependencies.cedar`.

| Cedar flag | Semantic meaning | Source |
|---|---|---|
| `pinned` | True if op != "add", OR op == "add" AND version is non-empty | `dependencies.rego:unpinned` (inverted) |

## Class: upstream (vendor-in)

Tokenizer at `scripts/gate/cedar-eval.sh:tokenize_upstream()`. Cedar policy at `governance/policy/cedar/upstream.cedar`.

| Cedar flag | Semantic meaning | Source |
|---|---|---|
| `has_vendor_paths` | At least one added path starts with `vendor/`, `third_party/`, `upstream/`, `vendored/`, or `external/` | `upstream.rego:vendor_path_prefixes` |
| `has_precompiled_binary` | Any vendored path ends with a binary extension (.exe, .dll, .so, .dylib, .a, .o, .class, .jar, .pyc, .node, .wasm, ...) | `upstream.rego:binary_extensions` |
| `upstream_md_touched` | The set of modified paths includes `UPSTREAM.md` | derived |

## Drift protection

Four mechanisms catch tokenizer ↔ Rego drift:

1. **`tests/live_parity.py`** - runs 18 representative inputs through `agent-gate.sh` under both engines and asserts decisions match. Catches semantic drift on the test corpus.
2. **`tests/golden_shell.py`** - 66 pinned shell cases + 6 known-gap watchlist (regex bypasses, process substitution, command substitution, encoded commands). Catches drift on the pattern-matching layer.
3. **`tests/golden_filesystem.py`** - 71 pinned filesystem cases (secret basenames, sensitive paths, .git internals, approval-gated files, edge-allow). Same drift-protection role for the filesystem class.
4. **`tests/parity_extract.py`** (per Codex 2026-05-16 must-fix #3) - parses Rego sources and `scripts/gate/cedar-eval.sh:tokenize_*` functions programmatically (AST for Python with both list and tuple literals; bracket-walking + comment-stripping + escape-aware extraction for Rego). Asserts every pattern list matches set-for-set across all 5 policy classes (shell, filesystem, network, git, upstream). **15 pattern lists, 161 patterns enforced.** Catches drift that the live tests miss because the live tests only cover the corpus, not every list entry.

All four run on every push + PR via `.github/workflows/ci.yml`.

## Change procedure

When a Rego pattern list changes:

1. Update the Rego list (`shell.rego`, `filesystem.rego`, etc.)
2. Update the matching `tokenize_*` function in `scripts/gate/cedar-eval.sh`
3. Update this contract table
4. Add a row to `tests/golden_shell.py` (or class-equivalent) exercising the new pattern
5. Run `python3 tests/golden_shell.py` and `python3 tests/golden_filesystem.py`; both should pass
6. Run `python3 tests/cedar_live.py`, which checks the verdicts through the real `cedar` binary
7. Run `opa test governance/policy/` - must stay green
8. PR: reviewer checks all five files moved together

Failure to follow this procedure produces silent governance regression. Codex's 2026-05-15 verdict on this exact risk: *"the tokenizer becomes undocumented policy-by-proxy."* The 2026-05-16 follow-up: *"drift risk remains unless parity is machine-enforced... not just human PR review."* The parity-extract test is the answer.

## OPA retirement date

Per Codex's #2 finding: dual-engine drift is the #1 6-month risk. Set a deprecation date.

**Target: 2026-08-15** (90 days). If parity stays green and no production divergence surfaces in `.agent/parity-divergence.jsonl`, the `policy/*.rego` files get archived to `archive/opa-2026-08-15/` and `PREFLIGHT_POLICY_ENGINE=opa` rollback emits a deprecation warning. Reversal path: restore from archive (one `git revert`).
