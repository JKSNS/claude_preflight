// shell.cedar - shell-command execution gate.
// Tokenizer in scripts/gate/cedar-eval.sh pre-computes the *_uses flags via the
// same substring/regex patterns shell.rego used.
//
// Priority: deny > approval > allow (matches Rego semantics).

forbid (
  principal,
  action == Agent::Action::"shell",
  resource
)
when { context.uses_dangerous };

forbid (
  principal,
  action == Agent::Action::"shell",
  resource
)
when {
  context.uses_env_disclosure &&
  !context.uses_dangerous
};

// Approval-gated cases - modeled as permit-when-approval-met. Cedar's
// 2-state output is mapped by cedar-eval.sh: Deny on a non-doc class
// without "obvious deny reason" becomes require_approval.
permit (
  principal,
  action == Agent::Action::"shell",
  resource
)
when {
  !context.uses_dangerous &&
  !context.uses_env_disclosure &&
  !context.uses_privilege &&
  !context.uses_network &&
  !context.uses_package_install &&
  !context.uses_container_control &&
  !context.uses_cloud_cli
};
