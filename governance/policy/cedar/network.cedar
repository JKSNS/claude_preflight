// network.cedar - outbound network gate.
// Tokenizer in scripts/gate/cedar-eval.sh pre-resolves host_allowed against
// the allowlist (network.rego's default + project data overrides).

permit (
  principal,
  action == Agent::Action::"network",
  resource
)
when { context.host_allowed };
// Default deny by Cedar semantics: any non-allowed host falls through.
// cedar-eval.sh maps that to require_approval per network.rego's default.
