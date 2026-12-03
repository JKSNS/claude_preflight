#!/usr/bin/env bash
# milestone.sh - CRUD on MILESTONES.md
#
# Milestones are persistent goals (cross-session, survive compaction). Tasks
# (via Claude Code's TaskCreate) are session-local steps toward the active
# milestone. The two complement each other
#
# Usage:
#   milestone.sh new "<name>" "<acceptance>"   # adds Pending milestone, prints ID
#   milestone.sh list                          # show all grouped by status
#   milestone.sh active                        # show only Active (used by bundle)
#   milestone.sh activate <id>                 # Pending → Active
#   milestone.sh close <id>                    # Active → Done (timestamped)
#   milestone.sh block <id> "<reason>"         # any → Blocked
#   milestone.sh tree <id>                     # show milestone and its subtasks from the todo file
#   milestone.sh next-id                       # print the next M-NNN id (internal)

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
FILE="$PROJECT_ROOT/MILESTONES.md"

usage() {
    sed -n '4,17p' "$0" | sed 's/^# //; s/^#//'
    exit "${1:-0}"
}

if [ ! -f "$FILE" ]; then
    # Seed from template if present, otherwise create a minimal stub
    local_tpl="$PROJECT_ROOT/governance/templates/MILESTONES.md"
    if [ -f "$local_tpl" ]; then
        cp "$local_tpl" "$FILE"
    else
        cat > "$FILE" <<'EOF'
# Milestones

## Active

(none)

## Pending

(none)

## Done

(none yet)

## Blocked

(none)
EOF
    fi
fi

ts_today()  { date -u +%Y-%m-%d; }
ts_now()    { date -u +%Y-%m-%dT%H:%MZ; }

# Find the highest existing M-NNN id, return next
next_id() {
    local max
    max=$(grep -oE '^### M-[0-9]+' "$FILE" 2>/dev/null \
        | awk -F'-' '{print $2+0}' \
        | sort -n | tail -1)
    max="${max:-0}"
    printf 'M-%03d' $((max + 1))
}

# Print the section between "## <name>" and the next "## " heading (excluding the next heading)
section_body() {
    local name="$1"
    awk -v name="$name" '
        $0 ~ "^## " {
            if (in_section) exit
            if ($0 == "## " name) { in_section=1; next }
        }
        in_section { print }
    ' "$FILE"
}

# Replace the body of "## <name>" with the contents of $2 (a string)
replace_section() {
    local name="$1"
    local new_body="$2"
    local tmp
    tmp=$(mktemp)
    awk -v name="$name" -v new_body="$new_body" '
        $0 ~ "^## " {
            if (in_section) { in_section=0 }
            if ($0 == "## " name) {
                in_section=1
                print
                print ""
                print new_body
                next
            }
        }
        !in_section { print }
    ' "$FILE" > "$tmp"
    mv "$tmp" "$FILE"
}

# Remove a single milestone block (### M-NNN ... up to next ### or ##) from anywhere in the file
# Prints the removed block to stdout
extract_milestone() {
    local id="$1"
    local tmp removed
    tmp=$(mktemp)
    removed=$(mktemp)
    awk -v id="$id" -v removed="$removed" '
        BEGIN { in_block=0 }
        $0 ~ "^### " {
            if ($0 ~ "^### " id "([^0-9]|$)") {
                in_block=1
                print > removed
                next
            } else if (in_block) {
                in_block=0
            }
        }
        $0 ~ "^## " { if (in_block) in_block=0 }
        in_block { print > removed; next }
        { print }
    ' "$FILE" > "$tmp"
    cat "$removed"
    mv "$tmp" "$FILE"
    rm -f "$removed"
}

# Insert a milestone block at the top of the given section
insert_into_section() {
    local section="$1"
    local block="$2"
    local body
    # trim leading blanks
    body="$(section_body "$section" | sed '/./,$!d')"
    # Drop placeholder lines like "(none)" / "(none - ...)" so blocks land cleanly
    body="$(printf '%s\n' "$body" | grep -vE '^\(none[^)]*\)$' || true)"
    local new_body
    if [ -n "$body" ]; then
        new_body="$(printf '%s\n\n%s\n' "$block" "$body")"
    else
        new_body="$block"
    fi
    replace_section "$section" "$new_body"
}

# subcommands

cmd_new() {
    [ "$#" -ge 2 ] || { echo "usage: milestone.sh new \"<name>\" \"<acceptance>\"" >&2; exit 2; }
    local name="$1"
    local acceptance="$2"
    local id; id=$(next_id)
    local block
    block=$(cat <<EOF
### $id - $name
- **Created**: $(ts_today)
- **Acceptance**: $acceptance
- **Status**: pending
EOF
)
    insert_into_section "Pending" "$block"
    echo "$id"
}

cmd_list() {
    cat "$FILE"
}

cmd_active() {
    local body
    body="$(section_body "Active")"
    # Strip leading/trailing blank lines for tighter inclusion in bundle
    printf '%s\n' "$body" | sed '/./,$!d' | awk 'NR==1 && /^$/ {next} {print}'
}

cmd_activate() {
    local id="$1"
    [ -n "$id" ] || { echo "usage: milestone.sh activate <id>" >&2; exit 2; }
    local block
    block="$(extract_milestone "$id")"
    if [ -z "$block" ]; then
        echo "milestone $id not found" >&2; exit 1
    fi
    block="$(printf '%s\n' "$block" | sed 's/^- \*\*Status\*\*: .*/- **Status**: active/')"
    insert_into_section "Active" "$block"
    echo "activated $id"
}

cmd_close() {
    local id="$1"
    [ -n "$id" ] || { echo "usage: milestone.sh close <id>" >&2; exit 2; }
    local block
    block="$(extract_milestone "$id")"
    if [ -z "$block" ]; then
        echo "milestone $id not found" >&2; exit 1
    fi
    block="$(printf '%s\n' "$block" | sed 's/^- \*\*Status\*\*: .*/- **Status**: done/')"
    block="$(printf '%s\n- **Closed**: %s' "$block" "$(ts_today)")"
    insert_into_section "Done" "$block"
    echo "closed $id"
}

cmd_block() {
    local id="$1"
    local reason="${2:-(no reason given)}"
    [ -n "$id" ] || { echo "usage: milestone.sh block <id> \"<reason>\"" >&2; exit 2; }
    local block
    block="$(extract_milestone "$id")"
    if [ -z "$block" ]; then
        echo "milestone $id not found" >&2; exit 1
    fi
    block="$(printf '%s\n' "$block" | sed 's/^- \*\*Status\*\*: .*/- **Status**: blocked/')"
    block="$(printf '%s\n- **Blocked**: %s - %s' "$block" "$(ts_today)" "$reason")"
    insert_into_section "Blocked" "$block"
    echo "blocked $id"
}

cmd_tree() {
    local id="$1"
    [ -n "$id" ] || { echo "usage: milestone.sh tree <id>" >&2; exit 2; }
    local block
    block=$(awk -v id="$id" '
        $0 ~ "^### " {
            if ($0 ~ "^### " id "([^0-9]|$)") { in_block=1; print; next }
            else if (in_block) exit
        }
        $0 ~ "^## " { if (in_block) exit }
        in_block { print }
    ' "$FILE")
    if [ -z "$block" ]; then
        echo "milestone $id not found" >&2; exit 1
    fi
    echo "$block"
    echo ""
    echo "--- subtasks (TODO.md) ---"
    if [ -f "$PROJECT_ROOT/TODO.md" ]; then
        cat "$PROJECT_ROOT/TODO.md"
    else
        echo "(no TODO.md present)"
    fi
}

cmd_next_id() { next_id; }

case "${1:-}" in
    new)        shift; cmd_new "$@" ;;
    list|ls)    cmd_list ;;
    active)     cmd_active ;;
    activate)   shift; cmd_activate "$@" ;;
    close)      shift; cmd_close "$@" ;;
    block)      shift; cmd_block "$@" ;;
    tree)       shift; cmd_tree "$@" ;;
    next-id)    cmd_next_id ;;
    -h|--help|"") usage 0 ;;
    *)          echo "unknown subcommand: $1" >&2; usage 2 ;;
esac
