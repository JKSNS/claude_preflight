#!/usr/bin/env bash
# soul.sh - manage SOUL.md (per-project agent persona)
#
# Per-project persona swap inspired by Hermes' SOUL.md, reframed as
# functional personas (caveman saves tokens; debugger spends tokens to miss
# less on tricky bugs; low/high-cortisol shifts tone). Activated
# by writing SOUL.md at project root; consumed by the SessionStart bundle
# Section 0 (no per-message injection in v1)
#
# Two caveats: caveman can quietly make answers worse, so Section 0 of the
# bundle always names the active persona; and the saving to measure is
# tokens per task, not per turn, which belongs in your usage tracking and
# not in this script
#
# Usage:
#   soul.sh set <persona>          # write SOUL.md with this persona
#   soul.sh clear                  # remove SOUL.md → default behavior
#   soul.sh show                   # cat current SOUL.md
#   soul.sh current                # print active persona name (or "none")
#   soul.sh list                   # list available personas + current
#
# Available personas (governance/templates/personas/*.md):
#   caveman concise technical debugger silly low-cortisol high-cortisol

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SOUL_FILE="$PROJECT_ROOT/SOUL.md"
TEMPLATE_DIR="$PROJECT_ROOT/governance/templates/personas"

usage() {
    sed -n '4,22p' "$0" | sed 's/^# //; s/^#//'
    exit "${1:-0}"
}

list_personas() {
    if [ ! -d "$TEMPLATE_DIR" ]; then
        echo "(no personas directory at $TEMPLATE_DIR)" >&2
        return 1
    fi
    ls "$TEMPLATE_DIR"/*.md 2>/dev/null | xargs -n1 basename | sed 's/\.md$//'
}

current_persona() {
    if [ ! -f "$SOUL_FILE" ]; then
        echo "none"
        return 0
    fi
    # Look for the `<!-- persona: NAME -->` marker
    local p
    p=$(grep -oE '<!-- persona: [a-z0-9-]+' "$SOUL_FILE" 2>/dev/null \
        | head -1 \
        | sed 's/<!-- persona: //')
    echo "${p:-custom}"
}

cmd_set() {
    local name="${1:-}"
    [ -n "$name" ] || { echo "usage: soul.sh set <persona>" >&2; exit 2; }
    local tpl="$TEMPLATE_DIR/${name}.md"
    if [ ! -f "$tpl" ]; then
        echo "unknown persona: $name" >&2
        echo "available:" >&2
        list_personas | sed 's/^/  /' >&2
        exit 1
    fi
    {
        echo "<!-- SOUL.md - agent persona for this project."
        echo "     Manage via \`./scripts/extras/soul.sh\`. Next session picks up changes. -->"
        echo ""
        echo "<!-- persona: $name -->"
        echo ""
        cat "$tpl"
    } > "$SOUL_FILE"
    echo "set persona: $name"
    echo "(SessionStart bundle Section 0 will activate it on next session)"
}

cmd_clear() {
    if [ -f "$SOUL_FILE" ]; then
        rm -f "$SOUL_FILE"
        echo "cleared SOUL.md → default behavior on next session"
    else
        echo "SOUL.md already absent"
    fi
}

cmd_show() {
    if [ ! -f "$SOUL_FILE" ]; then
        echo "(no SOUL.md - default behavior)" >&2
        return 0
    fi
    cat "$SOUL_FILE"
}

cmd_current() {
    current_persona
}

cmd_list() {
    local cur; cur="$(current_persona)"
    echo "Available personas:"
    list_personas | while read -r p; do
        if [ "$p" = "$cur" ]; then
            echo "  * $p  (active)"
        else
            echo "    $p"
        fi
    done
    if [ "$cur" = "none" ]; then
        echo ""
        echo "Active: (none - default behavior)"
    elif [ "$cur" = "custom" ]; then
        echo ""
        echo "Active: custom (SOUL.md hand-edited; no persona marker found)"
    fi
}

case "${1:-}" in
    set)     shift; cmd_set "$@" ;;
    clear)   cmd_clear ;;
    show)    cmd_show ;;
    current) cmd_current ;;
    list|ls) cmd_list ;;
    -h|--help|"") usage 0 ;;
    *) echo "unknown subcommand: $1" >&2; usage 2 ;;
esac
