# templates/memory/

The memory lifecycle skeleton copied into an adopting project. A place for things learned during
work to become rules, instead of being repeated every session.

## Why it exists

An instruction given once tends to be given again. The failure this structure targets is a rule
that gets restated in every session but never written down anywhere the agent reads at startup.

The lifecycle moves a note from a scratch capture toward either enforcement or the bin, and makes
its current state visible from its location alone.

## The lifecycle

```
inbox.md  ->  active/  ->  promoted/   (became doctrine or policy)
                       ->  stale/      (no longer true)
                       ->  rejected/   (considered and declined)
```

| Path | State |
|---|---|
| `inbox.md` | Raw captures. Anything worth remembering, unsorted |
| `index.md` | The catalogue the agent reads at session start |
| `active/` | Live entries currently shaping behavior |
| `promoted/` | Entries that became a document or an enforced rule |
| `stale/` | Entries that were true once and are not now |
| `rejected/` | Entries considered and deliberately declined |

`active/` ships with three worked examples (`deployment.md`, `security.md`, `workflow.md`) so the
format is clear. They are illustrations, not rules to adopt.

## The promotion step

`scripts/governance/memory-promote.sh` moves entries forward, and `governance/PROMOTION_QUEUE.md` holds
candidates awaiting a decision. Promotion is the point of the structure: a note in `active/`
influences the agent, but a rule in doctrine with a matching entry in `policy-map.md` is
enforceable.

## Do you need this?

Only if you use memory promotion. The policy gate, the tests and the session bundle work without
it. If you delete it, `memory-promote.sh` has nothing to operate on and the bundle just reports
no constraints loaded.
