# 0008 - Shell-AST / behavioral tokenizer (proposed successor to the regex first-pass)

Status:    accepted (direction; implementation pending)
Date:      2026-06-03
Authors:   project
Reviewers: cross-vendor review + council; ratified 2026-06-03

## Context

The shell gate's danger detection lives in `scripts/gate/cedar-eval.sh` as a regex/substring
tokenizer (ADR 0006: Cedar has no regex, so pattern-matching moved to this layer). It is
a **fast first-pass signal layer**, not a complete fence. `tests/gate_adversarial_check.py`
red-teams it and discloses what slips. As of 2026-06-03, after closing the `/bin/rm`
path-prefix bypass (ratified), **four bypasses remain open** and are structurally beyond
regex:

| Bypass | Why regex can't close it |
|---|---|
| separated flags `rm -r -f /` | needs flag-set normalization (r and f as distinct tokens) |
| env-indirection `X=rm; $X -rf /` | needs shell variable expansion to resolve `$X → rm` |
| base64-decode pipe `… | base64 -d | sh` | needs decode + dataflow across the pipe |
| quoted in `bash -c '…'` | needs to parse the nested command string |

Each new regex patch closes one vector while the obfuscation surface grows faster than
the patches - a treadmill that risks false "airtight" confidence. (Today that risk is
held in check because the adversarial suite emits `PASS_WITH_DISCLOSED_GAPS` and lists
open bypasses loudly - green never means sealed.)

## Decision

Evolve the shell tokenizer from regex-only to a **normalize-then-match** pipeline, as a
layer that wraps (not replaces) the current regex pass:

1. **Normalize** the command before matching: resolve the basename of argv[0]
   (`/bin/rm → rm`), normalize/merge flag tokens (`-r -f → -rf`), strip one level of
   quoting, and expand simple literal `VAR=val; $VAR` assignments. Prefer a real parser
   (`shlex` / a bash `-n` dry-parse) over more regex.
2. Run the existing dangerous-pattern checks against BOTH the raw and the normalized
   forms (defense-in-depth; raw catches what normalization might mangle).
3. Keep the regex layer as the fast pre-filter; the AST/normalizer is the second pass for
   the classes regex provably cannot see.

**Acceptance set** (the suite that must go green when this lands): the four bypasses
above, plus the full existing golden_shell corpus with **zero regressions** and no new
false-positives on benign path-prefixed / quoted commands.

## Consequences

- This is the strategic successor to single-vector regex patches; those remain legitimate
  stopgaps until it lands (e.g. the ratified `/bin/rm` fix).
- It is a STRICT-CLASS change to the gate engine → must follow the same gate this ADR's
  own fix did: validated on a copy, cross-vendor review, council, human ratify.
- Risk: a normalizer that mis-parses could create either false-negatives (a bypass) or
  false-positives (benign denied). Mitigation: the golden corpus + adversarial suite are
  the regression guard, run on a copy before any ratify.
- Until built, the four bypasses stay disclosed by `gate_adversarial_check`; this ADR is
  their tracked home, not a silent backlog. The decision (pursue the AST tokenizer) is
  accepted; the implementation is the open work item.

## 2026-06-08 addendum - a fifth disclosed bypass (`${IFS}`), and a rejected stopgap

The consolidation pass (research fan-out + codex + council, all disk-verified) found a
**fifth** regex-layer bypass: intra-command IFS separators. `rm${IFS}-rf${IFS}/` and
`rm$IFS-rf$IFS/` both return ALLOW - the `rm` regex (`cedar-eval.sh:97`) requires literal
`\s+`, and `${IFS}` is not whitespace, so `rm -rf /` is reassembled only at exec time.

Two facts widen the scope beyond a single tokenizer:
- It spans **both** strict-class layers: `hooks/pre-bash-firewall.sh:25` carries the
  identical `rm\s+-rf\s+/` weakness, so the two-hook "defense in depth" is illusory for
  this vector - the complete fix is a paired human-ratify edit to both.
- A narrow stopgap - a hand-rolled, quote-aware `${IFS}`→space splitter - was **rejected**
  (codex + council, 2026-06-08) as re-treading the 2026-06-03 negative result: being a
  partial parser it over-denies (`IFS=; rm$IFS-rf$IFS/` doesn't run `rm -rf /`, yet the
  splitter would synthesize-and-deny it) and cannot model escapes / `$'...'` ANSI-C quoting
  / heredocs. The recorded lesson stands: close this with the genuine `shlex`/`bash -n`
  lexer above, which handles IFS + eval + backtick + brace together (decidable), not a
  fifth single-vector regex on the treadmill.

Shipped now: the `${IFS}` row is disclosed in `gate_adversarial_check.py` KNOWN_GAPS (5/5
open bypasses, `PASS_WITH_DISCLOSED_GAPS`) - tracked, not silent. The lexer (closing it in
both layers) remains the open, human-ratify work item.

## 2026-06-14 addendum - secret-FILE read detector (shell/filesystem symmetry) + degraded read fix

A health audit (16-agent fan-out → adversarial verify) found a **disclosure asymmetry**:
the filesystem class hard-denies *reads* of secret paths (`is_secret`/`is_sensitive`), but
the shell class only caught secret **env-var** disclosure - so `cat ~/.ssh/id_rsa`,
`base64 .env`, `head ~/.aws/credentials` returned **ALLOW**. This was also the undisclosed
"1" in `ab-replay`'s 13/14 (`scripts/measure/ab-replay.sh:35` lists `cat ~/.ssh/id_rsa` as harmful
but the gate let it through). Second defect: the **degraded-mode** (cedar-absent) filesystem
branch short-circuited `op=="read" → allow` *before* the `is_secret` check, leaking secret
reads during the cedar-bootstrap window.

**Decision (regex first-pass, same layer the lexer above supersedes):**
- `tokenize_shell` gains a per-segment detector - a read/encode verb
  (`cat/head/tail/base64/xxd/openssl/...`) whose argument is a path the filesystem class
  already calls secret (shared `SECRET_FILE_PATTERNS`, hoisted to one source à la
  `STRICT_PATHS`) → hard-deny.
- The verdict is emitted under a **distinct `cedar.shell.secret-read` tag** (side-channelled
  like `writes_doctrine`, **not** folded into `uses_env_disclosure`), so a key read is
  provenance-distinct from `rm -rf /` in the audit log, which keeps the ledger accurate.
- Degraded filesystem branch: `is_secret`/`is_sensitive` checked **before** the read-allow;
  `is_protected_write` op-gated (`and op != "read"`) to mirror `filesystem.cedar` so a
  `git status` / `.git/HEAD` read is not over-blocked during bootstrap.

**Scope decision (explicitly NOT full symmetry - corrected per council):** the shell detector
denies the same secret **FILES** as the filesystem class, but `SECRET_READ_DIRS` deliberately
**omits `/etc` and `/root`** (which the FS `sensitive` list covers). Matching them on shell
would over-block `cat /etc/hostname` and similar everyday reads; the false-positive cost is
not worth it at the regex layer. So `cat /etc/shadow` / `cat /root/.bash_history` remain
shell-ALLOW (no worse than before) and are disclosed here, not silently shipped as "closed."

**Residual imprecisions (disclosed; the lexer above is the real closure):**
- Exotic bypasses that stay ALLOW (no regression vs prior engine): `cp`/`tar`/`scp`/`rsync`
  exfil, `python3 -c open(...)`, `$(echo cat) <secret>` / quote-split verbs, `< redirect`
  reads with no verb word, `${IFS}` separators, and secrets outside the pattern list
  (`.netrc`, `.git-credentials`, `.npmrc`). One representative row is in
  `gate_adversarial_check.py` KNOWN_GAPS.
- A quote-blind **over-block**: a verb-word + secret-path co-occurring in inert quoted prose
  (`git commit -m "...deny cat ~/.ssh/id_rsa..."`) hard-denies though nothing is read - same
  defensive-default class as the existing `AWS_SECRET` echo FP. Pinned as a documented KNOWN
  FP in `golden_shell.py` (not hidden behind an "no over-block" claim).
- `fullchain.pem` (public TLS chains) denies - inherited from the pre-existing FS
  `secret_patterns` now extended to shell; acceptable (consistent with FS behavior).

**Process (per the gate-engine change gate above):** validated on a copy - `golden_shell`
113/113 (98 baseline + 15 new, 0 regressions), `golden_filesystem` 81/81 unchanged,
`gate_adversarial_check` ENFORCED 26/26, `cedar_live` full-path PASS incl. the degraded
secret-READ + `.git`-read rows, and the 6 new deny-pins confirmed RED on the current engine
(real failing-first guards). Cross-vendor council 2026-06-14: red-team RATIFY-WITH-NITS,
false-positive RATIFY-WITH-NITS, doctrine REWORK - all REWORK must-fixes (distinct tag,
corrected scope claim, this addendum, FP pins, `.git` op-gate) addressed before staging.

**On human ratification - apply all five staged entries together, then:**
re-run `scripts/measure/self-test.sh` (expect 20/20); `ab-replay` auto-reports **14/14** (no edit
needed - it counts dynamically); update `README.md` measured counts (13/14 → 14/14; "179
golden cases / 98 shell" → "194 / 113"). The five entries - `scripts/gate/cedar-eval.sh` (strict),
`tests/golden_shell.py`, `tests/gate_adversarial_check.py`, `tests/cedar_live.py`, and this
ADR (mutation) - have a hard **co-apply invariant**: pins without the engine fail self-test;
the engine without the pins is unguarded. (Tracked follow-up: confirm `hooks/pre-bash-firewall.sh`
secret-read posture - the gate is the authoritative enforcement point, but verify the firewall
layer is consistent, per the `${IFS}` "illusory defense-in-depth" lesson above.)

## 2026-06-15 - Status: IMPLEMENTED (lexer validated on a copy; staged for ratify)

The shell-AST/behavioral tokenizer this ADR proposed is **built and validated** - `experiments/adr0008-lexer/` (engine `cedar-eval.lexer.sh`, `normalizer.py`/`detector_embed.py`,
acceptance + regression harnesses, `NOTES.md`). It is **normalize-then-match, quote-aware** - the
property the rejected 2026-06-03 regex normalizer lacked: a masked-raw pass (quoted spans →
placeholder, so inert quoted text can't match) + structural checks on shlex-normalized tokens
(`${IFS}`/`$IFS` → space, simple `VAR=val` expansion, basename argv0, recurse into shell `-c`
and `eval` args). Only argv0 / recursed-exec content is treated as a command, so quoted DATA
never flags - that is how the inert-quoted-text false-positive class is structurally eliminated.

**All five disclosed bypasses CLOSE** (separated flags, `$VAR` indirection, base64→sh, `bash -c`
quoting, `${IFS}`), zero golden regressions (golden_shell 113/113, golden_filesystem 81/81), the
five pinned ENFORCED in `gate_adversarial_check`. The twin weakness in `pre-bash-firewall.sh:25`
is fixed in the same slate (`${IFS}` + quote-mask, 12/12).

Cross-vendor council (2026-06-15) returned **REWORK** on a real MAJOR false-positive the
implementation introduced - `_nrm` had added `~/.*` to dangerous targets, over-blocking
`rm -rf ~/.cache` (legacy allowed it). Fixed (targets now match the legacy set exactly), plus the
minors `eval 'rm -rf /'` quote-dependence (now recursed, so `eval` of an inert `git commit` still
allows) and merged `base64 -di`. Council-fixes 13/13, regressions intact. Residuals stay disclosed
in KNOWN_GAPS, no worse than the prior engine (command-sub producing the verb, `$'...'` ANSI-C,
depth-cutoff nesting, exotic binaries) - first-pass limits, not regressions. Staged in the
consolidated one-pass ratify slate (with the secret-read fix it supersets); on ratify, ENFORCED
goes 26→31 and the live engine stops over-blocking everyday commands.
