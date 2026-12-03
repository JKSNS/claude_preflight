# amendments/

Seed directory for `governance/amendments/` in an adopting project: numbered, dated records of changes to ratified doctrine.

## Why it exists

The constitution sits at the top of the authority order, and its rule 7 says agents may propose amendments but may not ratify them. That rule only works if there is a fixed place where a proposed doctrine change can sit, in writing, before a human accepts it. Without one, doctrine changes land as silent edits to `CONSTITUTION.md` and nobody can reconstruct what changed or why.

An amendment is that paper trail: the change, its rationale, scope, affected docs, affected policies, tests required, and rollback path. The lifecycle is defined in `governance/templates/GOVERNANCE.md` under "Amendment process" - open the proposal, run the adversarial review, update the policy and its tests, get `./scripts/measure/self-test.sh` green, mark it `accepted` only after explicit human approval, then update `CONSTITUTION.md`, `policy-map.md`, and `memory/index.md` in the same change.

## Files

| File | What it is |
|---|---|
| `.gitkeep` | Empty marker so git tracks an otherwise empty directory. |

The directory ships empty on purpose. Amendments are project content, not bundle content - the ones you write belong to your repo, not to this template tree. Nothing here is copied into a target project; `scripts/governance/governance-init.sh` creates the destination directory directly.

Naming convention when you add one: `<NNNN>-<short-kebab-slug>.md`, zero-padded, sequence never reused. Same shape as the ADRs under `methodology/decisions/`.

## Do adopters need it?

`scripts/governance/governance-init.sh` creates `governance/amendments/` in the target repo at every tier. `scripts/governance/governance-check.sh` only requires it to exist at tier 3.

Delete it and nothing breaks below tier 3. At tier 3, `governance-check.sh` fails with `governance/amendments missing`, and the amendment process described in `GOVERNANCE.md` has no landing spot, which pushes doctrine edits back into being untracked.

## Preference, not necessity

Keeping amendments (changes to binding rules) in a tree separate from ADRs (`methodology/decisions/`, technical and organizational choices) is a personal preference. The two answer different questions: "why is the system built this way" versus "what rules changed and who approved them." Mixing them makes the second question harder to answer.

To invert it: record doctrine changes as ADRs instead, delete this directory, remove `governance/amendments` from the tier 3 list in `scripts/governance/governance-check.sh`, and drop the `mkdir` block in `scripts/governance/governance-init.sh`.
