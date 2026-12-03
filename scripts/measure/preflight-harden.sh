#!/usr/bin/env bash
# preflight-harden.sh - implement ADR 0010: make the gate tamper-proof at the OS level
#
# The gate decides correctly but can't currently guarantee its own existence: the agent
# and the enforcement machinery share a uid, so the agent can disable the gate via an env
# var, remove agent-gate.sh, break the cedar install, or forge the approval marker. Rules
# a process can rewrite aren't constraints on that process
#
# This moves the machinery, the approval channel and the disable switch out of the agent's
# reach. The privilege separation doc in docs/ has the design and threat model
#
#   preflight-harden.sh              show the plan (default; writes nothing, no root)
#   preflight-harden.sh --apply      apply it (REQUIRES root)
#   preflight-harden.sh --verify     check which properties currently hold
#
# Default OFF and deliberately not part of install.sh. It suits shared, long-lived or
# untrusted-workload hosts. On a single-user laptop where the agent could sudo anyway it
# buys little and costs real setup friction
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="plan"
SERVICE_USER="${PREFLIGHT_SERVICE_USER:-preflight}"
APPROVER="${PREFLIGHT_APPROVER:-${SUDO_USER:-$(id -un)}}"
APPROVAL_DIR="${PREFLIGHT_APPROVAL_DIR:-/var/lib/preflight/approvals}"
CONF_DIR="${PREFLIGHT_CONF_DIR:-/etc/preflight}"

for a in "$@"; do
    case "$a" in
        --apply)  MODE="apply" ;;
        --verify) MODE="verify" ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    esac
done

# Machinery the agent must be able to execute but never modify
MACHINERY=(
    "scripts/gate/agent-gate.sh"
    "scripts/gate/cedar-eval.sh"
    "governance/policy/cedar"
    "hooks"
)

say()  { printf '  %s\n' "$*"; }
head2() { printf '\n\033[1m%s\033[0m\n' "$*"; }

# ---------------------------------------------------------------- verify
verify() {
    local pass=0 fail=0
    head2 "Property checks (run these AS THE AGENT - a boundary asserted only from root is untested)"

    for rel in "${MACHINERY[@]}"; do
        local p="$ROOT/$rel"
        [ -e "$p" ] || continue
        if [ -w "$p" ]; then
            printf '  [\033[31mFAIL\033[0m] agent can WRITE %s\n' "$rel"; fail=$((fail+1))
        else
            printf '  [\033[32m OK \033[0m] agent cannot write %s\n' "$rel"; pass=$((pass+1))
        fi
    done

    if [ -d "$APPROVAL_DIR" ]; then
        if touch "$APPROVAL_DIR/.probe" 2>/dev/null; then
            rm -f "$APPROVAL_DIR/.probe"
            printf '  [\033[31mFAIL\033[0m] agent can FORGE approvals in %s\n' "$APPROVAL_DIR"; fail=$((fail+1))
        else
            printf '  [\033[32m OK \033[0m] agent cannot write %s\n' "$APPROVAL_DIR"; pass=$((pass+1))
        fi
    else
        printf '  [\033[33mSKIP\033[0m] approval dir %s does not exist (not hardened)\n' "$APPROVAL_DIR"
    fi

    if [ -f "$CONF_DIR/gate.conf" ]; then
        if [ -w "$CONF_DIR/gate.conf" ]; then
            printf '  [\033[31mFAIL\033[0m] agent can WRITE the disable switch %s/gate.conf\n' "$CONF_DIR"; fail=$((fail+1))
        else
            printf '  [\033[32m OK \033[0m] agent cannot write %s/gate.conf\n' "$CONF_DIR"; pass=$((pass+1))
        fi
    else
        printf '  [\033[33mSKIP\033[0m] %s/gate.conf absent - disable switch still env-controlled\n' "$CONF_DIR"
    fi

    local cedar; cedar="$(command -v cedar 2>/dev/null || true)"
    if [ -n "$cedar" ]; then
        if [ -w "$cedar" ]; then
            printf '  [\033[31mFAIL\033[0m] agent can overwrite the cedar binary at %s\n' "$cedar"; fail=$((fail+1))
        else
            printf '  [\033[32m OK \033[0m] agent cannot overwrite %s\n' "$cedar"; pass=$((pass+1))
        fi
    fi

    printf '\n  %d property(ies) hold, %d do NOT.\n' "$pass" "$fail"
    if [ "$fail" -gt 0 ]; then
        say "Gate integrity is BEHAVIORAL, not enforced. Run --apply as root to change that."
        return 1
    fi
    say "Gate integrity is ENFORCED by the OS."
    return 0
}

# ---------------------------------------------------------------- plan
plan() {
    head2 "ADR 0010 - privilege separation plan"
    say "service account : $SERVICE_USER   (owns the machinery; agent gets r-x, never w)"
    say "approver        : $APPROVER       (owns the approval channel)"
    say "approval dir    : $APPROVAL_DIR   (mode 0700, agent has no access)"
    say "gate config     : $CONF_DIR/gate.conf (the ONLY place the disable switch may live)"
    head2 "Would execute"
    say "useradd --system --no-create-home --shell /usr/sbin/nologin $SERVICE_USER"
    for rel in "${MACHINERY[@]}"; do
        say "chown -R $SERVICE_USER:$SERVICE_USER $ROOT/$rel && chmod -R a-w,a+rX $ROOT/$rel"
    done
    local cedar; cedar="$(command -v cedar 2>/dev/null || echo /usr/local/bin/cedar)"
    say "chown $SERVICE_USER:$SERVICE_USER $cedar && chmod 0555 $cedar"
    say "install -d -o $APPROVER -g $APPROVER -m 0700 $APPROVAL_DIR"
    say "install -d -o root -g root -m 0755 $CONF_DIR"
    say "printf 'disabled=0\\n' > $CONF_DIR/gate.conf && chmod 0444 $CONF_DIR/gate.conf"
    head2 "Not done here (requires the ratify queue - hooks are strict-class)"
    say "hooks/pre-tool-policy-gate.sh must additionally:"
    say "  - read the disable switch from $CONF_DIR/gate.conf, NOT from the environment"
    say "  - DENY when agent-gate.sh is missing in a project marked adopted (tamper != inert)"
    say "  - narrow the cedar-absent exemption from allow-all to install-cedar-only"
    head2 "Then verify"
    say "run: scripts/measure/preflight-harden.sh --verify   (as the AGENT user, not root)"
    echo
}

# ---------------------------------------------------------------- apply
apply() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "ERROR: --apply requires root. Re-run with sudo, or use --verify to see current state." >&2
        exit 2
    fi
    id "$SERVICE_USER" >/dev/null 2>&1 || \
        useradd --system --no-create-home --shell /usr/sbin/nologin "$SERVICE_USER"

    for rel in "${MACHINERY[@]}"; do
        [ -e "$ROOT/$rel" ] || continue
        chown -R "$SERVICE_USER:$SERVICE_USER" "$ROOT/$rel"
        chmod -R a-w,a+rX "$ROOT/$rel"
        say "hardened $rel"
    done

    local cedar; cedar="$(command -v cedar 2>/dev/null || true)"
    if [ -n "$cedar" ]; then
        chown "$SERVICE_USER:$SERVICE_USER" "$cedar"; chmod 0555 "$cedar"
        say "hardened $cedar"
    fi

    install -d -o "$APPROVER" -g "$APPROVER" -m 0700 "$APPROVAL_DIR"
    say "approval channel at $APPROVAL_DIR (owner $APPROVER, mode 0700)"

    install -d -o root -g root -m 0755 "$CONF_DIR"
    printf 'disabled=0\n' > "$CONF_DIR/gate.conf"
    chmod 0444 "$CONF_DIR/gate.conf"
    say "disable switch moved to $CONF_DIR/gate.conf (root-owned, 0444)"

    head2 "Applied. NOW VERIFY AS THE AGENT USER:"
    say "su - <agent-user> -c '$ROOT/scripts/measure/preflight-harden.sh --verify'"
    say "Until the hook changes land via the ratify queue, the env disable switch still works."
}

case "$MODE" in
    plan)   plan ;;
    verify) verify ;;
    apply)  apply ;;
esac
