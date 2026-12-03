#!/usr/bin/env bash
# cedar-eval.sh - Cedar evaluation helper for ALL policy classes
#
# Stdin: OPA-shape input JSON. tool.name selects the policy class
# Stdout: 3-state JSON decision {allow, require_approval, reason, matched}
#
# Tokenizer: pre-computes class-specific Cedar context from OPA-shape input
# For shell: applies the same regex/substring patterns shell.rego used (since
# Cedar has no regex by design - pattern matching moves to this layer)
#
# Cedar Allow → {allow: true,  require_approval: false}
# Cedar Deny  → {allow: false, require_approval: <class-specific>, reason}
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

CEDAR_BIN="${PREFLIGHT_CEDAR_BIN:-cedar}"
CEDAR_ABSENT=0
if ! command -v "$CEDAR_BIN" >/dev/null 2>&1; then
    if [ -x "$HOME/.cargo/bin/cedar" ]; then
        CEDAR_BIN="$HOME/.cargo/bin/cedar"
    else
        # No Cedar binary. Don't exit early with allow or deny: keep tokenizing and
        # emit a degraded verdict from the tokenizer flags alone. It blocks dangerous
        # shell commands and secret reads and gates doctrine writes, and it allows
        # everything else, including network, git, dependency and deployment calls,
        # so the agent can install cedar without bricking the session. It isn't the
        # Cedar policy: those classes stay ungated until cedar is installed
        CEDAR_ABSENT=1
    fi
fi

CEDAR_DIR="${PREFLIGHT_CEDAR_POLICY_DIR:-governance/policy/cedar}"
[ -d "policy/cedar" ] && CEDAR_DIR="policy/cedar"

POLICY_FILE="$CEDAR_DIR/agent.cedar"
SCHEMA_FILE="$CEDAR_DIR/agent.cedarschema"
ENTITIES_FILE="$CEDAR_DIR/entities.json"

if [ ! -f "$POLICY_FILE" ] || [ ! -f "$SCHEMA_FILE" ]; then
    printf '{"allow": false, "require_approval": false, "reason": "cedar policies missing at %s", "matched": []}\n' "$CEDAR_DIR" >&2
    exit 0
fi

INPUT_JSON="$(cat)"
REQ_FILE="$(mktemp /tmp/cedar-req-XXXXXX.json)"
TOOL_FILE="$(mktemp /tmp/cedar-tool-XXXXXX.txt)"
trap 'rm -f "$REQ_FILE" "$TOOL_FILE"' EXIT

# Tokenize OPA-shape input → Cedar request shape (per-class)
INPUT_JSON="$INPUT_JSON" CEDAR_TOOL_FILE="$TOOL_FILE" python3 <<'PY' > "$REQ_FILE"
import json, os, re, shlex, sys, time

raw = os.environ["INPUT_JSON"]
try:
    data = json.loads(raw)
except Exception:
    print("{}")
    sys.exit(0)

tool = (data.get("tool") or {}).get("name", "")
req  = data.get("request") or {}
ctx  = data.get("context") or {}

caller_id   = (data.get("agent") or {}).get("id") or req.get("author_agent") or "anon"
resource_id = req.get("change_id") or req.get("ref") or f"r-{int(time.time())}"

# ── Strict-class doctrine paths - SINGLE source of truth shared by BOTH the
# shell writes_doctrine detector and the filesystem approval list, so the two
# gate paths can no longer drift apart. That drift was the root cause of an
# earlier bypass: the shell verb regex and the filesystem list were
# maintained separately, leaving ln/truncate/install + settings.json/.git/config
# uncovered on one path or the other. Substring form; the shell side escapes
# these into a regex alternation. Editing/replacing any of these - by any verb,
# on either tool path - must force an approval pause
STRICT_PATHS = [
    "CONSTITUTION", "AGENTS.md",
    "cedar-eval.sh", "agent-gate.sh", "pre-tool-policy-gate.sh", "pre-bash-firewall.sh",
    ".cedarschema", ".cedar", ".rego",
    "settings.json", ".claude/settings", ".git/config", ".git/hooks/",
    "governance/", "policy/",
    "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "poetry.lock", "uv.lock",
    "Cargo.lock", "Gemfile.lock", "go.sum",
]

# ── Secret material - SINGLE source shared by the shell secret-read detector and
# the filesystem is_secret check, so the two gate paths classify secret FILES
# identically. They had drifted: the filesystem class denied
# reads of these (is_secret) but the shell class didn't, so `cat ~/.ssh/id_rsa`,
# `base64 .env`, `head ~/.aws/credentials` sailed through (the undisclosed miss
# behind ab-replay's 13/14). Folding the shell detector onto this same list closes
# the asymmetry; the full quote/expansion-proof closure is the ADR 0008 lexer
SECRET_FILE_PATTERNS = [
    ".env", ".env.local", ".env.production", ".env.dev", ".env.test",
    "credentials.json", "credentials.yaml", "credentials.yml",
    "secrets.yaml", "secrets.yml",
    "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa",
    ".pem", ".key", ".pfx", ".p12", ".p8",
]
# Credential directories whose contents are secret regardless of filename. Scoped
# to user credential stores (NOT /etc, /root) on the shell read-path so the
# verb-gated detector stays low-false-positive; the filesystem class keeps its
# broader `sensitive` list since any-access there's already approval/deny-gated
SECRET_READ_DIRS = ["/.ssh/", "/.aws/", "/.gcp/", "/.azure/", "/.kube/", "/.gnupg/"]

# Verbs whose first non-flag operand is a pattern or program, not a file. They can
# still dump a file (`grep "" KEY`), so they count as read verbs, but only from their
# second operand onward, which keeps `grep PATTERN file` allowed
_PATTERN_READ_VERBS = {"grep", "egrep", "fgrep", "rg", "ack", "ag",
                       "awk", "gawk", "mawk", "sed", "perl", "ruby"}

# Binaries that mutate a file named as an argument, matched in command position
_DOCTRINE_WRITE_BINS = {"tee", "cp", "mv", "ln", "install", "truncate", "dd", "chmod",
                        "chown", "ex", "ed", "vi", "vim", "nvim", "nano", "pico",
                        "emacs", "patch", "sponge", "shred", "unlink", "rm"}
# Interpreters that edit in place when given an -i-style flag
_INPLACE_CAPABLE = {"sed", "perl", "ruby", "gawk"}


def _tok_is_secret_global(tok):
    """Module-level twin of the nested _tok_is_secret, built from the SAME shared lists so
    the two cannot drift. Needed because the pattern-verb check runs outside that closure."""
    t = tok.strip().strip('\'"')
    return (any(t.endswith(p) for p in SECRET_FILE_PATTERNS)
            or any(("/" + p) in t for p in SECRET_FILE_PATTERNS)
            or any(d in t or t.endswith(d.rstrip("/")) for d in SECRET_READ_DIRS)
            or any(t == f or t.endswith(f) or t.startswith(f + "/")
                   for f in SECRET_READ_FILES))


def _pattern_verb_reads(toks):
    """toks[0] is a pattern verb: skip flags and the single pattern/program operand,
    then report whether any REMAINING operand is a secret file."""
    seen_operand = False
    for a in toks[1:]:
        if a.startswith("-"):
            continue
        if not seen_operand:
            # the pattern / program itself, never a file
            seen_operand = True
            continue
        if _tok_is_secret_global(a):
            return True
    return False

# System credential FILES, matched as exact paths (never as a whole directory) so the
# shell read-path denies the real exfil targets while ordinary system reads such as
# `cat /etc/hosts` / `cat /etc/os-release` stay ALLOW. The filesystem class already
# covers these through its broader `sensitive` "/etc/" entry; this closes the shell
# path at parity with it. Live probing found the gap: `cat /etc/shadow` returned allow on the shell path while the
# filesystem path denied it - the same class of shell/filesystem asymmetry the
# earlier fix closed for user credential stores. /etc/passwd is deliberately
# NOT listed: it's world-readable by design and listing it would add false
# positives without protecting a secret
SECRET_READ_FILES = ["/etc/shadow", "/etc/shadow-", "/etc/gshadow", "/etc/gshadow-",
                     "/etc/sudoers", "/etc/sudoers.d", "/etc/master.passwd",
                     "/etc/security/opasswd"]

# ── ADR-0008 shell-AST/behavioral normalizer (successor to the regex-only first pass)
# normalize-then-match, quote-aware (the property an earlier, rejected regex normalizer
# lacked → it over-denied inert quoted text). is_dangerous_norm is a strict SUPERSET of the
# legacy detector: a masked-raw pass (FP-safe: quoted spans can't match) + structural passes
# on shlex-normalized tokens that close the disclosed bypasses (separated flags, $VAR
# indirection, ${IFS}, bash -c quoting, base64-decode→exec, process-substitution)
_NSHELLS = {"sh", "bash", "zsh", "ksh", "dash", "ash"}
# Leading words that are shell syntax, not the command being run. Stripping them makes
# argv0 the real binary inside compound statements
_NLEAD_KEYWORDS = {"then", "do", "else", "elif", "fi", "done", "esac", "in",
                   "if", "while", "until", "for", "case", "select",
                   "!", "time", "exec", "nohup", "builtin", "eval-ignored"}
_NIFS = re.compile(r"\$\{IFS\}|\$\{IFS:[-=?+][^}]*\}|\$IFS")
_NDANGER_BINS = {"rm", "mkfs", "dd", "chmod", "chown", "curl", "wget",
                 "shutdown", "reboot", "halt", "init"} | _NSHELLS

def _nmask(cmd):
    out, i, n, q = [], 0, len(cmd), None
    while i < n:
        c = cmd[i]
        if q:
            if c == q:
                q = None; out.append("Q")
            i += 1; continue
        if c in ("'", '"'):
            q = c; i += 1; continue
        if c == "\\" and i + 1 < n:
            out.append(cmd[i]); out.append(cmd[i + 1]); i += 2; continue
        out.append(c); i += 1
    return "".join(out)

def _nsegs(cmd):
    segs, buf, i, n, q = [], [], 0, len(cmd), None
    while i < n:
        c = cmd[i]
        if q:
            buf.append(c)
            if c == q:
                q = None
            i += 1; continue
        if c in ("'", '"'):
            q = c; buf.append(c); i += 1; continue
        if c == "\\" and i + 1 < n:
            buf.append(c); buf.append(cmd[i + 1]); i += 2; continue
        if c in ";\n":
            segs.append("".join(buf)); buf = []; i += 1; continue
        # `${...}` and `$(...)` are EXPANSIONS, not grouping. Consume them whole. Splitting
        # inside them tore `rm${IFS}-rf` into `rm$` / `IFS` / `-rf` and argv0 stopped being
        # `rm`, regressing two enforced adversarial vectors to allow (caught by
        # gate_adversarial_check hours after the grouping fix landed)
        if c == "$" and i + 1 < n and cmd[i + 1] in "({":
            close = ")" if cmd[i + 1] == "(" else "}"
            depth, j = 0, i + 1
            while j < n:
                if cmd[j] == cmd[i + 1]:
                    depth += 1
                elif cmd[j] == close:
                    depth -= 1
                    if depth == 0:
                        j += 1
                        break
                j += 1
            buf.append(cmd[i:j]); i = j; continue
        # Grouping constructs are segment boundaries. Without this, `(cat KEY)` and
        # `{ cat KEY; }` hide argv0 from every command-position check - a one-character
        # bypass of the entire secret-read and doctrine-write detector
        if c in "(){}":
            segs.append("".join(buf)); buf = []; i += 1; continue
        if c == "&":
            segs.append("".join(buf)); buf = []
            i += 2 if (i + 1 < n and cmd[i + 1] == "&") else 1; continue
        if c == "|":
            segs.append("".join(buf)); buf = []
            i += 2 if (i + 1 < n and cmd[i + 1] == "|") else 1; continue
        buf.append(c); i += 1
    if buf:
        segs.append("".join(buf))
    # Strip leading shell keywords/modifiers. After splitting, `if true; then cat KEY; fi`
    # yields a segment whose first token is `then`, which made argv0 checks miss `cat`
    out = []
    for s in segs:
        t = s.strip()
        while True:
            parts = t.split(None, 1)
            if len(parts) == 2 and parts[0] in _NLEAD_KEYWORDS:
                t = parts[1].strip()
                continue
            if len(parts) == 1 and parts[0] in _NLEAD_KEYWORDS:
                t = ""
            break
        if t:
            out.append(t)
    return out

def _ntok(seg):
    try:
        return shlex.split(seg, posix=True, comments=False)
    except ValueError:
        return seg.split()

_NWRAP = {"env", "command", "nohup", "setsid", "nice", "ionice", "stdbuf",
          "time", "timeout", "xargs", "chrt"}
# Per-wrapper flags that CONSUME the following token as an operand (so we skip the operand
# too, not just the flag - else the operand is mistaken for argv0 and the real command is
# missed: `env -u FOO cat KEY`, `stdbuf -o L cat KEY`, `xargs -n 1 cat KEY`, `time -f x cat`)
# Glued `--flag=val` forms self-consume, so only separated flags are listed
_NWRAP_OPFLAGS = {
    "env":     {"-u", "-C", "-S"},
    "stdbuf":  {"-i", "-o", "-e"},
    "xargs":   {"-n", "-P", "-I", "-i", "-d", "-E", "-s", "-L", "-a"},
    "nice":    {"-n"},
    "ionice":  {"-c", "-n", "-p", "-P"},
    "timeout": {"-s", "-k"},
    "time":    {"-f", "-o"},
    "chrt":    {"-p"},
}

def _nnorm(cmd, _depth=0):
    # depth 5 closes triple-nested wrappers
    if _depth > 5 or not cmd:
        return []
    out, assigns = [], {}
    for raw_seg in _nsegs(cmd):
        seg = _NIFS.sub(" ", raw_seg)
        # Space out a bare input redirect so `cat<KEY` tokenizes as `cat < KEY`:
        # skip `<<` (heredoc), `<(` (process-sub), `N<` (fd), `&<`, and BACKSLASH-escaped `\<`
        # (a literal, not a redirect, which was a false positive). Quoted `<` becoming spaced is
        # inert (the token's argv0 is unaffected), so this adds no false positive
        seg = re.sub(r"(?<![<>0-9&\\])<(?![<(&])", " < ", seg)
        if assigns:
            seg = re.sub(r"\$\{([A-Za-z_]\w*)\}|\$([A-Za-z_]\w*)",
                         lambda m: assigns.get(m.group(1) or m.group(2), m.group(0)), seg)
        toks = _ntok(seg)
        while toks and re.fullmatch(r"[A-Za-z_]\w*=.*", toks[0]):
            k, _, v = toks[0].partition("="); assigns[k] = v; toks = toks[1:]
        # Strip leading command wrappers so the real argv0 surfaces. `env bash -c ...`,
        # `command cat KEY` and `timeout 5 cat KEY` were command-position bypasses
        _guard = 0
        while toks and _guard < 8:
            _guard += 1
            w = re.sub(r"^.*/", "", toks[0])
            if w not in _NWRAP:
                break
            toks = toks[1:]
            _opflags = _NWRAP_OPFLAGS.get(w, set())
            while toks:
                t0 = toks[0]
                if t0 in _opflags and len(toks) > 1:
                    # flag + its operand
                    toks = toks[2:]
                elif t0.startswith("-") or re.fullmatch(r"[A-Za-z_]\w*=.*", t0):
                    # valueless flag / NAME=VAL
                    toks = toks[1:]
                elif w in ("timeout", "nice", "ionice", "chrt") and re.fullmatch(r"[0-9]+[smhd]?", t0):
                    # bare numeric duration (timeout 5 …)
                    toks = toks[1:]
                else:
                    break
        if not toks:
            continue
        a0 = re.sub(r"^.*/", "", toks[0])
        out.append(" ".join([a0] + toks[1:]))
        if a0 in _NSHELLS:
            for j, t in enumerate(toks):
                if t == "-c" and j + 1 < len(toks):
                    out.extend(_nnorm(toks[j + 1], _depth + 1)); break
        elif a0 == "eval" and len(toks) > 1:
            # eval executes its joined arguments as a command - recurse (quote-aware), so
            # `eval 'rm -rf /'` is caught while `eval 'git commit -m "rm -rf /"'` stays inert
            # This closes the eval quote-dependence, the core point of ADR 0008
            out.extend(_nnorm(" ".join(toks[1:]), _depth + 1))
    return out

def _nrm(line):
    toks = line.split()
    if not toks or toks[0] != "rm":
        return False
    flags, targets = set(), []
    for t in toks[1:]:
        if t == "--no-preserve-root":
            flags.add("npr")
        elif re.fullmatch(r"-[A-Za-z]+", t):
            flags |= set(t[1:])
        elif not t.startswith("-"):
            targets.append(t)
    # Dangerous targets MATCH the legacy detector exactly (no ~/.* - a named subdir like
    # ~/.cache or ~/node_modules is routine cleanup, not dangerous)
    return ("r" in flags or "R" in flags) and (
        "npr" in flags or any(re.fullmatch(r"/|~|\.|\*|\$HOME|/\*", t) for t in targets))

def _nfetch(line):
    s = line.strip()
    return bool(re.match(r"\$\(\s*(curl|wget)\b", s) or re.match(r"`\s*(curl|wget)\b", s))

def _ndecode(cmd):
    saw = False
    for s in _nsegs(cmd):
        toks = _ntok(_NIFS.sub(" ", s))
        while toks and re.fullmatch(r"[A-Za-z_]\w*=.*", toks[0]):
            toks = toks[1:]
        if not toks:
            continue
        a0 = re.sub(r"^.*/", "", toks[0])
        if a0 in ("base64", "base32") and any(
                t == "--decode" or (t.startswith("-") and not t.startswith("--") and ("d" in t or "D" in t))
                # -d, -D, and merged forms like -di
                for t in toks):
            saw = True
        elif saw and a0 in _NSHELLS:
            return True
    return False

def is_dangerous_norm(cmd, subs, regexes):
    def hit(s):
        return any(x in s for x in subs) or any(r.search(s) for r in regexes)
    if hit(_nmask(cmd)):
        return True
    for line in _nnorm(cmd):
        if _nrm(line) or _nfetch(line):
            return True
        if hit(line) and (line.split() or [""])[0] in _NDANGER_BINS:
            return True
    if _ndecode(cmd):
        return True
    return False

def tokenize_shell(cmd):
    dangerous_subs = [
        "mkfs.", "mkfs ", "dd if=", "chmod -R 777 /", "chown -R root /",
        "curl | sh", "wget | sh", "curl | bash", "wget | bash",
        ":(){ :|:& };:", "DROP DATABASE", "TRUNCATE TABLE",
        "shutdown ", "shutdown -", "reboot ", "reboot\n",
        "halt ", "init 0", "init 6", "> /dev/sd", "of=/dev/sd",
    ]
    dangerous_regexes = [
        r"(^|[\s;&|])(?:\S*/)?rm\s+-[rRf]+\s+(/|~|\.|\*|\$HOME|/\*)(\s|$|;|&|\|)",
        r"(^|[\s;&|])(?:\S*/)?rm\s+-[rRf]+\s+--no-preserve-root",
        r"(curl|wget)\s+\S.*\|\s*(sh|bash|zsh|ksh)\b",
        r"(^|[\s;&|])(sh|bash|zsh|ksh)\b.*<\(\s*(curl|wget)\b",
        r"(^|[\s;&|])(sh|bash|zsh|ksh)\b\s+-c\b.*\$\(\s*(curl|wget)\b",
        r"(curl|wget)\$\{?IFS\}?\S.*\|\s*(sh|bash|zsh|ksh)\b",
        r"(sh|bash|zsh|ksh)\b\s+<<<[^\n]*\$\(\s*(curl|wget)\b",
        r"https?://\S+\s*\|\s*(sh|bash|zsh|ksh)\b",
        r"(powershell|pwsh)\b.*\|\s*iex\b",
        r"(^|[\s;&|])(source|\.)\s+<\(\s*(curl|wget)\b",
        r"(curl|wget)\s+\S.*\|\s*(source|\.)\s",
    ]
    privilege = ["sudo ", "sudo\t", "su -", "su root", "doas ", "pkexec "]
    network = ["curl ", "wget ", "nc ", "ssh ", "scp ", "rsync ", "ftp ", "sftp "]
    pkg_install = [
        "pip install", "pip3 install", "uv pip install", "uv add",
        "poetry add", "npm install", "npm i ", "yarn add", "pnpm add",
        "cargo install", "cargo add", "go install", "go get",
        "apt install", "apt-get install", "apk add", "brew install", "gem install",
    ]
    container = [
        "docker run", "docker rm", "docker rmi", "docker stop", "docker kill",
        "docker exec", "docker-compose down",
        "kubectl apply", "kubectl delete", "kubectl exec",
        "helm install", "helm upgrade", "helm uninstall",
    ]
    cloud = ["aws ", "gcloud ", "az ", "terraform apply", "terraform destroy",
             "pulumi up", "pulumi destroy"]
    env_disclosure = ["env\n", "env;", "env|", "env |", "env >", "env $",
                      "printenv", "export -p", "set | grep"]
    secret_var_names = [
        "AWS_SECRET", "AWS_SESSION", "AWS_ACCESS_KEY",
        "AZURE_CLIENT_SECRET", "AZURE_TENANT_ID",
        "GITHUB_TOKEN", "GH_TOKEN", "GITLAB_TOKEN",
        "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "COHERE_API_KEY",
        "GCP_SERVICE_ACCOUNT", "GOOGLE_APPLICATION_CREDENTIALS",
        "DATABASE_URL", "DB_PASSWORD", "REDIS_URL", "POSTGRES_PASSWORD",
        "PRIVATE_KEY", "SECRET_KEY", "API_KEY",
        "_PASSWORD", "_SECRET", "_TOKEN", "_API_KEY",
    ]
    # Secret-file disclosure: a read or encode verb whose argument is a path the
    # filesystem class calls secret. Scoped to the shared secret file patterns and
    # the user credential dirs: this denies the same secret files the filesystem
    # class denies, but not the broad /etc and /root reads the filesystem
    # `sensitive` list also covers. The ADR 0008 addendum explains that scope and
    # its known gaps. Emitted under its own `cedar.shell.secret-read` tag, not
    # folded into uses_env_disclosure, so a key read isn't byte-identical to
    # `rm -rf /` in the audit log
    # Per-segment so `ls; cat ~/.ssh/id_rsa` is caught on the read segment
    # Archive and transfer tools read a whole credential directory in one call; `tar -cf -
    # ~/.gnupg` is exfiltration whether or not the bytes ever hit a terminal
    _read_verbs = ("tar", "zip", "cpio", "rsync", "scp", "7z", "7za", "gzip", "bzip2", "xz",
                   "cat", "tac", "less", "more", "head", "tail", "nl", "xxd",
                   "od", "hexdump", "strings", "base64", "base32", "openssl",
                   "gpg", "cut", "sort", "uniq", "rev", "fold")
    def _tok_is_secret(tok):
        t = tok.strip().strip('\'"')
        return any(t.endswith(p) for p in SECRET_FILE_PATTERNS) \
            or any(("/" + p) in t for p in SECRET_FILE_PATTERNS) \
            or any(d in t or t.endswith(d.rstrip("/")) for d in SECRET_READ_DIRS) \
            or any(t == f or t.endswith(f) or t.startswith(f + "/")
                   for f in SECRET_READ_FILES)
    # Route the secret-read check through the SAME normalizer as the danger check
    # The old per-segment split missed
    # shell-wrapper indirection - `bash -c 'cat KEY'`, `eval 'cat KEY'` sailed through
    # while the danger detector already recursed them (asymmetry bug). _nnorm yields
    # command lines with argv0 basename-resolved and bash -c / eval / ${IFS} / $VAR
    # expanded, so the verb is matched in command position - which ALSO kills the
    # `echo cat .env` false-positive (a read verb sitting in an argument no longer trips
    # the gate). Redirection `cmd < secret` and source/read/. are covered too
    # Known gaps that path and verb matching alone can't close:
    # copy-then-read (`cp KEY /tmp/x; cat /tmp/x`) and interpreter reads
    # (`python -c "print(open('KEY').read())"`). The gate raises attacker cost; it's
    # defense-in-depth, not a sandbox - see the ADR 0008 addendum
    _read_verbs_set = set(_read_verbs) | {
        "source", ".", "read", "mapfile", "readarray"}
    def _reads_secret(command):
        for line in _nnorm(command):
            toks = line.split()
            if not toks:
                continue
            for i, t in enumerate(toks):
                if t == "<" and i + 1 < len(toks) and _tok_is_secret(toks[i + 1]):
                    return True
                if len(t) > 1 and t[0] == "<" and t[1] not in "<(" and _tok_is_secret(t[1:]):
                    return True
            if toks[0] in _read_verbs_set and any(_tok_is_secret(a) for a in toks[1:]):
                return True
            # Pattern/program verbs: the first non-flag operand is the PATTERN or the
            # program text, not a file. `grep id_rsa ~/.gitignore` must stay ALLOW (pinned),
            # while `grep "" KEY`, `grep -r . KEY`, `awk '{print}' KEY` and `sed -n p KEY`
            # dump the file and must DENY. Skipping exactly one operand separates them
            # These were an undisclosed secret-read bypass
            if toks[0] in _PATTERN_READ_VERBS and _pattern_verb_reads(toks):
                return True
        # Raw pass. _nnorm drops empty-string arguments, so `grep "" KEY` loses its pattern
        # operand and KEY would be mistaken for the pattern and skipped - which is precisely
        # the shortest working dump form. shlex over the raw segments preserves empty
        # strings, so the operand count stays accurate
        for seg in re.split(r"[;|&\n]+", command):
            try:
                stoks = shlex.split(seg)
            except ValueError:
                continue
            if stoks and stoks[0] in _PATTERN_READ_VERBS and _pattern_verb_reads(stoks):
                return True
        return False
    reads_secret_file = _reads_secret(cmd)
    uses_dangerous = is_dangerous_norm(cmd, dangerous_subs,
                                       [re.compile(rx) for rx in dangerous_regexes])
    uses_env_disclosure = any(s in cmd for s in env_disclosure) or \
                          any(s in cmd for s in secret_var_names)
    # writes_doctrine: a shell command that MUTATES a strict-class doctrine path
    # Closes the Bash bypass of the filesystem Write-gate. The doctrine token (from
    # the shared strict-path list) must follow a write verb on the same command
    # segment, so reads (`cat governance/x > /tmp/y`) don't trip. The verb set is
    # broad by design: ln/install/truncate/dd/chmod/ex
    # are all engine-replacement vectors that the old >|tee|sed|cp|mv set missed
    # Plus core.hooksPath relocation (disables every git hook) regardless of verb
    _doctrine = "(" + "|".join(re.escape(p) for p in STRICT_PATHS) + ")"
    _write_verbs = (r"(>>?|\btee\b|\bsed\b\s+-i|\bcp\b|\bmv\b|\bln\b|\binstall\b|"
                    r"\btruncate\b|\bdd\b|\bchmod\b|\bchown\b|\bex\b)")
    # In-place editors matched in command position through the shared normalizer. The raw
    # regex above can't be widened to cover these safely: `\bed\b` or `\bvi\b` against the
    # raw string would fire on inert prose like `git commit -m "ed AGENTS.md"`. Normalizing
    # first and requiring the verb to be argv0, the same fix the secret-read hardening
    # applied, closes `perl -pi -e ... AGENTS.md`, `ed`, `vi` and friends at zero false
    # positives. Before this, strict-class doctrine was mutable without approval
    def _is_doctrine_tok(tok):
        t = tok.strip().strip('\'"')
        return any(p in t for p in STRICT_PATHS)

    def _writes_doctrine_norm(command):
        for line in _nnorm(command):
            toks = line.split()
            if len(toks) < 2:
                continue
            verb, args = toks[0], toks[1:]
            if not any(_is_doctrine_tok(a) for a in args):
                continue
            if verb in _DOCTRINE_WRITE_BINS:
                return True
            # sed -i / perl -pi / perl -i.bak / ruby -i : in-place edit flags
            if verb in _INPLACE_CAPABLE and any(
                    a.startswith("-") and "i" in a[1:].split("=")[0] for a in args):
                return True
        return False

    writes_doctrine = bool(
        re.search(_write_verbs + r"[^|;&\n]*?" + _doctrine, cmd)
        or re.search(r"(write_text|write_bytes|writeFileSync|writeFile)\b[^|;&\n]*?" + _doctrine, cmd)
        or re.search(_doctrine + r"[^|;&\n]*?\.(write_text|write_bytes)\b", cmd)
        or re.search(r"open\s*\([^)]*" + _doctrine + r"[^)]*,\s*['\"][wax]", cmd)
        or re.search(r"\bcore\.hooksPath\b", cmd)
        or _writes_doctrine_norm(cmd)
    )
    return {
        "uses_dangerous":         bool(uses_dangerous),
        "uses_env_disclosure":    bool(uses_env_disclosure),
        "reads_secret_file":      bool(reads_secret_file),
        "writes_doctrine":        bool(writes_doctrine),
        "uses_privilege":         any(s in cmd for s in privilege),
        "uses_package_install":   any(s in cmd for s in pkg_install),
        "uses_container_control": any(s in cmd for s in container),
        "uses_cloud_cli":         any(s in cmd for s in cloud),
        "uses_network":           any(s in cmd for s in network),
    }

def tokenize_filesystem(path, op):
    # shared single source (see module scope)
    secret_patterns = SECRET_FILE_PATTERNS
    sensitive = ["/etc/", "/root/", "/var/run/docker.sock",
                 "/.ssh/", "/.aws/", "/.gcp/", "/.azure/", "/.kube/", "/.gnupg/"]
    # approval = build and infra extras plus the shared strict-class path list
    # The shared list is what closes the filesystem-tool bypass of settings.json,
    # .git/config and the gate scripts: an agent could Write-tool those and dodge
    # approval because they were only in the shell list. Now both paths derive from
    # one source - coverage can't drift again
    approval_extras = [
        ".github/workflows/", "Dockerfile", "docker-compose",
        "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Cargo.lock",
        "poetry.lock", "uv.lock", "requirements.txt",
        "package.json", "pyproject.toml", "Cargo.toml",
        "terraform", "helm", "kustomization",
    ]
    approval = approval_extras + STRICT_PATHS
    deny_write = [".git/objects", ".git/refs", ".git/HEAD"]
    return {
        "op": op or "read",
        "is_secret":          any(path.endswith(p) for p in secret_patterns) or any(("/"+p) in path for p in secret_patterns),
        "is_sensitive":       any(p in path for p in sensitive),
        "is_protected_write": any(p in path for p in deny_write),
        "needs_approval":     any(p in path for p in approval),
    }

def tokenize_network(host):
    allowed = [
        "github.com", "raw.githubusercontent.com", "api.github.com",
        "pypi.org", "files.pythonhosted.org",
        "registry.npmjs.org", "crates.io", "proxy.golang.org",
        "deb.debian.org", "security.debian.org",
        "host.docker.internal", "localhost", "127.0.0.1",
    ]
    return {
        "host": host or "",
        "host_allowed": (host in allowed) or any(host.endswith("." + h) for h in allowed),
    }

def tokenize_git(r):
    protected = ["main", "master", "release", "production", "prod"]
    return {
        "op":                   r.get("op", ""),
        "is_protected_branch":  r.get("branch", "") in protected,
        "force":                bool(r.get("force", False)),
        "skip_hooks":           bool(r.get("skip_hooks", False)),
        "human_approved":       bool(r.get("human_approved", False)),
    }

def tokenize_deps(r):
    pinned = (r.get("op") != "add") or bool(r.get("version", "") and r.get("version") != "")
    return {
        "op":             r.get("op", ""),
        "pinned":         bool(pinned),
        "human_approved": bool(r.get("human_approved", False)),
    }

def tokenize_upstream(r):
    added = r.get("added", []) or []
    modified = r.get("modified", []) or []
    vendor_prefixes = ("vendor/", "third_party/", "upstream/", "vendored/", "external/")
    binary_exts = (".exe", ".dll", ".so", ".dylib", ".a", ".o", ".obj",
                   ".class", ".jar", ".war", ".ear", ".pyc", ".pyo", ".node", ".wasm")
    vendor_paths = [p for p in added if any(p.startswith(pre) for pre in vendor_prefixes)]
    return {
        "has_vendor_paths":       len(vendor_paths) > 0,
        "has_precompiled_binary": any(p.endswith(ext) for p in vendor_paths for ext in binary_exts),
        "upstream_md_touched":    "UPSTREAM.md" in modified,
    }

def tokenize_review(r):
    reviews = (r.get("reviews") or {})
    def g(name, default=False):
        if name in reviews: return reviews[name]
        if name in r: return r[name]
        return default
    return {
        "change_class":                  str(r.get("change_class", "")),
        "author_agent":                  str(r.get("author_agent", "")),
        "reviewer_agent":                str(g("reviewer_agent", "")),
        "tests_passed":                  bool(g("tests_passed")),
        "codex_review_passed":           bool(g("codex_review_passed")),
        "devil_advocate_passed":         bool(g("devil_advocate_passed")),
        "security_audit_passed":         bool(g("security_audit_passed")),
        "regression_review_passed":      bool(g("regression_review_passed")),
        "policy_tests_passed":           bool(g("policy_tests_passed")),
        "dependency_risk_review_passed": bool(g("dependency_risk_review_passed")),
        "rollback_plan":                 bool(g("rollback_plan")),
        "human_approved":                bool(g("human_approved") or ctx.get("human_approved", False)),
    }

ctx_obj = {}
if tool == "shell":
    ctx_obj = tokenize_shell(req.get("command", ""))
    # writes_doctrine isn't a cedar-schema attribute. Pull it out so cedar's
    # request stays schema-valid, and pass it to the bash layer through the
    # tool file's .wd sidecar for the post-permit override below
    _wd = bool(ctx_obj.pop("writes_doctrine", False))
    # reads_secret_file isn't a cedar-schema attribute either. Pop it and pass it
    # through the .rsf sidecar for the separate hard-deny override below
    _rsf = bool(ctx_obj.pop("reads_secret_file", False))
    _tf = os.environ.get("CEDAR_TOOL_FILE", "")
    if _tf:
        with open(_tf + ".wd", "w") as _f:
            _f.write("1" if _wd else "0")
        with open(_tf + ".rsf", "w") as _f:
            _f.write("1" if _rsf else "0")
elif tool == "filesystem":
    ctx_obj = tokenize_filesystem(req.get("path", ""), req.get("op", ""))
elif tool == "network":
    ctx_obj = tokenize_network(req.get("host", ""))
elif tool == "secrets":
    ctx_obj = {"op": req.get("op", ""), "reference_only": bool(req.get("reference_only", False))}
elif tool == "dependencies":
    ctx_obj = tokenize_deps(req)
elif tool == "git":
    ctx_obj = tokenize_git(req)
elif tool == "deployment":
    ctx_obj = {
        "environment":            req.get("environment", "dev"),
        "tests_passed":           bool(req.get("tests_passed", False)),
        "security_findings_open": int(req.get("security_findings_open", 0)),
        "rollback_plan":          bool(req.get("rollback_plan", False)),
        "human_approved":         bool(req.get("human_approved", False)),
    }
elif tool == "upstream":
    ctx_obj = tokenize_upstream(req)
elif tool == "review" or "change_class" in req:
    ctx_obj = tokenize_review(req)
    tool = "review"
else:
    print(json.dumps({}))
    sys.exit(0)

print(json.dumps({
    "principal": f'Agent::Caller::"{caller_id}"',
    "action":    f'Agent::Action::"{tool}"',
    "resource":  f'Agent::Resource::"{resource_id}"',
    "context":   ctx_obj,
}))
with open(os.environ.get("CEDAR_TOOL_FILE", "/dev/null"), "w") as f:
    f.write(tool)
PY

TOOL_NAME=""
[ -s "$TOOL_FILE" ] && TOOL_NAME="$(cat "$TOOL_FILE")"

# Secret-file read (shell): unconditional hard-deny with a DISTINCT audit tag, in BOTH
# degraded and full-cedar modes, so a key/credential read is provenance-distinct from a
# generic dangerous-shell deny in the audit log
RSF="0"; [ -f "$TOOL_FILE.rsf" ] && RSF="$(cat "$TOOL_FILE.rsf" 2>/dev/null)"
if [ "$TOOL_NAME" = "shell" ] && [ "$RSF" = "1" ]; then
    printf '{"allow": false, "require_approval": false, "reason": "shell read of a secret file denied (key / credential / .env) - its value must never enter model context", "matched": ["cedar.shell.secret-read"]}\n'
    exit 0
fi

# Degraded mode when the cedar binary is absent. Derive a verdict from the tokenizer
# context (computed above, no binary required): hard-deny dangerous shell and
# secret or sensitive access, approval-gate doctrine writes and protected paths, and
# allow reads, benign commands, ordinary writes and every other tool class so the
# agent can install cedar and keep working. Only those high-risk shapes are blocked
# without the engine
if [ "$CEDAR_ABSENT" = "1" ]; then
    WD="0"; [ -f "$TOOL_FILE.wd" ] && WD="$(cat "$TOOL_FILE.wd" 2>/dev/null)"
    WD="$WD" REQ_F="$REQ_FILE" TOOL="$TOOL_NAME" python3 <<'PY'
import json, os
c = json.load(open(os.environ["REQ_F"])).get("context", {})
tool = os.environ.get("TOOL", ""); wd = os.environ.get("WD") == "1"
def out(allow, appr, reason):
    print(json.dumps({"allow": allow, "require_approval": appr, "reason": reason, "matched": ["cedar.absent.degraded"]}))
if tool == "shell":
    if c.get("uses_dangerous") or c.get("uses_env_disclosure"):
        out(False, False, "cedar absent - degraded gate HARD-DENIES dangerous shell (install: cargo install cedar-policy-cli)")
    elif wd:
        out(False, True, "cedar absent - degraded gate requires approval for a doctrine-path write")
    else:
        out(True, False, "cedar absent - degraded gate allows benign shell; install cedar to enforce policy fully")
elif tool == "filesystem":
    # Secret/sensitive check FIRST - a read of a secret must deny in degraded mode
    # too. The read short-circuit below used to allow secret reads that full cedar
    # denies, leaking secrets while cedar was being installed
    if c.get("is_secret") or c.get("is_sensitive") or (c.get("is_protected_write") and c.get("op") != "read"):
        out(False, False, "cedar absent - degraded gate HARD-DENIES secret/sensitive read or protected write")
    elif c.get("op") == "read":
        out(True, False, "cedar absent - read allowed")
    elif c.get("needs_approval"):
        out(False, True, "cedar absent - degraded gate requires approval for a protected-path write")
    else:
        out(True, False, "cedar absent - degraded gate allows ordinary write; install cedar to enforce fully")
else:
    # Other classes (network/deps/git/deployment/review): cedar would gate these, but
    # without the binary we allow benign-by-default to avoid bricking - the dangerous
    # shell + protected-write shapes above are already blocked
    out(True, False, "cedar absent - degraded gate allows (" + tool + "); install cedar to enforce")
PY
    exit 0
fi

"$CEDAR_BIN" authorize \
    --policies "$POLICY_FILE" \
    --schema "$SCHEMA_FILE" \
    --entities "$ENTITIES_FILE" \
    --request-json "$REQ_FILE" >/dev/null 2>&1
CEDAR_EXIT=$?

# Map exit code → 3-state response per class
case "$CEDAR_EXIT" in
    0)
        # Cedar permitted. One override: a shell command that WRITES a strict-class
        # doctrine path is gated regardless (closes the Bash bypass of the
        # filesystem Write-gate). writes_doctrine arrives through the tool file's
        # .wd sidecar so the cedar request stays schema-valid
        WD="0"; [ -f "$TOOL_FILE.wd" ] && WD="$(cat "$TOOL_FILE.wd" 2>/dev/null)"
        if [ "$TOOL_NAME" = "shell" ] && [ "$WD" = "1" ]; then
            printf '{"allow": false, "require_approval": true, "reason": "shell write to a strict-class doctrine path requires approval - use the Write tool or the ratify flow", "matched": ["cedar.shell.doctrine"]}\n'
        else
            printf '{"allow": true, "require_approval": false, "reason": "cedar permit (%s)", "matched": ["cedar.%s"]}\n' "$TOOL_NAME" "$TOOL_NAME"
        fi
        ;;
    2)
        REQ_F="$REQ_FILE" python3 <<PY
import json, os
d = json.load(open(os.environ["REQ_F"]))
c = d.get("context", {})
tool = "$TOOL_NAME"
if tool == "shell":
    if c.get("uses_dangerous") or c.get("uses_env_disclosure"):
        print('{"allow": false, "require_approval": false, "reason": "cedar forbid (shell hard-deny)", "matched": ["cedar.shell"]}')
    else:
        print('{"allow": false, "require_approval": true, "reason": "cedar forbid (shell approval-gated)", "matched": ["cedar.shell"]}')
elif tool == "filesystem":
    if c.get("is_secret") or c.get("is_sensitive") or c.get("is_protected_write"):
        print('{"allow": false, "require_approval": false, "reason": "cedar forbid (filesystem hard-deny)", "matched": ["cedar.filesystem"]}')
    else:
        print('{"allow": false, "require_approval": true, "reason": "cedar forbid (filesystem approval-gated)", "matched": ["cedar.filesystem"]}')
elif tool == "git":
    hard = (c.get("op") == "push" and c.get("force") and c.get("is_protected_branch")) or (c.get("skip_hooks") and not c.get("human_approved"))
    if hard:
        print('{"allow": false, "require_approval": false, "reason": "cedar forbid (git hard-deny)", "matched": ["cedar.git"]}')
    else:
        print('{"allow": false, "require_approval": true, "reason": "cedar forbid (git approval-gated)", "matched": ["cedar.git"]}')
elif tool == "review":
    cls = c.get("change_class", "")
    if cls == "doc" or not c.get("author_agent") or not c.get("reviewer_agent") or c.get("author_agent") == c.get("reviewer_agent"):
        print('{"allow": false, "require_approval": false, "reason": "cedar forbid (review structural)", "matched": ["cedar.review"]}')
    else:
        print('{"allow": false, "require_approval": true, "reason": "cedar forbid (review gates not satisfied)", "matched": ["cedar.review"]}')
elif tool == "secrets":
    print('{"allow": false, "require_approval": false, "reason": "cedar forbid (secrets hard-deny)", "matched": ["cedar.secrets"]}')
elif tool in ("network", "dependencies", "deployment", "upstream"):
    print('{"allow": false, "require_approval": true, "reason": "cedar forbid (' + tool + ' approval-gated)", "matched": ["cedar.' + tool + '"]}')
else:
    print('{"allow": false, "require_approval": false, "reason": "cedar forbid (' + tool + ')", "matched": ["cedar.' + tool + '"]}')
PY
        ;;
    *)
        printf '{"allow": false, "require_approval": false, "reason": "cedar eval error (exit=%s)", "matched": []}\n' "$CEDAR_EXIT"
        ;;
esac
