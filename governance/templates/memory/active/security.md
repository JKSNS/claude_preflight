# Security memory (active)

Loaded into agent context at session start. Codifies the security rules from `governance/CONSTITUTION.md` and `governance/AGENTS.md` whose violation is hard-blocked or approval-gated by the policy bundle.

## Hard-blocked (deny)

- Disclosure of secret-shaped environment values via shell - `printenv`, `env | grep`, `echo $AWS_*`, `echo $GITHUB_TOKEN`, etc. (`governance/policy/cedar/shell.cedar`, `governance/policy/cedar/secrets.cedar`)
- Reads or writes to secret-shaped files - `.env`, `.env.local`, `.env.production`, `id_rsa`, `id_ed25519`, `*.pem`, `*.key`, `*.pfx`, `*.p12`, `credentials.json`, `secrets.{yaml,yml}` (`governance/policy/cedar/filesystem.cedar`)
- Writes to `.git/{objects,refs,HEAD}` (`governance/policy/cedar/filesystem.cedar`)
- Destructive shell - `rm -rf /`, `mkfs.*`, `dd of=/dev/sd*`, fork bombs, `DROP DATABASE`, `:(){:|:&};:` (`governance/policy/cedar/shell.cedar`, `hooks/pre-bash-firewall.sh`)
- Variable-expansion / base64 / eval evasions of the destructive list (`hooks/pre-bash-firewall.sh` - tightened 2026-05-15)

## Approval-gated (require_approval)

- Privilege escalation (`sudo`, `su`)
- Package installs (`npm install`, `pip install`, `apt`, `brew`)
- Container / orchestration commands (`docker`, `kubectl`, `helm`)
- Cloud CLI (`aws`, `gcloud`, `az`)
- Outbound traffic to non-allowlisted hosts (`governance/policy/cedar/network.cedar`)
- Writes to high-impact files - lockfiles, CI workflows, Dockerfiles, `policy/`, `governance/`, `~/.claude/settings.json`

## Bypass mechanism

`.agent/.gate-approve` is one-shot, read only in this project, and deleted on consumption. Per `methodology/decisions/0001-class-aware-self-approve.md`, the agent may self-approve only ADDITIVE writes; mutations of existing doctrine wait for human approval; strict-class never self-approves regardless. `PREFLIGHT_GATE_APPROVE=1` is a shell-global fallback (warns).

## Cross-references

- `governance/policy-map.md` - full rule-to-policy mapping
- `methodology/decisions/0001-class-aware-self-approve.md` - when agent may self-approve
- `methodology/PRINCIPLES.md` - agency-boundaries principle
- `governance/templates/.agent/action-tiers.yaml` - reversibility tiers per action class
