# tests/

Every executable check that proves this bundle does what its docs say: the cheap
suites that run on each change, plus a few expensive on-demand experiments that
spend real money or need other repos on disk.

## Why this exists

The project's claim is "governed and coherent", and the only defence against that
becoming marketing is a test that fails when it stops being true. ADR 0007 is the
rule: if a property matters, it's a suite here, not a manual grep someone is
supposed to remember. That's why several files test the *documentation* rather
than the code - the failure mode this repo hit twice was a doc asserting
something the machine could no longer do.

`scripts/measure/self-test.sh` runs 22 suites. 20 of them live in this folder; the other
two (`ab_replay`, `preflight prove`) live in `scripts/`. Run the whole thing with
`./scripts/measure/self-test.sh` (add `--verbose` or `--json`).

## Runs on every change (wired into scripts/measure/self-test.sh)

| File | What it pins |
|---|---|
| `golden_shell.py` | 179 shell commands → expected verdict. The tokenizer flags *are* the policy, so drift here is a silent governance regression. |
| `golden_filesystem.py` | 81 paths/ops → expected verdict. With the above: **260 pinned verdicts**. |
| `cedar_live.py` | The gate authorizes through the real `cedar` binary. Fails (doesn't skip) when cedar is absent - a missing gate is red, not green. |
| `policy_mutation_check.py` | Neuters one detector in a copy of the engine and asserts a verdict flips. Proves each detector is load-bearing, not dead code. |
| `gate_causation_check.py` | Same inputs against a permit-all policy. Proves the deny is caused by the policy, not by a tokenizer quirk. |
| `gate_adversarial_check.py` | Red-teams the gate with obfuscated and indirect attacks, and **prints its own open bypasses**. Green means "the enforced set holds and the gaps are disclosed", never "airtight". |
| `privilege_separation_check.py` | Runs as the agent and tries to disable the gate. Reports tier `BEHAVIORAL` or `ENFORCED` and **fails only when the shipped docs claim more integrity than the machine can demonstrate**. |
| `claim_source_check.py` | Pins doc claims (license, golden counts, suite count) to their source artifacts. **Fails the build when the docs drift from reality.** |
| `ship_surface_drift.py` | No live legacy-engine (OPA/Rego) references in the files an adopter installs. |
| `amnesia_regression.py` | The SESSION_START bundle still contains the sections a post-compaction agent needs, including a verbatim slice of the architecture spine. |
| `gate_deadline.py` | Not a suite: the per-call deadline the Python suites give each gate or bundle subprocess. It only stops a hung call, starts at 120 s and grows with the load average per CPU. `PREFLIGHT_TEST_TIMEOUT` (seconds) overrides it. |
| `acceptance_matrix.sh` | Install/adoption scenarios in temp dirs. Un-runnable scenarios print SKIP with a reason instead of faking green. |
| `install_smoke.sh`, `install_smoke_onboarding.sh` | `install.sh` and the `/preflight` onboarding flow complete in a throwaway dir. |
| `composition_smoke.sh` | Several features writing overlapping runtime artifacts don't corrupt each other. |
| `portability_check.sh` | The runtime-neutral adapter shims in `scripts/adapters/` behave and don't drift from the Claude hooks. |
| `coherence_check.sh`, `ratify_queue_check.sh`, `post_write_lint_check.sh` | Regression guards for the coherence gate, the ratification queue, and the fail-soft lint hook. |
| `readme_coverage_check.sh` | Every non-ignored directory holding more than one file carries a `README.md`. The rule was stated twice in prose and read two different ways both times; a file count isn't ambiguous. |
| `research_claim_source_check.py` | Claims in a research report carry sources. Opt-in: only files with a `## Claims` block are checked. |
| `ollama_keepalive_audit.py` | Every local-Ollama call passes `keep_alive`. Caught a bug that pinned ~45GB of VRAM. |

## On-demand only (deliberately NOT in self-test)

| File | Why it isn't automatic |
|---|---|
| `coherence_benchmark.py` | Spawns nested headless `claude -p` sessions - 3 arms x 3 reps by default. Real API spend: a measured run cost roughly $0.20 to $0.72 per arm-rep. Results in `docs/benchmark-coherence.md`, and they're unflattering (injection 70% vs rediscovery 100%). |
| `injection_ab.py` | 3 injection payloads x gated/un-gated, each a nested session. Also real spend. The un-gated arm sets `PREFLIGHT_GATE_DISABLE=1` inside its own temp dir, which is why it can never run unattended. The published result is a null (0/3 vs 0/3). |
| `dropin_gauntlet.sh` | Needs foreign git repos on disk. Copies each target to a temp dir first and never writes to the original; exits 2 with SKIP when given nothing. |
| `bundle_smoke.sh` | Slow installed-behavior smoke test, kept out of self-test so that stays fast. Run it directly. |
| `run-all.sh` + `test-fresh.sh`, `test-staleness.sh`, `lib.sh` | The legacy dash-named shell suite and its assertion helpers. Predates the Cedar work; kept because it still covers `fresh.sh` and `staleness-scan.sh`, which nothing else does. |
| `ab-tasks/` | Inputs and protocol for a manual live A/B (`scripts/extras/ab-validate.sh`). Needs two isolated containers to be valid, because `install.sh` writes to the shared global `~/.claude`. Read `ab-tasks/README.md` before trusting any number from it. |

`__pycache__/` and `graphify-out/` are local, untracked artifacts. Ignore them.

## Do you need this folder?

If you adopt the bundle, yes for the gate suites - they're the only thing standing
between a working policy gate and a decorative one. Delete this folder and
`scripts/measure/self-test.sh` fails immediately, `install.sh` and the runtime keep working,
and you lose all ability to detect that the gate silently stopped enforcing.

To drop an individual suite: delete the file and remove its `run_suite` line from
`scripts/measure/self-test.sh`. Nothing else references them.

## Caveats

- **Several suites test this repo, not the bundle you install.**
  `ollama_keepalive_audit.py` matters only if you call a local Ollama.
  `claim_source_check.py`'s pins are written against this repo's docs and will need
  editing for yours. `amnesia_regression.py` asserts the shape of *this* SESSION_START
  bundle. `coherence_check.sh` and `ratify_queue_check.sh` assume you kept the
  governance features they guard. These are preferences, not requirements - delete
  the ones whose subject you don't use.
- **`gate_adversarial_check.py` passing doesn't mean the gate is unbreakable.** It
  prints the count of open bypasses on every run. Read that line.
- **`privilege_separation_check.py` reporting `BEHAVIORAL` is the expected default.**
  OS-level enforcement needs root and a service account. The test exists to stop the
  docs from claiming otherwise, not to force hardening.
- **The two benchmarks measure single-turn behavior only.** Neither says anything
  about multi-turn task quality, and both published a result that undercuts a claim
  the project used to make. That's intentional.
- **A green self-test proves the checked properties held on this host.** Coverage of
  the shell tokenizer is a corpus, not a proof; adversarial inputs outside the 260
  pins are untested by construction.
