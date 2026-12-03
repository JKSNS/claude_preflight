// dependencies.cedar - dependency change gate.
// Default require_approval (encoded as not-permit + cedar-eval.sh mapping).
// Allow only when pinned AND human_approved.

forbid (
  principal,
  action == Agent::Action::"dependencies",
  resource
)
when {
  context.op == "add" &&
  !context.pinned
};

permit (
  principal,
  action == Agent::Action::"dependencies",
  resource
)
when {
  context.human_approved &&
  context.pinned
};
