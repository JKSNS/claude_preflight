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

// deployment.cedar - deployment gate.

// Hard deny - tests not passed.
forbid (
  principal,
  action == Agent::Action::"deployment",
  resource
)
when { !context.tests_passed };

// Hard deny - open security findings.
forbid (
  principal,
  action == Agent::Action::"deployment",
  resource
)
when { context.security_findings_open > 0 };

// Production deploy needs all four gates.
permit (
  principal,
  action == Agent::Action::"deployment",
  resource
)
when {
  (context.environment == "production" || context.environment == "prod") &&
  context.tests_passed &&
  context.security_findings_open == 0 &&
  context.rollback_plan &&
  context.human_approved
};

// Non-production deploy allowed with tests + clean findings.
permit (
  principal,
  action == Agent::Action::"deployment",
  resource
)
when {
  context.environment != "production" &&
  context.environment != "prod" &&
  context.tests_passed &&
  context.security_findings_open == 0
};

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

// review.cedar - 1:1 translation of policy/review.rego (verified by live parity).
// Field names + per-class gate batteries match review_test.rego cases EXACTLY.

// Doc-class: any author can self-review docs (allowed).
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "doc"
};

// Non-doc: forbid if author OR reviewer is empty.
forbid (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class != "doc" &&
  (context.author_agent == "" || context.reviewer_agent == "")
};

// Non-doc: forbid self-review.
forbid (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class != "doc" &&
  context.author_agent == context.reviewer_agent
};

// Code-class: tests + codex review.
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "code" &&
  context.author_agent != "" &&
  context.reviewer_agent != "" &&
  context.author_agent != context.reviewer_agent &&
  context.tests_passed &&
  context.codex_review_passed
};

// Dependency-class: code gates + dependency_risk_review + human_approved.
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "dependency" &&
  context.author_agent != "" &&
  context.reviewer_agent != "" &&
  context.author_agent != context.reviewer_agent &&
  context.tests_passed &&
  context.codex_review_passed &&
  context.dependency_risk_review_passed &&
  context.human_approved
};

// Policy-class: policy_tests + devil_advocate + human_approved.
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "policy" &&
  context.author_agent != "" &&
  context.reviewer_agent != "" &&
  context.author_agent != context.reviewer_agent &&
  context.policy_tests_passed &&
  context.devil_advocate_passed &&
  context.human_approved
};

// Security-class: code gates + security_audit + devil_advocate + human_approved.
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "security" &&
  context.author_agent != "" &&
  context.reviewer_agent != "" &&
  context.author_agent != context.reviewer_agent &&
  context.tests_passed &&
  context.codex_review_passed &&
  context.security_audit_passed &&
  context.devil_advocate_passed &&
  context.human_approved
};

// Deployment-class: security gates + regression_review + rollback_plan.
permit (
  principal,
  action == Agent::Action::"review",
  resource
)
when {
  context.change_class == "deployment" &&
  context.author_agent != "" &&
  context.reviewer_agent != "" &&
  context.author_agent != context.reviewer_agent &&
  context.tests_passed &&
  context.codex_review_passed &&
  context.security_audit_passed &&
  context.devil_advocate_passed &&
  context.regression_review_passed &&
  context.rollback_plan &&
  context.human_approved
};
