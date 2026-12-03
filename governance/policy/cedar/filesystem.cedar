// filesystem.cedar - read/write/delete gate.
// Tokenizer in scripts/gate/cedar-eval.sh pre-classifies the path against
// secret_filename_patterns, sensitive_paths, approval_paths, deny_write_paths.

forbid (
  principal,
  action == Agent::Action::"filesystem",
  resource
)
when { context.is_secret };

forbid (
  principal,
  action == Agent::Action::"filesystem",
  resource
)
when {
  context.is_sensitive &&
  context.op != "read"
};

forbid (
  principal,
  action == Agent::Action::"filesystem",
  resource
)
when {
  context.is_protected_write &&
  context.op != "read"
};

// Read-only access to non-secret, non-sensitive paths always allowed.
permit (
  principal,
  action == Agent::Action::"filesystem",
  resource
)
when {
  context.op == "read" &&
  !context.is_secret &&
  !context.is_sensitive
};

// Writes to non-protected, non-approval paths allowed.
permit (
  principal,
  action == Agent::Action::"filesystem",
  resource
)
when {
  context.op != "read" &&
  !context.is_secret &&
  !context.is_sensitive &&
  !context.is_protected_write &&
  !context.needs_approval
};
