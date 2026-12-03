# ANTI-PATTERNS

Failure modes that have surfaced before. Each entry has provenance so that future agents can judge edge cases instead of blindly following the rule.

## Format

```
### <short name>

Failure:    <how the mistake manifests>
Why bad:   <consequence>
Required:  <the correct behavior>
Prevention: <hook, policy, check, or doc that catches it>
Provenance: <incident reference, date, source>
```

## Starter set

### Requiring the human to repeat durable instructions

Failure:    The human gives a stable preference, rule, or invariant; the agent treats it as session-local.
Why bad:    Knowledge does not accumulate; the human becomes the project memory.
Required:   Capture the instruction in `memory/inbox.md`, add a candidate to `PROMOTION_QUEUE.md`, and propose a target canonical doc in the same response.
Prevention: `scripts/governance/governance-check.sh` warns when high-confidence inbox items are older than the threshold without promotion.

### Prose-only enforcement of a critical rule

Failure:    A rule lives only in Markdown and gets rationalized around in practice.
Why bad:    Agents under pressure interpret prose flexibly; binding force is needed.
Required:   Critical rules carry a Cedar policy, hook, or CI check. `policy-map.md` is the source of truth.
Prevention: `scripts/governance/governance-check.sh` flags rules in `policy-map.md` whose enforcement column is empty or missing.

### Stale architecture belief

Failure:    Agent relies on an architecture doc that no longer matches the repo.
Why bad:    Recommendations and edits are aimed at code that does not exist.
Required:   Verify architecture claims against the current file tree before acting on them.
Prevention: Drift detection in `scripts/governance/governance-check.sh` compares declared modules to actual paths.

### Self-review on a non-trivial change

Failure:    The agent that authored the change is the same agent that approves it.
Why bad:    Correctness, security, and design blind spots go unchallenged.
Required:   An independent reviewer (Codex, devil's advocate, or human) must approve any change above the doc class.
Prevention: `governance/policy/cedar/review.cedar` denies when `author_agent == reviewer_agent` for non-doc classes.

### Bypassing a failing check to land a change

Failure:    Tests fail, hooks fail, policy denies - agent uses `--no-verify`, `--force`, or disables the check.
Why bad:    The check exists because someone learned the hard way. Bypassing it deletes the lesson.
Required:   Diagnose the underlying issue. If the check is wrong, propose an amendment with rationale.
Prevention: `governance/policy/cedar/git.cedar` denies hook-skip and force-push to protected branches.

### Treating inbox memory as authoritative

Failure:    Agent acts on a `memory/inbox.md` item before it has been validated and promoted.
Why bad:    Inbox is a capture buffer, not project truth. Acting on it short-circuits the promotion lifecycle.
Required:   Treat inbox as candidate-only. Promote it through the lifecycle in `GOVERNANCE.md` before relying on it.
Prevention: Items in `memory/inbox.md` carry no `confidence` until promoted.

### Suggesting CI / GitHub Actions as natural project progression

Failure:    Agent proposes CI workflows, `.github/workflows/` additions, or references CI as the enforcement / deployment target as a natural next step.
Why bad:    Project enforcement is via hooks + tests + self-test runner on developer machines; CI is not the model. Suggesting it sets the wrong mental model and adds maintenance the user did not ask for.
Required:   Frame test guards as "fails self-test" or "guarded by `tests/X.py`" or "captured in `scripts/measure/self-test.sh`". Do not reference CI in commit messages or design docs as an implicit deployment target. Engage with CI only when the user has explicitly asked for it or named a specific service.
Prevention: text-only doctrine; agent self-polices. Applies to GitHub Actions, CircleCI, GitLab CI, Jenkins, Buildkite, equivalents. Existing workflow files belong in `governance/templates/.github/workflows/` so they ship into target projects only on explicit opt-in.
Provenance: user feedback 2026-05-19; `PROMOTION_QUEUE.md` 2026-05-19 entry; auto-memory `feedback_no_ci_suggestions.md`. Promoted 2026-05-22.

### AI-tell formatting in source code

Failure:    Source comments include decorative banner separators (`# =====` / `# ----------`), markdown headers inside `#` comments (`#### Header`), AI marketing vocab (`comprehensive` / `robust` / `seamlessly` / `leverage` / `utilize` / `elegant` / `powerful` / `intuitive`), narration prose ("We will now" / "It is important" / "Note that" / "Let's"), or self-referential AI artifacts (tool-generation credit lines / AI co-author trailers) inside source files.
Why bad:    Code reads as machine-generated even when it isn't; signals to readers the author didn't think about the code; undermines trust in the codebase. Distinct from the user-facing rule that creative CLI output to the user IS fine - the failure mode is specifically in source comments and docstrings.
Required:   Code comments are professional and concise: short, substantive section labels (e.g., `# subcommands`); no decorative separators; no marketing vocab; no narration. Creative ASCII / banner output to the user at runtime is allowed and welcome - the rule applies to source comments and docstrings, not to the script's runtime output.
Prevention: text-only doctrine for now. Audit on demand via documented grep patterns. Future: a tests/ comment-style linter scanning for the banned patterns.
Provenance: user verbatim 2026-05-21 - "I want you to run an audit on what we have and just make sure that when code is being generated, comments in the code are professional and concise, and there's no AI like formatting." Auto-memory `feedback_doc_standards.md`. Audit 2026-05-21 found 11 instances across 5 files; all cleaned up 2026-05-22. Promoted 2026-05-22.
