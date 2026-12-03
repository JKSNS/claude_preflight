// secrets.cedar - secret access gate.
// Default-deny; only reference-only listing is allowed (matches OPA
// secrets.rego semantics).

permit (
  principal,
  action == Agent::Action::"secrets",
  resource
)
when {
  context.op == "list" &&
  context.reference_only
};

// Everything else falls through to Cedar's default deny.
