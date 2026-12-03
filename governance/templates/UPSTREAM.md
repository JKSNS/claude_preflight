# UPSTREAM

Living provenance log for every external code, tool, snippet, dataset, or capability brought in-tree from outside this project. Append-only. Newest at top within each day.

## Why this file exists

Vendor-in commits without provenance are how supply-chain risk and silent methodology drift enter a project. This file is the gate. Every commit that adds files under `vendor/`, `third_party/`, `upstream/`, `vendored/`, or any equivalent staging path requires a matching entry here BEFORE it can land. The entry must answer the five-question METHODOLOGY schema below.

The rule is not "describe what you imported." It is "answer what methodology you are inheriting and how it changes ours." Imported code that is not described methodologically is dead weight at best and risk surface at worst.

The gate is enforced by `governance/policy/cedar/upstream.cedar` (when present) and verified by `./scripts/governance/governance-check.sh`. Bypass requires `.agent/.gate-approve` after the agent has shown the proposed entry inline to the human. There is no shell-global bypass.

## Entry format

Day header `## YYYY-MM-DD`, then one section per intake. The five METHODOLOGY questions are not a checklist to satisfy - they are the actual review.

```
### HH:MM ZONE - <vendor source basename>

**Source**:          <upstream URL>
**Pinned to**:       <commit hash | release tag | content hash>
**License**:         <SPDX identifier or "see LICENSE at <path>">
**Files vendored**:  <relative paths under this repo>
**Renewal trigger**: <observable condition that forces re-review - CVE on dep,
                       upstream maintainer change, every 90 days, etc.>
**Expiry**:          <YYYY-MM-DD by which this entry must be re-validated;
                       default 90d>

#### Methodology

1. **What story does this tool tell?**
   <one paragraph: the architectural narrative, the problem it solves, why
    it exists, what worldview it assumes>

2. **What sequence does it embed?**
   <numbered list: the operational sequence the tool enforces or assumes - its internal protocol, the order of operations it imposes on a caller>

3. **What conditions / triggers does it encode?**
   <list: the rules / constraints / triggers baked into its logic - what fires what, what gates what, what is implicitly required>

4. **Adopt-as-is / improve / contribute - which?**
   <one of the three with a one-paragraph justification:
     - adopt-as-is: using upstream unchanged, accepting their methodology
     - improve: forking locally, diverging on specific points, not upstreaming
     - contribute: forking locally with intent to upstream the changes>

5. **What changes in our methodology/ tree as a result?**
   <list: which docs in methodology/ get updated, which protocols get added
    or modified, which principles get cited or revised, which decisions ADRs
    get opened. If nothing changes, the intake was either trivial or
    under-examined.>

#### Audit trail

- Provenance check (G1): <PASS | FAIL - link to /codex:intake output>
- Source / supply-chain check (G2): <PASS | FAIL - link>
- Behavior validation (G3): <PASS | FAIL | N/A - link to sandbox transcript>
- Approving human: <name>
- Approving commit: <hash>

---
```

## Renewals

When a renewal trigger fires (CVE, upstream maintainer change, expiry date hit, dependency CVE), open a NEW entry under today's day header. **Do not edit the prior entry** - append the new one. The renewal entry references the prior commit hash and answers the same five questions plus a sixth: *What changed since the last entry, and does our methodology need to change accordingly?*

## How to write a good entry

- "Adopt-as-is" is rare and should make you nervous. Most external code embeds methodology that conflicts with yours; either you reconcile that explicitly or you inherit drift silently.
- Question 5 is the load-bearing one. An entry where nothing in `methodology/` changes as a result is either a trivial intake or an under-examined one.
- An entry that does not survive the human's question *"what would I have done differently with this knowledge?"* is theater. The audit trail above the methodology section makes the audit reproducible; the methodology section makes the audit consequential.
- Pre-compiled binaries are refused at the gate. If a vendor entry is justified to bypass that fence, the justification appears here under a sixth heading `**Binary justification**` with the human's signed-off rationale.
