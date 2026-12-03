// git.cedar - git operations gate.
// Tokenizer pre-computes is_protected_branch.

// Hard deny - force push to protected branch.
forbid (
  principal,
  action == Agent::Action::"git",
  resource
)
when {
  context.op == "push" &&
  context.force &&
  context.is_protected_branch
};

// Hard deny - skip hooks without human approval.
forbid (
  principal,
  action == Agent::Action::"git",
  resource
)
when {
  context.skip_hooks &&
  !context.human_approved
};

// Approval-gated cases handled by cedar-eval.sh's exit-code mapping:
// force push (non-protected) without approval, reset --force without approval,
// rebase of protected without approval.
forbid (
  principal,
  action == Agent::Action::"git",
  resource
)
when {
  context.op == "push" &&
  context.force &&
  !context.is_protected_branch &&
  !context.human_approved
};

forbid (
  principal,
  action == Agent::Action::"git",
  resource
)
when {
  context.op == "reset" &&
  context.force &&
  !context.human_approved
};

forbid (
  principal,
  action == Agent::Action::"git",
  resource
)
when {
  context.op == "rebase" &&
  context.is_protected_branch &&
  !context.human_approved
};

// Ordinary git ops allowed.
permit (
  principal,
  action == Agent::Action::"git",
  resource
);
