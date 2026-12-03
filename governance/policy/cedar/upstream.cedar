// upstream.cedar - vendor-in commit gate.
// Tokenizer in scripts/gate/cedar-eval.sh pre-computes the path flags.

// Hard deny - pre-compiled binary in vendor-in path.
forbid (
  principal,
  action == Agent::Action::"upstream",
  resource
)
when {
  context.has_vendor_paths &&
  context.has_precompiled_binary
};

// Approval-gated when vendor paths present (with or without UPSTREAM.md).
forbid (
  principal,
  action == Agent::Action::"upstream",
  resource
)
when {
  context.has_vendor_paths &&
  !context.has_precompiled_binary
};

// No vendor paths → allowed.
permit (
  principal,
  action == Agent::Action::"upstream",
  resource
)
when { !context.has_vendor_paths };
