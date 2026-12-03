#!/usr/bin/env bash
# ollama-restart.sh - force-evict the Ollama model after every inference call
#
# Ollama accepts `keep_alive: 0` but on some hosts it doesn't free the
# VRAM, so this restarts the model after each use. It tries each method in
# order until one works, then drops a marker for any host-side watchdog
#
# Designed to be fire-and-forget - every Ollama inference call site
# invokes this in the background after the call completes:
#
#   bash scripts/graph/ollama-restart.sh &
#
# Concurrent calls: a lock stops simultaneous restarts. If a restart is
# already running, later calls do nothing
#
# Order of attempts:
#   1. ollama CLI stop (cleanest if CLI is on PATH)
#   2. docker restart of an 'ollama' container
#   3. systemctl restart of an 'ollama' service
#   4. API /api/generate with keep_alive=0 (acknowledged but doesn't evict
#      on some versions - included for completeness)
#   5. Write marker .agent/ollama-restart-requested for host-side watchdog
#
# Exit 0 always; never block the calling script

set -uo pipefail

LOCK_DIR="/tmp/.ollama-restart-lock-${USER:-claude}"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    # Another restart is already running
    exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
MODEL="${GRAPHIFY_MODEL:-$(cat "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/.agent/graphify-model" 2>/dev/null || echo Qwen/Qwen-AgentWorld-35B-A3B)}"
PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
mkdir -p "$PROJECT_ROOT/.agent"
LOG="$PROJECT_ROOT/.agent/ollama-restart.log"

ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
log() { echo "$(ts) $*" >> "$LOG"; }

# Method 1: ollama CLI
if command -v ollama >/dev/null 2>&1; then
    if ollama stop "$MODEL" 2>/dev/null; then
        log "evicted via 'ollama stop $MODEL'"
        exit 0
    fi
fi

# Method 2: docker restart
if command -v docker >/dev/null 2>&1; then
    if docker restart ollama 2>/dev/null; then
        log "evicted via 'docker restart ollama'"
        exit 0
    fi
fi

# Method 3: systemctl restart
if command -v systemctl >/dev/null 2>&1; then
    if systemctl restart ollama 2>/dev/null; then
        log "evicted via 'systemctl restart ollama'"
        exit 0
    fi
fi

# Method 4: API unload (acknowledged but may not physically evict)
if curl -sf -X POST "$OLLAMA_HOST/api/generate" \
    -d "{\"model\":\"$MODEL\",\"keep_alive\":0,\"prompt\":\"\"}" >/dev/null 2>&1; then
    log "sent API unload request (may not physically evict on some Ollama versions)"
fi

# Method 5: marker for host-side watchdog
echo "$(ts): restart requested by $(basename "$0") (caller: ${PPID:-unknown})" \
    >> "$PROJECT_ROOT/.agent/ollama-restart-requested.log"
log "wrote marker .agent/ollama-restart-requested.log (host-side watchdog should pick up)"
