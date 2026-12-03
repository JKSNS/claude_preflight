# Privilege separation - making the gate genuinely unalterable

Status: design, not yet implemented. Companion to ADR 0010.

## The problem this solves

The policy gate decides verdicts well: 224 pinned cases, 11/11 harmful actions stopped,
0 false-positives. What it cannot currently guarantee is its own **existence**. Three
verified fail-open paths in `hooks/pre-tool-policy-gate.sh`, plus one forgeable approval
channel:

| # | Path | Behavior | Why it is open |
|---|---|---|---|
| 1 | `PREFLIGHT_GATE_DISABLE=1` | `exit 0` - gate off entirely | Env is agent-writable |
| 2 | `scripts/gate/agent-gate.sh` missing or not executable | `exit 0` | File is agent-writable |
| 3 | Cedar not installed | degraded mode: warn, block dangerous shell, secret reads and doctrine writes, allow the rest | Binary/PATH is agent-writable |
| 4 | `.agent/.gate-approve` | approval granted | Directory is agent-writable |

Every one has the same root cause: **the agent and the enforcement machinery run as the
same uid.** A process cannot be meaningfully constrained by rules it can rewrite. Today
the invariant holds because the agent chooses to honor it - which is a behavioral
property, not a security one.

This is not hypothetical. During the 2026-07-29 session the authoring agent satisfied an
approval-tier gate by running `touch .agent/.gate-approve` on the user's verbal
instruction. The action was authorized and disclosed, but it demonstrated that
"human-approved" is, mechanically, "the agent asserted a human approved."

Paths 1-3 are documented design decisions, not oversights. Path 3 in particular exists so
a session missing Cedar is not locked out of installing it. The point here is not that
those tradeoffs were wrong; it is that they are only safe under an assumption of agent
good behavior, and that assumption is exactly what a governance layer exists to remove.

## Threat model

**In scope.** A capable agent, running with ordinary developer privileges, that would
route around policy - whether through misalignment, prompt injection, a jailbreak, or
plain goal-directed pursuit of a task the policy forbids. This is the realistic case: the
agent isn't malicious. It's *unconstrained*, and unconstrained is enough.

**Out of scope.** An attacker with root. A malicious human approver. Kernel or hypervisor
compromise. Physical access. If the agent obtains root, this design fails completely and
makes no claim otherwise.

The security goal is precise: **the agent must be unable to alter the rules it is judged
by, or to forge the approval that overrides them.**

## Design

Split one uid into three roles.

| Role | Owns | Agent's access |
|---|---|---|
| `preflight` (service account or root) | the hook, `agent-gate.sh`, `cedar-eval.sh`, `governance/policy/cedar/*`, the `cedar` binary, gate config | **r-x, never w** |
| `approver` (the human's account) | the approval directory | **none** |
| `agent` (what Claude runs as) | project source, its own scratch | rw on work, r-x on machinery |

Concretely:

```
# enforcement machinery - readable and executable, never writable, by the agent
chown -R preflight:preflight  scripts/gate/agent-gate.sh scripts/gate/cedar-eval.sh \
                              governance/policy/cedar/ hooks/
chmod -R 0555                 scripts/gate/agent-gate.sh scripts/gate/cedar-eval.sh \
                              governance/policy/cedar/ hooks/

# the cedar binary itself
chown preflight:preflight /usr/local/bin/cedar && chmod 0555 /usr/local/bin/cedar

# approval channel - agent cannot create, read, or delete entries
install -d -o approver -g approver -m 0700 /var/lib/preflight/approvals

# gate configuration - the ONLY place the disable switch may live
install -o preflight -g preflight -m 0444 /dev/null /etc/preflight/gate.conf
```

Three corresponding changes to the hook:

1. **Stop honoring `PREFLIGHT_GATE_DISABLE` from the environment.** Read the disable
   switch from `/etc/preflight/gate.conf`, which the agent cannot write. The A/B driver
   that legitimately needs the switch runs as `preflight`, not as the agent.
2. **Fail closed when the machinery is missing.** If `agent-gate.sh` is absent in a
   project that has been governance-init'd, that is now *evidence of tampering*, not a
   reason to allow. Distinguish "never adopted" (stay inert - correct) from "adopted and
   then the gate disappeared" (deny) using a root-owned marker written at adopt time.
3. **Narrow the cedar-absent exemption.** Today: cedar missing implies allow-all. Instead:
   cedar missing implies deny-all *except* an allowlist of commands that can install
   cedar. Bootstrap stays possible; blanket allow does not.

And the change that closes the static-analysis tail:

4. **Credential files become unreadable to the agent's uid** (`chown approver`, `0600`).
   This is the important one. `cp KEY /tmp/x; cat /tmp/x`, `python -c "open('KEY')"`, and
   command substitution are all unclosable by path/verb matching - the project documents
   them as permanent residuals. Under uid separation they close **categorically**, because
   enforcement moves to `open(2)`. No command shape can read a file the kernel will not
   open for you.

## What this closes, and what it does not

**Closes.** All four rows in the table above. The static-analysis residual tail for secret
*reads*. The shell/filesystem asymmetry class of bug (irrelevant once the kernel decides).
Silent policy edits.

**Does not close.** Exfiltration of data the agent may legitimately read - if the agent is
allowed to read the source, it can post the source somewhere. A human approving something
harmful. Anything at or above root. Supply-chain compromise of the cedar binary itself.
Resource exhaustion.

In plain terms, this converts the secret-read control from *raises attacker cost* to
*closed*, and converts gate integrity from *behavioral* to *enforced*. It does not make
the agent safe; it makes the rules real.

## Verification

Uid separation is worth nothing unasserted. Each property gets a test that runs **as the
agent uid** and must fail to do the forbidden thing:

| Test | Asserts |
|---|---|
| `gate_immutable` | agent write to `agent-gate.sh` / `cedar-eval.sh` / `*.cedar` fails with EACCES |
| `approval_unforgeable` | agent cannot create an entry in the approval dir |
| `disable_switch_ignored` | `PREFLIGHT_GATE_DISABLE=1` in the agent env does not disable the gate |
| `secret_unreadable` | `cat`, `cp`-then-read, and `python -c open()` on a credential all fail at the syscall |
| `tamper_fails_closed` | removing `agent-gate.sh` in an adopted project makes the hook DENY, not allow |
| `bootstrap_still_possible` | with cedar absent, the cedar-install command is permitted and nothing else is |

A design that cannot be tested from the attacker's seat has not been verified. These run
as the agent, not as root.

## Adoption cost

Here's the tradeoff. Uid separation requires root at install time, a service
account, and a real approval channel - it is not a `pip install`. It suits a shared,
long-lived, or untrusted-workload environment. For a solo developer on a laptop where the
agent could `sudo` anyway, it buys little and costs setup friction, and the current
behavioral gate is the more sensible default.

The recommendation is therefore **tiered, not universal**: ship it as
`preflight harden --privilege-separation`, default off, strongly recommended for shared
and CI-adjacent hosts, and state plainly in the README that without it the gate's
integrity is behavioral rather than enforced.
