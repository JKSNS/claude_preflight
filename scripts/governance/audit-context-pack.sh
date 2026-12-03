#!/usr/bin/env bash
# audit-context-pack.sh - assemble the design-of-record a cross-model auditor
# (codex, Composer, a council lens) needs so it's NOT context-starved
#
# Why: a single-model council is a weak signal unless another model checks it,
# and a separate model has no access to the spine, ADRs or invariants unless we
# feed them. So the auditor never has to infer the design of record: hand it
# over, then ask it to verify against the diff and cite path:line
#
# Usage:
#   scripts/governance/audit-context-pack.sh [diff-ref]                  # default: HEAD
#   scripts/governance/audit-context-pack.sh | codex exec -              # cross-model review
#   scripts/governance/audit-context-pack.sh origin/main                 # review vs a base
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
DIFF_REF="${1:-HEAD}"

echo "# AUDIT CONTEXT PACK - $(date -u +%Y-%m-%dT%H:%MZ)"
echo ""
echo "You are an adversarial, cross-model auditor of claude_preflight. Verify every"
echo "load-bearing claim against this design-of-record + the diff below; cite"
echo "path:line. Running/reading beats inferring. Do not trust prose - check disk."
echo ""
echo "## Mission + rule-of-law (head)"
sed -n '1,20p' governance/templates/CONSTITUTION.md 2>/dev/null || echo "(no constitution)"
echo ""
echo "## Design spine (docs/ARCHITECTURE.md)"
cat docs/ARCHITECTURE.md 2>/dev/null || echo "(no spine)"
echo ""
echo "## Decisions (ADRs - the why; title + status + decision head)"
for adr in methodology/decisions/[0-9]*.md; do
    [ -f "$adr" ] || continue
    echo "### $(basename "$adr")"
    sed -n '1,9p' "$adr"
    echo ""
done
echo "## The change under review (git diff vs ${DIFF_REF})"
echo '```diff'
git diff "$DIFF_REF" 2>/dev/null | head -500
echo '```'
echo ""
echo "## Ship surface - the actual drop-in payload (audit THIS, not just the spine)"
echo "_The 2026-05-29 council found drift here that TWO prior audits missed because this"
echo " surface was withheld from the pack. install.sh / governance-init / the govern skill /"
echo " the templates are what a fresh project RUNS and INHERITS - verify them against ADR 0006._"
echo ""
echo "### install.sh - policy-engine install step (Step 5b)"
echo '```bash'
sed -n '/[Ss]tep 5b/,/step 6/p' install.sh 2>/dev/null | head -60
echo '```'
echo "### scripts/governance/governance-init.sh - what it scaffolds into the target"
echo '```bash'
grep -nE "\.rego|opa test|cedar|policy/" scripts/governance/governance-init.sh 2>/dev/null | head -30
echo '```'
echo "### skills/govern/SKILL.md - the live governance skill (copied to ~/.claude/skills)"
echo '```'
grep -nE "opa|rego|cedar|policy/" skills/govern/SKILL.md 2>/dev/null | head -40
echo '```'
echo "### governance/templates/GOVERNANCE.md - scaffolds into the adopter repo"
echo '```'
grep -nE "Rego|opa|cedar|policy/" governance/templates/GOVERNANCE.md 2>/dev/null | head -20
echo '```'
echo ""
echo "## Drift probe (automated - engine references vs ADR 0006)"
echo "_Any hit outside ADR-0006/history context is candidate drift. This is the mechanical"
echo " guard that would have caught the OPA-in-ship-surface drift the first two audits missed._"
echo '```'
grep -rniE "\bopa\b|\.rego\b" --include=*.md --include=*.sh \
  --exclude-dir=.git --exclude-dir=archive --exclude-dir=graphify-out . 2>/dev/null \
  | grep -viE "0002-dual-cedar-opa|ADR 0006|purg|supersed|no longer|legacy|historical" \
  | head -60
echo '```'
echo ""
echo "## Frame - answer before judging"
echo "- What invariant does this change protect, and where is it stated?"
echo "- What evidence proves it worked (tests run + their output, gate verified live)?"
echo "- What did the author NOT verify? Where could prose-confidence have slipped in?"
echo "- Value verdict: does this raise or lower the harness's drop-in value? Cite why."
