# 0009 - Governed deep-research + systematic gate hook-delegation

Status:    proposed (additive parts shipped; STRICT parts pending human ratify + dual-vendor)
Date:      2026-06-08
Authors:   project
Reviewers: cross-vendor review + council on additive parts

## Context

Two findings from the 2026-06-08 consolidation pass converge on the same root cause and
are recorded together.

1. **Deep-research runs outside the gate.** The runtime exposes a `deep-research`
   capability (fan-out web search → fetch → adversarially verify → cited report) but it
   is not materialized in this bundle (no `skills/deep-research/`), so it is unversioned,
   un-gated for its core action, and has no executable citation guard.

2. **The live PreToolUse hook's dispatch table has drifted from the source-of-truth
   mapper.** `hooks/pre-tool-policy-gate.sh` builds its OWN normalized JSON and branches
   only on Bash/Edit/Write/MultiEdit/NotebookEdit/Read/WebFetch, then `else: sys.exit(0)`
   (pass-through). The canonical mapper `scripts/gate/agent-gate.sh --from-tool-call` maps
   MORE tools - verified: **Glob, Grep, and WebSearch** - to filesystem/network classes.
   Because the hook never calls `--from-tool-call`, **Glob, Grep, and WebSearch egress are
   un-gated in production** for one shared reason: a private dispatch table that diverged
   from the single source of truth. WebSearch is the instance the deep-research work
   surfaced; it is not WebSearch-specific.

A third fact constrains the fix: **`agent-gate.sh --from-tool-call` silently drops the
host** - `agent-gate.sh:110` maps WebFetch→network with no `host`, while
`cedar-eval.sh:279` keys on `request.host`. Verified: even an on-allowlist host
(`github.com`) returns `require_approval` via `--from-tool-call`, whereas the live hook
DOES `urlparse` the host. So naively repointing the hook at `--from-tool-call` would make
the two network paths inconsistent and over-approve every fetch.

## Decision

### Shipped this session (additive / mutation - council-ratified, gate-permitted)

- `tests/research_claim_source_check.py` (additive) - governs deep-research OUTPUT: every
  load-bearing claim in a report (inside a `## Claims` block) must carry a source (URL /
  `source:` / the AGENTS.md 5-tuple); `unverifiable` must be explicitly flagged. Self-proving
  via `--selftest` (accepts cited, rejects uncited). Wired into `scripts/measure/self-test.sh`.
  This makes "cited" enforceable rather than honor-system - the prerequisite for any
  governed research skill.

### Pending HUMAN ratification (STRICT - never council, never self-approve)

1. **Close the dispatch-table drift by DELEGATION, not a per-tool branch.** Repoint the
   live `hooks/pre-tool-policy-gate.sh` at `agent-gate.sh --from-tool-call` so there is ONE
   tool-dispatch table - closing WebSearch + Glob + Grep + any future tool at once (the DRY
   move the consolidate-orchestration doctrine demands). This is a strict-class change (the
   hook is in `STRICT_PATHS`, `cedar-eval.sh:80`) and a security/enforcement change → human
   ratify + a DIFFERENT-vendor reviewer.
2. **Prerequisite: fix the `--from-tool-call` host-drop** (`agent-gate.sh:110`) so the
   network class receives `host`, or delegation will over-approve every fetch. Strict
   (`agent-gate.sh` in `STRICT_PATHS`). Must land in or before the delegation change, with
   golden_filesystem/golden_shell + a network golden regression proving on-allowlist hosts
   still permit and off-allowlist still gate.
3. **A `search` posture for query-shaped actions.** WebSearch carries a `query`, not a
   `host`; the host-shaped network class cannot evaluate it (it would gate every search).
   Governed research needs a search posture/class that evaluates the query, plus a
   research-source allow path, so legitimate fan-out is permitted-with-provenance rather
   than forced to blanket `PREFLIGHT_GATE_APPROVE=1`.
4. **`skills/deep-research/SKILL.md`** - the governed research loop (query decomposition →
   gated fan-out → ≥2-source cross-check → cited synthesis written via the Write tool to an
   ordinary path, every claim carrying provenance, validated by the shipped guard). Deferred
   to ratification because (a) its core value depends on items 1 - 3 landing - shipping it now
   would bless un-gated egress - and (b) a skill name local to the project may collide with the
   runtime's built-in `deep-research`; the human chooses the name at ratify.

Provenance scope correction (codex): the AGENTS.md 5-tuple applies to claims written into
CANONICAL docs, not literally every research line. The guard therefore requires *a* source
per claim and reserves the full 5-tuple for claims promoted into doctrine.

## Consequences

- WebSearch/Glob/Grep stay un-gated until item 1 lands - disclosed here, not silently
  carried. The shipped citation guard is independent and already enforcing.
- Delegation removes a whole class of future drift (one table, not two) - strictly better
  than the per-tool branch the proposal originally specified.
- The deep-research skill lands atomically with its gate, or not at all.

## Provenance

Decision recorded from the 2026-06-08 consolidation pass: read-only research fan-out
(team A, 3 auditors) → codex pass-2 (disk-grounded, ADOPT-WITH-CHANGES) → lean council
(skeptic/architect/engineer + 2 reviewers, every contested claim disk-verified). Reviewer-1's
"all-missed" surfaced the Glob/Grep generalization; Reviewer-2's surfaced the `--from-tool-call`
host-drop. Both are folded into the decision above.
