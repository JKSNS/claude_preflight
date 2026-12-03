# memory/stale/

Archive for memories that current repo state has contradicted.

`governance/templates/CONSTITUTION.md` ranks current repo state above memory. A file
describing a script, path, or rule that no longer exists is worse than no memory at
all, because the agent will act on it. When that happens the file moves out of
`../active/` to here, and its line comes out of `../index.md`.

Arrives: a promoted memory stopped matching the repo. Leaves: it does not. If the
situation it described returns, promote a fresh memory rather than reviving this one.

Stale is not rejected. A stale memory was correct when written and was overtaken by
events; a rejected candidate was never adopted in the first place.

Currently empty except `.gitkeep`, which exists so git tracks the directory.

## Do you need this?

No script reads it. Delete it and the load-bearing half of the job still has to
happen - pulling the contradicted file out of `active/` and its pointer out of
`index.md`. Where the file goes afterwards is bookkeeping, and keeping it at all is a
personal preference.
