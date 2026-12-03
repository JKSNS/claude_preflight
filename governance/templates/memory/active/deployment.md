# Deployment memory (active)

Loaded into agent context at session start. Codifies the deployment gates from `governance/CONSTITUTION.md` whose violation is hard-blocked or approval-gated by `governance/policy/cedar/deployment.cedar`.

## Production deploy gates (all required)

1. Tests passed - green CI on the deploying ref
2. Open security findings = 0 (`audits/findings/open.md` clean for `severity: critical|high`)
3. Rollback plan documented in the deploy artifact
4. Human approval - explicit, named, in the deploy record

Missing any one → deploy denied. All four present → deploy proceeds.

## Staging / preview deploy gates

- Tests passed
- Rollback plan documented (no human approval required, no security-finding gate)

## Hard-blocked

- Deploy from a dirty working tree (uncommitted changes)
- Deploy of a ref that diverges from the protected branch without an explicit rebase
- Deploy without a `deploy-stamp` artifact pinning the bundle SHA (when configured)

## Cross-references

- `governance/policy-map.md` - full rule-to-policy mapping
- `methodology/PROTOCOLS.md` "After incident" - what fires when a deploy fails
- `governance/templates/.agent/action-tiers.yaml` - deploy is `critical` tier (pause-for-consent-with-explicit-approval-phrase)
- `OPERATOR_QUEUE.md` - failed deploy gates auto-route here
