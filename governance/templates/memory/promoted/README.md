# memory/promoted/

Archive for inbox entries whose rule now lives in a canonical doc.

A note lands here at the end of a successful promotion: the statement was captured in
`../inbox.md`, tracked as a candidate in `governance/PROMOTION_QUEUE.md`, written into
its target doctrine file, and pointed at from `../index.md`. Moving the original entry
here keeps the inbox a working queue instead of a growing log, without discarding
where the rule came from.

`scripts/governance/memory-promote.sh` prints this as the last step of a promotion. It does not
perform the move - that is a deliberate edit.

Nothing leaves this folder under normal operation. If a rule is later withdrawn, the
doctrine edit is the real change; this entry stays as the record of its origin.

Currently empty except `.gitkeep`, which exists so git tracks the directory.

## Do you need this?

No script reads it. Delete it and promotion still works - you lose the trail from a
rule in doctrine back to the session where a human first said it. Keeping that
provenance as files rather than relying on history is a personal preference;
`git log -S` over `inbox.md` finds the same thing.
