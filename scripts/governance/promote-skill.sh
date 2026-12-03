#!/usr/bin/env bash
# promote-skill.sh - graduate a repeatable methodology into an INVOCABLE skill,
# through the human ratify gate
#
# The human-gated counterpart to Hermes Agent's autonomous skill curator (ADR 0007):
# a methodology matures into a skill or a gate instead of staying prose-only, but
# here the graduation is staged for human ratification, never self-applied. The
# agent proposes; the human ratifies
#
# Usage:
#   promote-skill.sh <skill-name> --from <source> [--desc "one-line description"]
#     <skill-name>   kebab-case (e.g. drift-audit, doc-currency)
#     --from <src>   provenance - an ADR (methodology/decisions/000N…), a PROTOCOL
#                    section, or a memory slug. Recorded in the skill so it traces back
#     --desc "…"     what the skill does (omit it and the stub asks the ratifier to fill it in)
#
# It scaffolds a SKILL.md stub and STAGES it to the ratify queue (target:
# skills/<name>/SKILL.md). On `/preflight --ratify` the human reviews and applies it;
# only then is it a live skill. Nothing becomes invocable without that approval
set -uo pipefail
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

NAME="" ; SRC="" ; DESC=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --from) SRC="${2:-}"; shift 2 ;;
        --desc) DESC="${2:-}"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        -*) echo "unknown flag: $1" >&2; exit 2 ;;
        *) [ -z "$NAME" ] && NAME="$1"; shift ;;
    esac
done

[ -n "$NAME" ] || { echo "usage: promote-skill.sh <skill-name> --from <source> [--desc \"…\"]" >&2; exit 2; }
echo "$NAME" | grep -qE '^[a-z][a-z0-9-]+$' || { echo "skill-name must be kebab-case [a-z0-9-]" >&2; exit 2; }
[ -n "$SRC" ] || { echo "--from <source> is required (provenance: ADR / PROTOCOL / memory slug)" >&2; exit 2; }
[ -x scripts/governance/ratify-queue.sh ] || { echo "scripts/governance/ratify-queue.sh not found - is this a governed project?" >&2; exit 2; }

[ -n "$DESC" ] || DESC="TODO(ratifier): one-line description of what /$NAME does"
TARGET="skills/$NAME/SKILL.md"
if [ -e "$TARGET" ]; then
    echo "skill already exists: $TARGET - edit it via the ratify flow instead" >&2; exit 3
fi

PROPOSED="$(mktemp /tmp/skill-XXXXXX.md)"
cat > "$PROPOSED" <<EOF
---
name: $NAME
description: $DESC
trigger: /$NAME
---

# /$NAME

> Graduated from methodology via \`scripts/governance/promote-skill.sh\`. Provenance: \`$SRC\`.
> Human-ratified (ADR 0007: methodology matures into a skill or a gate, never
> prose-only; graduation is staged, never self-applied).

## When to use

TODO(ratifier): the trigger condition - when should the agent invoke this.

## Procedure

TODO(ratifier): the repeatable steps, lifted from $SRC. Keep them executable and
specific; if a step is enforceable, point at the gate/test that enforces it rather
than restating it as prose.

## Enforcement

TODO(ratifier): how this is kept accurate - the self-test suite, gate, or check that
fails if the procedure is violated. A skill with no enforcement is prose; pin it.
EOF

scripts/governance/ratify-queue.sh stage "$TARGET" "$PROPOSED" mutation \
  "promote-skill: graduate methodology ($SRC) into the /$NAME skill - stub for human ratification (gated, not auto-curated)"

echo ""
echo "Staged skill /$NAME for ratification (from: $SRC)."
echo "  Fill the TODO sections, then: /preflight --ratify   (review + apply -> $TARGET)"
echo "  Until ratified, /$NAME is NOT a live skill - that's the gate, by design."
