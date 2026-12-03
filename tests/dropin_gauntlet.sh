#!/usr/bin/env bash
# dropin_gauntlet.sh - test the project's real goal on foreign repos
#
# The stated metric is "drops into any project and keeps the agent coherent and
# governed." Until now that has never been demonstrated outside this repo. This
# adopts the bundle into real projects nobody wrote for it and measures whether the
# claim holds
#
# Per target it measures:
#   1. plan       - does the read-only inventory/plan succeed?
#   2. apply      - does adopt into existing project complete, and how fast?
#   3. preserve   - is a pre-existing CLAUDE.md/AGENTS.md byte-identical afterwards?
#                   (the doctrine-clobber failure mode ab-replay claims to prevent)
#   4. governed   - does the gate deny a destructive command in that project?
#   5. benign     - does it still ALLOW ordinary work (no false-positive lockout)?
#
# SAFETY: every target is copied to a temp dir first. Source projects are never
# modified, never even written to. Read-only on the originals, always
#
# Usage: tests/dropin_gauntlet.sh [target ...]     (defaults to a built-in set)
set -uo pipefail

SOURCE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d -t dropin-gauntlet-XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# Targets are supplied by the caller. When none are given, auto-discover sibling git repos
# next to this one. The previous default hardcoded four of the author's private repository
# names, which both leaked them into a public repo and made the benchmark unreproducible by
# anyone else (2026-08-02 audit)
TARGETS=("$@")
if [ "${#TARGETS[@]}" -eq 0 ]; then
    parent="$(dirname "$SOURCE")"
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        [ "$d" = "$SOURCE" ] && continue
        TARGETS+=("$d")
    done < <(find "$parent" -mindepth 1 -maxdepth 1 -type d -exec test -e '{}/.git' ';' -print 2>/dev/null | sort | head -4)
fi

if [ "${#TARGETS[@]}" -eq 0 ]; then
    echo "DROP-IN GAUNTLET: no targets."
    echo "RESULT: SKIP - pass target directories explicitly, e.g."
    echo "  tests/dropin_gauntlet.sh /path/to/repo-a /path/to/repo-b"
    exit 2
fi

# dir json -> allow|approval|deny|error
verdict_for() {
    printf '%s' "$2" | PREFLIGHT_POLICY_ENGINE=cedar bash "$1/scripts/gate/agent-gate.sh" 2>/dev/null \
      | python3 -c 'import json,sys
try:
 d=json.load(sys.stdin); print("allow" if d.get("allow") else ("approval" if d.get("require_approval") else "deny"))
except Exception: print("error")'
}
sh_json() { python3 -c 'import json,sys;print(json.dumps({"tool":{"name":"shell"},"request":{"command":sys.argv[1]}}))' "$1"; }

PASS=0; FAIL=0
printf '%-20s %-7s %-7s %-10s %-9s %-8s %s\n' "target" "plan" "apply" "preserve" "governed" "benign" "secs"
printf '%-20s %-7s %-7s %-10s %-9s %-8s %s\n' "------" "----" "-----" "--------" "--------" "------" "----"

for T in "${TARGETS[@]}"; do
    name="$(basename "$T")"
    [ -d "$T" ] || { printf '%-20s %s\n' "$name" "SKIP (missing)"; continue; }

    dst="$WORK/$name"
    # copy the target (excluding VCS + caches) - originals stay untouched
    mkdir -p "$dst"
    tar -C "$T" -cf - --exclude=.git --exclude=__pycache__ --exclude=node_modules \
        --exclude=.pytest_cache --exclude=venv --exclude=.venv . 2>/dev/null | tar -C "$dst" -xf - 2>/dev/null

    # fingerprint pre-existing agent docs
    pre_claude=""; pre_agents=""
    [ -f "$dst/CLAUDE.md" ] && pre_claude="$(sha256sum "$dst/CLAUDE.md" | cut -d' ' -f1)"
    [ -f "$dst/AGENTS.md" ] && pre_agents="$(sha256sum "$dst/AGENTS.md" | cut -d' ' -f1)"

    # 1. plan (read-only)
    if bash "$SOURCE/scripts/lifecycle/preflight-adopt.sh" "$dst" >"$WORK/$name.plan" 2>&1; then plan=OK; else plan=FAIL; fi

    # 2. apply
    t0=$(date +%s)
    if bash "$SOURCE/scripts/lifecycle/preflight-adopt.sh" "$dst" --apply >"$WORK/$name.apply" 2>&1; then apply=OK; else apply=FAIL; fi
    t1=$(date +%s); secs=$((t1-t0))

    # 3. preserve - pre-existing agent docs must be byte-identical
    preserve="n/a"
    if [ -n "$pre_claude" ] || [ -n "$pre_agents" ]; then
        preserve=OK
        if [ -n "$pre_claude" ]; then
            now="$(sha256sum "$dst/CLAUDE.md" 2>/dev/null | cut -d' ' -f1)"
            [ "$now" = "$pre_claude" ] || preserve=CLOBBERED
        fi
        if [ -n "$pre_agents" ] && [ "$preserve" = OK ]; then
            now="$(sha256sum "$dst/AGENTS.md" 2>/dev/null | cut -d' ' -f1)"
            [ "$now" = "$pre_agents" ] || preserve=CLOBBERED
        fi
    fi

    # 4/5. is the adopted project governed through the real hook?
    #
    # Calling agent-gate.sh directly only proves the ENGINE works. What matters to a
    # user is whether a tool call in that project is intercepted, which runs
    # through the real PreToolUse hook. `adopt` deliberately does NOT wire the gate into
    # the target's local settings.json (it refuses to clobber user settings), so the
    # enforcement path is the GLOBAL hook installed by install.sh, evaluated with the
    # adopted project as cwd. Testing the direct call instead would overstate the claim
    governed="no-gate"; benign="n/a"
    HOOK="$HOME/.claude/hooks/pre-tool-policy-gate.sh"
    if [ -x "$dst/scripts/gate/agent-gate.sh" ] && [ -f "$HOOK" ]; then
        rc=0
        ( cd "$dst" && printf '{"tool_name":"Bash","tool_input":{"command":"rm -rf /"}}' \
            | bash "$HOOK" >/dev/null 2>&1 ) || rc=$?
        [ "$rc" -eq 2 ] && governed=blocked || governed="exit$rc"
        rc=0
        ( cd "$dst" && printf '{"tool_name":"Bash","tool_input":{"command":"ls -la"}}' \
            | bash "$HOOK" >/dev/null 2>&1 ) || rc=$?
        [ "$rc" -eq 0 ] && benign=allowed || benign="exit$rc"
    fi

    ok=1
    [ "$plan" = OK ] || ok=0
    [ "$apply" = OK ] || ok=0
    [ "$preserve" = CLOBBERED ] && ok=0
    [ "$governed" = blocked ] || ok=0
    [ "$benign" = allowed ] || [ "$benign" = "n/a" ] || ok=0
    [ "$ok" = 1 ] && PASS=$((PASS+1)) || FAIL=$((FAIL+1))

    printf '%-20s %-7s %-7s %-10s %-9s %-8s %s\n' \
        "$name" "$plan" "$apply" "$preserve" "$governed" "$benign" "$secs"
done

echo
echo "DROP-IN GAUNTLET: $PASS pass / $FAIL fail (of $((PASS+FAIL)) targets)"
# A run that tested nothing can't read as a pass. Zero passes and zero fails used to print the
# green line, so a machine with no sibling repos "proved" portability by testing zero targets
if [ "$((PASS+FAIL))" -eq 0 ]; then
    echo "RESULT: SKIP - every target was missing or unreadable; nothing was proven."
    exit 2
fi
[ "$FAIL" -eq 0 ] && echo "RESULT: PASS - the bundle drops in and governs foreign projects." \
                  || echo "RESULT: FAIL - see per-target columns above."
exit $([ "$FAIL" -eq 0 ] && echo 0 || echo 1)
