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
