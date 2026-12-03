# 0004 - Enforcement is hooks + tests + self-test, not CI

Status:    accepted
Date:      2026-05-25
Authors:   project
Reviewers: dual-vendor where required

## Context

The conventional reflex for "enforce a rule" is a CI job (GitHub Actions). This project has explicitly rejected CI as a *coherence/enforcement* mechanism. The rule lived in memory and the session-start doctrine but had no decision record explaining why - so a future agent could reasonably re-propose CI without knowing it was already considered and declined.

## Decision

Enforcement runs locally: PreToolUse policy gates (hooks), the test suite, and `self-test.sh`. CI is not used as a gate. New enforcement lands as a hook, a policy, a test, or a self-test suite - never as a workflow.

## Alternatives considered

- **CI gates (GitHub Actions)** - rejected: out-of-repo, slower feedback loop, requires a hosted runner and network, and pushes enforcement off the developer's machine where the agent operates. The bundle's model is enforcement *at action time*, which CI cannot provide.

## Consequences

- **Positive** - enforcement is local, fast, offline, and fires at the moment of the action rather than after a push.
- **Negative** - no cloud-side gate on a shared remote; relies on hooks being installed (`governance-check.sh` verifies hook registration).
- **Reversibility** - cheap, but reversing it is cheap technically but changes the enforcement model; treat as sticky once adopted.

## References

- Related: `hooks/`, `scripts/measure/self-test.sh`, `governance/templates/ANTI_PATTERNS.md` (no-CI anti-pattern)
