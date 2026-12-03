# scripts/gate/

The enforcement path. The PreToolUse hook hands each tool call to these two scripts and blocks
the call on deny.

| File | What it does |
|---|---|
| `agent-gate.sh` | Takes a normalized action, picks its policy class and asks Cedar for a verdict. Fails closed. |
| `cedar-eval.sh` | Tokenizes the command or path into the flags the Cedar policies read, then runs `cedar authorize`. Most verdicts are decided by what this file extracts. |

Delete this folder and the hook has nothing to call, so there's no enforcement. The policies
themselves live in `governance/policy/cedar/`.
