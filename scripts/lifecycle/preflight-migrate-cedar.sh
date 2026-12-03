#!/usr/bin/env bash
# preflight-migrate-cedar.sh - migrate a downstream project from OPA to Cedar
#
# A minimal migration: installs the Cedar bundle, sets shadow mode, runs
# parity tests if present and writes a divergence report
#
# Usage:
#   ./scripts/lifecycle/preflight-migrate-cedar.sh <target-project-dir>
#
# Done when the target project has governance/policy/cedar/* installed, the
# policy engine variable is set to shadow, and cedar-divergence.md exists
# The user reviews the divergence report before flipping shadow→cedar

set -uo pipefail

# Parse args: target-dir + optional --upgrade-rego=<diff|apply>
TARGET=""
UPGRADE_MODE=""
for arg in "$@"; do
    case "$arg" in
        --upgrade-rego=diff)  UPGRADE_MODE="diff" ;;
        --upgrade-rego=apply) UPGRADE_MODE="apply" ;;
        --upgrade-rego)
            echo "[migrate-cedar] --upgrade-rego requires =diff or =apply" >&2
            exit 1
            ;;
        -*) echo "[migrate-cedar] unknown flag: $arg" >&2; exit 1 ;;
        *) [ -z "$TARGET" ] && TARGET="$arg" ;;
    esac
done

if [ -z "$TARGET" ] || [ ! -d "$TARGET" ]; then
    echo "usage: $0 <target-project-dir> [--upgrade-rego=diff|apply]" >&2
    exit 1
fi

# SOURCE is the bundle = where this script lives (script-relative, NOT cwd-derived - # the old `git rev-parse` form broke when run from inside the target project)
SOURCE="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET="$(cd "$TARGET" && pwd)"

# Detect target policy dir (matches scripts/gate/agent-gate.sh heuristic)
if [ -d "$TARGET/policy" ]; then
    TARGET_POLICY_DIR="$TARGET/policy"
elif [ -d "$TARGET/governance/policy" ]; then
    TARGET_POLICY_DIR="$TARGET/governance/policy"
else
    TARGET_POLICY_DIR="$TARGET/policy"
fi

if [ ! -d "$SOURCE/governance/policy/cedar" ]; then
    echo "[migrate-cedar] source bundle missing cedar/ - run from claude_preflight repo" >&2
    exit 1
fi

echo "[migrate-cedar] source: $SOURCE"
echo "[migrate-cedar] target: $TARGET"

# 1. Detect existing OPA policies in target
opa_count=$(find "$TARGET" -name '*.rego' -not -name '*_test.rego' 2>/dev/null | wc -l | tr -d ' ')
echo "[migrate-cedar] existing .rego files in target: $opa_count"

# 2. Install Cedar bundle (ADR 0006: Cedar is the SOLE engine - any leftover .rego
#    in the target is legacy and should be REMOVED, not shadowed)
mkdir -p "$TARGET/governance/policy/cedar"
cp -r "$SOURCE/governance/policy/cedar/"* "$TARGET/governance/policy/cedar/"
echo "[migrate-cedar] copied Cedar bundle into target/governance/policy/cedar/"

# 3. Install dispatcher + tokenizer scripts
mkdir -p "$TARGET/scripts"
for s in agent-gate.sh cedar-eval.sh preflight-benchmark.sh; do
    if [ -f "$SOURCE/scripts/$s" ]; then
        cp "$SOURCE/scripts/$s" "$TARGET/scripts/$s"
        chmod 755 "$TARGET/scripts/$s"
    fi
done
echo "[migrate-cedar] copied dispatcher + tokenizer scripts"

# 4. Set shadow mode in .agent/preflight.env (project-local, no global pollution)
mkdir -p "$TARGET/.agent"
echo "PREFLIGHT_POLICY_ENGINE=shadow" > "$TARGET/.agent/preflight.env"
echo "[migrate-cedar] shadow mode written to target/.agent/preflight.env"
echo "[migrate-cedar]   (source this file before running gate: source .agent/preflight.env)"

# 5. Run parity-extract if test exists in source (catches drift before flip)
if [ -f "$SOURCE/tests/parity_extract.py" ]; then
    mkdir -p "$TARGET/tests"
    cp "$SOURCE/tests/parity_extract.py" "$TARGET/tests/parity_extract.py"
    echo "[migrate-cedar] copied parity_extract.py - run \`python3 tests/parity_extract.py\` to check Rego↔Cedar alignment"
fi

# 5b. Optional: --upgrade-rego flag
# Diff mode: show what source's .rego files would change in target. No writes
# Apply mode: back up target's existing .rego to policy/.preflight-backup/<ts>/,
# then copy source's .rego over. Default: do nothing (shadow mode preserves
# target's .rego to keep the drift signal visible)
if [ -n "$UPGRADE_MODE" ] && [ -d "$SOURCE/governance/policy" ]; then
    REGOS=$(find "$SOURCE/governance/policy" -maxdepth 1 -name '*.rego' -not -name '*_test.rego' 2>/dev/null)
    if [ "$UPGRADE_MODE" = "diff" ]; then
        echo "[migrate-cedar] --upgrade-rego=diff - showing what would change:"
        for src_rego in $REGOS; do
            bn=$(basename "$src_rego")
            tgt_rego="$TARGET_POLICY_DIR/$bn"
            if [ -f "$tgt_rego" ]; then
                echo ""
                echo "=== diff $bn (target vs source) ==="
                diff -u "$tgt_rego" "$src_rego" || true
            else
                echo ""
                echo "=== new file $bn (would be added) ==="
                head -20 "$src_rego" | sed 's/^/  /'
            fi
        done
        echo ""
        echo "[migrate-cedar] no files changed (--upgrade-rego=apply to apply)"
    elif [ "$UPGRADE_MODE" = "apply" ]; then
        BACKUP_DIR="$TARGET_POLICY_DIR/.preflight-backup/$(date -u +%Y%m%dT%H%M%SZ)"
        mkdir -p "$BACKUP_DIR"
        echo "[migrate-cedar] --upgrade-rego=apply - backing up to $BACKUP_DIR"
        for src_rego in $REGOS; do
            bn=$(basename "$src_rego")
            tgt_rego="$TARGET_POLICY_DIR/$bn"
            if [ -f "$tgt_rego" ]; then
                cp "$tgt_rego" "$BACKUP_DIR/$bn"
            fi
            cp "$src_rego" "$tgt_rego"
            echo "  upgraded $bn"
        done
        echo "[migrate-cedar] upgrade applied. Rollback: cp $BACKUP_DIR/*.rego $TARGET_POLICY_DIR/"
    fi
fi

# 6. Run drift checks (parity_extract + benchmark) so the divergence report
# holds measured numbers, not placeholders. The default install keeps the
# target's .rego files and reports drift, so the user sees what differs
# before flipping
PARITY_OUT=""
BENCH_OUT=""
if [ -f "$TARGET/tests/parity_extract.py" ]; then
    echo "[migrate-cedar] running parity_extract.py against target..."
    PARITY_OUT="$(cd "$TARGET" && python3 tests/parity_extract.py 2>&1 || true)"
fi
if [ -f "$TARGET/scripts/measure/preflight-benchmark.sh" ]; then
    echo "[migrate-cedar] running preflight-benchmark.sh against target..."
    (cd "$TARGET" && bash scripts/measure/preflight-benchmark.sh . >/dev/null 2>&1 || true)
    # Locate the report the benchmark just wrote (newest .agent/benchmark-*.md)
    BENCH_REPORT="$(ls -t "$TARGET"/.agent/benchmark-*.md 2>/dev/null | head -1)"
    if [ -n "$BENCH_REPORT" ] && [ -f "$BENCH_REPORT" ]; then
        BENCH_OUT="$(cat "$BENCH_REPORT")"
    fi
fi

# 7. Emit divergence report with embedded drift results
REPORT="$TARGET/cedar-divergence.md"
{
    echo "# Cedar migration divergence report"
    echo ""
    echo "Generated $(date -u +%Y-%m-%dT%H:%M:%SZ) by preflight-migrate-cedar.sh."
    echo ""
    echo "## Migration state"
    echo "- Existing .rego files preserved: $opa_count"
    echo "- Cedar bundle installed at: governance/policy/cedar/"
    echo "- Engine: shadow (both run; Cedar enforced; OPA divergence logged)"
    echo ""
    echo "## Drift report (parity_extract)"
    echo ""
    if [ -n "$PARITY_OUT" ]; then
        echo '```'
        echo "$PARITY_OUT"
        echo '```'
    else
        echo "_(parity_extract.py not present - skipped)_"
    fi
    echo ""
    echo "## Latency + decision parity (preflight-benchmark)"
    echo ""
    if [ -n "$BENCH_OUT" ]; then
        # Lift benchmark headings to nest under H2: drop H1, bump H2→H3
        echo "$BENCH_OUT" | sed '1{/^# /d;}; s/^## /### /; s/^# /### /'
    else
        echo "_(preflight-benchmark.sh not present - skipped)_"
    fi
    echo ""
    echo "## What to do next"
    echo "1. Source the env: \`source .agent/preflight.env\` (or set PREFLIGHT_POLICY_ENGINE=shadow in your shell)"
    echo "2. Read the **Drift report** above. Each [FAIL] line is a pattern your .rego lacks that source's Cedar has."
    echo "3. Read the **Latency + decision parity** above. Any non-zero divergence means OPA and Cedar disagree on at least one input - investigate before flipping."
    echo "4. Run your normal workflow for at least 1 week with shadow mode enabled."
    echo "5. If zero new divergences over a representative sample: flip to \`PREFLIGHT_POLICY_ENGINE=cedar\`."
    echo "6. After 30 days of clean cedar: \`git rm policy/*.rego\` (or wherever your .rego lives) and archive."
    echo ""
    echo "## Remediation paths (codex 2026-05-17)"
    echo "- **source-new-hardening**: target .rego lacks rules source has. Cherry-pick the missing patterns from source's .rego."
    echo "- **target-extension**: target .rego has local rules source/Cedar don't represent. Add a target-specific .cedar file or accept the divergence."
    echo "- **semantic-mismatch**: both have coverage but decisions differ. Manual reconciliation required."
    echo ""
    echo "## Unknown or not measured"
    echo "- Formal verification coverage on this project's specific policies: not measured."
    echo "- Drift cost over time: not measured."
    echo "- Production-traffic shape vs benchmark's 5-input corpus: representativeness not validated."
} > "$REPORT"
echo "[migrate-cedar] divergence report: $REPORT"
echo ""
echo "[migrate-cedar] DONE. Migration installed in shadow mode. Review $REPORT before flipping."
