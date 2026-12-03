# DECISIONS

Architecture Decision Records. One file per decision, numbered in order. Each ADR captures a single technical or organizational choice that the project will live with.

The discipline: if a future agent has to ask "why did we do it this way," the answer should be findable here.

## Scope

Write an ADR when the choice is:

- Architectural - affects how components fit together.
- Operational - affects how the project is run, deployed, or maintained.
- Doctrinal - affects the rules an agent must follow (these usually require an amendment under `governance/amendments/` as well).
- Reversible only at significant cost.

Routine implementation choices that any reasonable contributor would make the same way do not need an ADR. The bar is "we considered alternatives."

## File naming

`<NNNN>-<short-kebab-slug>.md` - zero-padded sequence, never reused. `0000-template.md` is the starting point.

## Status lifecycle

`proposed` → `accepted` → (`superseded by NNNN` | `deprecated`)

A `superseded` ADR stays in place; deletion would erase the history of how thinking changed. The new ADR links back.

## See also

- `0000-template.md` - copy this to start a new ADR
- `methodology/insights/` - for reasoning chains that are not yet decisions
- `governance/amendments/` - for changes to binding rules
