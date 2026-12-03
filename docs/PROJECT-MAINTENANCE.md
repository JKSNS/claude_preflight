# PROJECT MAINTENANCE

A claude_preflight project drifts if nothing pushes back against entropy. This doc names the actions that keep it healthy and when each one should fire.

## TL;DR cadence

| Cadence | Action |
|---|---|
| Per session | `/graphify` after non-trivial code edits; capture ideas/instructions verbally (auto-routed); commit when complete |
| Weekly | `./scripts/lifecycle/preflight.sh --refresh` - omnibus drift report |
| Monthly | `./scripts/lifecycle/preflight.sh --refresh --apply` - destructive parts run; review then push hardenings |
| Quarterly | Re-read CONSTITUTION.md, AGENTS.md, ANTI_PATTERNS.md; amend per accumulated evidence |

## Per-session (every working session)

- **After non-trivial code edits**: `/graphify` (or `graphify update .`) - keeps the knowledge graph current so future cross-file questions answer in zero tokens.
- **Capture user instructions verbally**: trigger phrases route automatically - "from now on" → `memory/inbox.md`, "I've been thinking" → `governance/idea_log.md`, "agent team" → council suggestion. No commands required.
- **End of session**: review what's untracked with `git status -s`. Commit work; don't accumulate.

## Weekly - the canonical refresh loop

Run `./scripts/lifecycle/preflight.sh --refresh`. This chains:

1. **`governance-check.sh`** - audit governance state (memory promotion debt, policy-map drift, missing artifacts, stale templates, un-customized placeholder text)
2. **`project-ingest.sh`** - regenerates `.agent/project-ingest.md` if older than 7 days
3. **`graphify update .`** - AST-only refresh (free) so the KG reflects current code
4. **`staleness-scan.sh`** - finds files matching multiple staleness signals (orphan in graph + unreferenced by source + old + filename heuristic). Surfaces candidates; never auto-moves.
5. **Drift signals summary** - captured idea count, promotion queue depth, open audit findings, uncommitted file count, active milestone count

Output: `.agent/refresh-<timestamp>.md` - review and act on items per their priority.

**What to do with the report:**
- governance-check failures: fix per its specific output (usually a `governance-init.sh --tier <X>` or a `memory-promote.sh` run)
- staleness candidates: review `staleness-report.md`; decide per-file (archive, delete, or keep with justification - don't bulk-move)
- idea_log captures: triage to `/goal new` (if there's work to do), `memory-promote.sh` (if durable), or `governance/idea_log.md` (already there)
- PROMOTION_QUEUE candidates: walk each through `./scripts/governance/memory-promote.sh`
- Open audit findings: triage with `./scripts/governance/adversarial-audit.sh triage` (each is a sitting potential bug)
- Uncommitted file count > 20: commit before more work; bundle reflects state best when state isn't drifting

## Monthly - apply mode + harden

Run `./scripts/lifecycle/preflight.sh --refresh --apply`. This regenerates the ingest if stale and runs the same checks; the `--apply` flag is opt-in for destructive ops that might land in the future (currently the script doesn't move files automatically - see "what's NOT automatic" below).

Plus:
- Re-read your project's `CLAUDE.md` and `governance/CONSTITUTION.md`. If reality has drifted from doctrine, propose an amendment (Tier A/B/C per the doctrine ladder).
- Review COMPLETED.md head - what's been shipping? Is the active-milestone (`MILESTONES.md`) reflecting it?
- Run `./scripts/governance/adversarial-audit.sh` on the last 30 days of changes - Codex + devil's-advocate + security + regression review.
- If you have an Ollama install: `ollama pull` your chosen model's latest tag so graphify's local extraction stays current.

## Quarterly - doctrine review

- Re-read all of CONSTITUTION.md, AGENTS.md and ANTI_PATTERNS.md. Are the rules still load-bearing? Are there new failure modes that need encoding?
- Audit `governance/policy/cedar/*.cedar` + `governance/policy/cedar/*.cedar` for parity drift - `python3 tests/golden_shell.py` should be green.
- Run `./scripts/governance/council.sh decide` on any strategic question that's been deferred ≥1 quarter (the council pattern is reserved for genuine multi-option decisions; if you've deferred 4 in a row, that's the signal).

## What's NOT automatic

- **PR merges.** Hooks don't run `gh pr merge`.
- **Commits.** Hooks don't run `git commit`.
- **Pushes.** Even refresh is local-only.
- **Deleting stale files.** staleness-scan flags candidates; you decide per-file.
- **No auto-application of memory promotion candidates.** Walk each through `memory-promote.sh` interactively.
- **No auto-installation of new Hermes/Cursor/etc. patterns.** External ideas go through `/codex-intake` G0-G5 pipeline.

These are deliberate. The bundle gives you visibility + recommendations; you make the decisions.

## What you should commit

After a refresh, the typical commit candidates are:

- Updated `.agent/project-ingest.md` (regenerated if it was stale)
- Updated `graphify-out/` (regenerated)
- New `.agent/refresh-<ts>.md` report (commit one, then `.gitignore` the rest)
- Any memory promotions or amendments that came out of the audit

What NOT to commit:
- `.agent/.gate-approve` (one-shot marker that only this project reads; `.gitignore` it)
- `governance/councils/*/stage*` raw response files (commit only the chairman synthesis if it's load-bearing)
- `.agent/codex-queue/*` (transient codex fallback queue)
- `.agent/sessions/*.primed` (per-session markers)

## Where each cadence is enforced (or not)

| Cadence | Enforced by | Failure mode if skipped |
|---|---|---|
| Per session: graphify update | `post-edit-quality.sh` doesn't do this (kept light); rely on the cadence | KG goes stale; future cross-file queries fall back to grep |
| Weekly: `--refresh` | NOT auto-scheduled; you remember to run it (or set a `/loop 7d "./scripts/lifecycle/preflight.sh --refresh"`) | Governance debt accumulates silently |
| Monthly: doctrine review | NOT enforced; calendar reminder | Doctrine ages out of sync with code |

If you want any of these auto-scheduled, use `/loop <interval> <command>` or `/schedule create <cron-expression>`.
