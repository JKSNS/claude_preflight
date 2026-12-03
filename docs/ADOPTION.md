# Adoption cost

What installing this costs, measured rather than estimated. Read this before running
`install.sh`.

## What lands in your repository

| Flow | Added | Size |
|---|---|---|
| New project (`install.sh`) | 52 paths (45 files, 7 directories) | ~8,750 lines, ~334 KB |
| Existing project (`preflight-adopt.sh --apply`) | 47 paths (32 files, 15 directories) | 4,388 lines, ~194 KB |

Existing project also appends 17 entries to your `.gitignore`. Five of the directories it creates are
empty backup directories, created even when nothing needed backing up.

On a target with no existing `AGENTS.md`, adoption copies this project's own. That file opens by
describing *claude_preflight*, not your repository. Treat the copied doctrine as a template to
rewrite rather than a description of your project.

## What changes outside your repository

`install.sh` makes roughly 21 distinct changes beyond the target directory:

- Writes hook scripts into `~/.claude/hooks/` and skills into `~/.claude/skills/`
- Edits `~/.claude/settings.json` to register the lifecycle hooks
- Adds a crontab entry running the graph sync every five minutes
- Appends lines to `~/.bashrc` that start a background sync daemon on every new shell
- Conditionally installs packages when run as root or with passwordless sudo

`uninstall.sh` reverses the repository-local parts. Verify the crontab and shell-profile changes
by hand.

Until August 2026 the cron entry was written in one form and matched for removal in another, so
it survived uninstall and was re-appended on every update. That is fixed. If you installed
before then, check `crontab -l` for duplicate `graphify-sync` lines.

## Runtime cost

| Measure | Value |
|---|---|
| Gate latency, typical | p50 93 ms, p95 104 ms |
| Gate latency, loaded host | up to 1.2-1.5 s |
| Cedar evaluation itself | 3.05 ms |
| Full self-test | 42 s locally, 62 s in a fresh clone |
| Session bundle | ~48 KB, roughly 12K tokens |

Roughly 97% of per-call latency is process startup, not policy evaluation. Cedar decides in
about three milliseconds; the rest is spawning an interpreter. Anyone wanting a faster gate
should start there.

The session bundle is a recurring cost, not a one-time one: it is injected at every session
start and every compaction. Against a 200K context window that is about 6% consumed before any
work begins. The coherence benchmark in [`EVIDENCE.md`](EVIDENCE.md) measured what that buys,
and the answer was less than reading the repository directly. Whether the trade is worth it
depends on your window size and task shape.

## Surface you inherit

66 scripts, 22 test suites, 131 markdown files, roughly 23,200 lines of shell and Python. That
is a large surface for a governance layer and it is the main argument against adopting the whole
thing.

The policy gate alone is four moving parts: `scripts/gate/cedar-eval.sh`, `scripts/gate/agent-gate.sh`,
`hooks/pre-tool-policy-gate.sh`, and `governance/policy/cedar/`. If the full bundle is more
than you want, take that and leave the rest. Each standalone slice is listed in the root README.

## Test results depend on the host

`self-test.sh` reports 24/24 on a configured machine. Measured elsewhere:

| Environment | Result |
|---|---|
| Fresh clone, configured host | 24/24 |
| Empty `HOME` | 21/22 |
| No Cedar or graphify on `PATH` | 20/22 |
| Empty `HOME` and stripped `PATH` | 14/22 |
| Copy without `.git` | 19/22 |

The green number assumes a host that has already run `install.sh`. A genuinely fresh machine
will not reproduce it until the toolchain is present.

## Removing it

```bash
./uninstall.sh                 # from the bundle directory
./scripts/lifecycle/uninstall.sh         # from an adopting project
```

Both prompt before each removal and report what they removed rather than asserting
success. Check `crontab -l` and `~/.bashrc` afterwards.
