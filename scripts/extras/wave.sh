#!/usr/bin/env bash
# wave.sh - canonical orchestration runner for claude_preflight build waves
#
# One runner for build waves, so a wave doesn't need its own one-off script;
# add a subcommand here when a wave needs something new
#
# Subcommands:
#   wave.sh doctrine - re-run project-ingest + governance-check + show drift
#   wave.sh audit - full adversarial-audit chain on HEAD (codex + ollama)
#   wave.sh smoke - install smoke test
#   wave.sh status - bundle health one-liner: cedar validate + self-test
#   wave.sh sync - graphify sync + fork sync
#   wave.sh cleanup - staleness scan + idea-log stale + memory drift
#
# Output paths are deterministic; logs go to audits/wave-<TS>.log
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"
TS="$(date -u +%Y%m%dT%H%M%SZ)"
LOG="audits/wave-${TS}.log"
mkdir -p audits

log()  { printf '[wave] %s\n' "$*" | tee -a "$LOG"; }
ok()   { printf '  [OK] %s\n' "$*" | tee -a "$LOG"; }
warn() { printf '  ! %s\n' "$*" | tee -a "$LOG"; }
fail() { printf '  [X] %s\n' "$*" | tee -a "$LOG"; }

case "${1:-status}" in
    doctrine)
        log "doctrine refresh"
        ./scripts/governance/project-ingest.sh 2>&1 | tee -a "$LOG"
        ./scripts/governance/governance-check.sh 2>&1 | tee -a "$LOG"
        ;;
    audit)
        log "adversarial audit chain on HEAD"
        ./scripts/governance/adversarial-audit.sh 2>&1 | tee -a "$LOG"
        ;;
    smoke)
        log "install smoke test"
        ./tests/install_smoke.sh 2>&1 | tee -a "$LOG"
        ;;
    status)
        log "bundle health snapshot"
        printf '  cedar validate:  ' | tee -a "$LOG"
        cedar validate --policies governance/policy/cedar/agent.cedar --schema governance/policy/cedar/agent.cedarschema 2>&1 | head -1 | tee -a "$LOG"
        printf '  self-test:       ' | tee -a "$LOG"
        ./scripts/measure/self-test.sh 2>&1 | grep -E "^Self-test summary" | tee -a "$LOG"
        printf '  engine default:  %s\n' "${PREFLIGHT_POLICY_ENGINE:-cedar}" | tee -a "$LOG"
        ;;
    sync)
        log "sync chain"
        ./scripts/graph/graphify-sync.sh 2>&1 | tee -a "$LOG" || warn "graphify-sync exited non-zero"
        ;;
    cleanup)
        log "cleanup chain"
        ./scripts/governance/staleness-scan.sh 2>&1 | tee -a "$LOG"
        ./scripts/extras/idea-log.sh stale 2>&1 | tee -a "$LOG"
        ;;
    -h|--help|help)
        sed -n '1,30p' "$0"
        ;;
    *)
        fail "unknown subcommand: ${1:-}"
        echo "usage: $0 {doctrine|audit|smoke|status|sync|cleanup|help}"
        exit 2
        ;;
esac

log "wave complete; log at $LOG"
