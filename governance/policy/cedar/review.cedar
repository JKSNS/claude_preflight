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
