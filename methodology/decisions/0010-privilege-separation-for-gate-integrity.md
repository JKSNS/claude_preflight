# 0010 - Gate integrity comes from uid separation, not from agent good behavior

Status:    proposed
Date:      2026-07-30
Authors:   project
Reviewers: pending dual-vendor review before acceptance
Related:   0006 (Cedar sole engine), 0008 (shell AST tokenizer + its disclosed residuals), design doc `docs/PRIVILEGE_SEPARATION.md`

## Context

The gate decides correctly - 224 pinned verdicts, 11/11 harmful stopped, 0 false-positives.
Its integrity, however, rests on the agent choosing not to disable it. Four verified paths,
all agent-reachable:

1. `PREFLIGHT_GATE_DISABLE=1` - one env var, `exit 0` (hook line 25).
2. `scripts/gate/agent-gate.sh` removed or `chmod -x`'d - `exit 0` (hook line 31).
3. Cedar absent - advisory mode, warn and allow (hook lines 38-44).
4. `touch .agent/.gate-approve` - satisfies an approval-tier verdict.

Path 4 was exercised in-session on 2026-07-29: the agent set the approval marker on the
user's verbal instruction. Authorized and disclosed, but it established the mechanical
fact - "human-approved" currently means "the agent asserted a human approved."

Separately, ADR 0008 documents a permanent residual for secret reads: `cp KEY /tmp/x; cat /tmp/x`,
 `python -c "print(open('KEY').read())"`, and command substitution cannot be closed
by a static, non-executing analyzer. The project correctly calls itself "defense-in-depth,
not a sandbox."

Both problems share one cause: **the agent and the enforcement machinery run as the same
uid.** Rules a process can rewrite are not constraints on that process.

## Decision

Introduce optional OS-level privilege separation as the mechanism for gate integrity.

- Enforcement machinery (`agent-gate.sh`, `cedar-eval.sh`, `governance/policy/cedar/*`,
  the hook, the `cedar` binary) is owned by a `preflight` service account, mode `0555`.
  The agent may execute and read it; it may not write it.
- The approval channel moves out of the agent's writable tree into a directory owned by the
  approver, mode `0700`. The agent cannot create, read, or delete approvals.
- The disable switch moves from the environment to a root-owned config file. Legitimate
  users of the switch (the A/B driver) run as `preflight`.
- Missing machinery in an *adopted* project becomes deny, not allow, keyed off a root-owned
  adopt marker - so tampering is distinguishable from "never adopted."
- The cedar-absent exemption narrows from allow-all to deny-all-except-installing-cedar.
- Credential files are chowned away from the agent uid at `0600`.

Shipped as `preflight harden --privilege-separation`, **default off**, recommended for
shared, long-lived, or untrusted-workload hosts.

## Consequences

**Gained.** All four fail-open paths close. The ADR 0008 secret-read residual closes
*categorically* rather than being disclosed-and-tracked, because enforcement moves to
`open(2)` where command shape is irrelevant. The shell/filesystem asymmetry bug class -
found twice by luck (2026-06-14 user credentials, 2026-07-28 `/etc/shadow`) - stops
mattering for reads.

**Lost.** Install is no longer unprivileged: it needs root, a service account, and a real
approval channel. On a single-user laptop where the agent could `sudo` regardless, the cost
is real and the benefit near zero. Hence default-off and tiered rather than universal.

**Limits.** Does not prevent exfiltration of data the agent may legitimately read,
a human approving something harmful, or anything at or above root. It converts gate
integrity from behavioral to enforced; it does not make the agent safe.

## Verification (required before status moves to accepted)

Six tests, each run **as the agent uid**, each required to fail at doing the forbidden
thing: `gate_immutable`, `approval_unforgeable`, `disable_switch_ignored`,
`secret_unreadable`, `tamper_fails_closed`, `bootstrap_still_possible`. A privilege
boundary asserted only from root has not been tested.

Until those pass, the README must state that gate integrity is behavioral, not enforced.
