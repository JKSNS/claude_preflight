# scripts/session/

The anti-forgetting half: what the agent is shown at session start and after compaction.

| File | What it does |
|---|---|
| `compile-session-start.sh` | Builds the session-start bundle: mission, design spine, doctrine and binding memory, under a token cap. |
| `context-pack.sh` | Writes `.agent/context-packs/current.md` from doctrine, memory and status. |
| `prime-session.sh` | Primes a session by hand when the SessionStart hook isn't wired. |
| `session-synthesize.sh` | Distills session signal into governance candidates. Makes model calls. |

The gate doesn't depend on any of these. Delete the folder if you only want enforcement.
