# Methodology as a standalone source

The `methodology/` tree currently ships into target projects via `/preflight govern` scaffolding. It is also fork-able as an independent reference for projects that don't want the full bundle.

## Composition (what counts as "the methodology")

The standalone methodology consists of these files from `governance/templates/`:

```
methodology-tree/
├── CONSTITUTION.md           # broader project intent (first read for any agent)
├── PRINCIPLES.md             # load-bearing project beliefs (cited by commits/docs)
├── PROTOCOLS.md              # repeatable procedures for recurring situations
├── decisions/                # ADRs - scoped overrides; later ADRs win in their declared domain only
│   ├── README.md
│   └── 0000-template.md
├── insights/                 # captured reasoning chains (the WHY behind decisions)
│   └── README.md
└── retrospectives/           # per-branch / per-period post-mortems
    └── README.md
```

Plus the top-level living docs that operationalize it:

```
WORKING_ON.md       # active in-flight work
TODO.md             # prioritized backlog
OPERATOR_QUEUE.md   # actions requiring human attention
SESSION_LOG.md      # per-turn audit
COMPLETED.md        # append-only finished-work log with gravity context
UPSTREAM.md         # vendor-in provenance + 5-Q METHODOLOGY schema
UNIVERSAL_PATTERNS.md  # cross-project pattern catalog
```

And the typed memory layer:

```
~/.claude/projects/<sanitized-cwd>/memory/
├── MEMORY.md                 # index (one line per entry)
├── feedback_*.md             # corrections + validations
├── project_*.md              # in-flight project context
├── user_*.md                 # user role / preferences / goals
└── reference_*.md            # pointers to external systems
```

## Forking the methodology independently

If you don't want the whole `claude_preflight` bundle but DO want the methodology layer:

```bash
# 1. Fork or clone just the methodology directory
CP="$(mktemp -d)"
git clone --depth 1 https://github.com/JKSNS/claude_preflight.git "$CP"
cp -r "$CP"/governance/templates/methodology-tree ./methodology
cp "$CP"/governance/templates/{WORKING_ON,TODO,OPERATOR_QUEUE,SESSION_LOG,COMPLETED,UPSTREAM,UNIVERSAL_PATTERNS}.md .
rm -rf "$CP"

# 2. Edit methodology/CONSTITUTION.md to fill in your project's actual mission, success metric, invariants

# 3. Edit methodology/PRINCIPLES.md to keep only the principles that fit; add yours

# 4. Drop the ADR template and start writing your own under methodology/decisions/
```

The bundle's executable enforcement (`scripts/gate/agent-gate.sh`, `hooks/`, Cedar policies) doesn't come with this fork. The methodology itself is self-contained doctrine that any team can adopt without runtime enforcement.

## Upstream pulls

When `claude_preflight` evolves the methodology (adds a principle, refines a protocol, opens a new ADR), forks that want the updates run:

```bash
# Pull only the methodology tree from upstream
CP="$(mktemp -d)"
git clone --depth 1 https://github.com/JKSNS/claude_preflight.git "$CP"
diff -r ./methodology "$CP"/governance/templates/methodology-tree | less
# Cherry-pick the changes that fit your project
```
