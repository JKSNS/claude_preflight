---
name: codex-intake
description: Quarantine and triage external code, tools, snippets, datasets, or capabilities before they enter the tree - run the G0-G5 intake gates and emit a deterministic recommendation
trigger: /codex:intake
---

# /codex:intake

Treat every external artifact as hostile until proven otherwise. This skill drives the intake pipeline that gates the `Vendor-in commit` protocol in `methodology/PROTOCOLS.md` and the `UPSTREAM.md` ledger. It walks the six gates (G0 Intake, G1 Provenance, G2 Source / Supply-Chain, G3 Behavior Validation, G4 Integration Decision, G5 Doctrine + Policy) and produces a recommendation the human ratifies before anything lands.

The pipeline is automatable through G4. G5 is human-required: only a human decides whether the artifact is worth adopting and how the inherited methodology reshapes ours.

## Usage

```
/codex:intake <url-or-pitch>            # walk G0..G5 against a source URL or a written pitch
/codex:intake <url> --skip-sandbox      # G0..G2 + G4 only; G3 explicitly skipped with reason
/codex:intake <url> --resume <runid>    # continue a prior run from the last completed gate
```

There are no aliases. `<url-or-pitch>` is required.

## Default-deny fence

First-run is the strongest gate. The pipeline enforces:

- No secrets in the sandbox env (only declared, scoped variables).
- No ambient network - denied by default, opened only for the declared install/run commands.
- No write access outside `./tmp/quarantine/<TS>-<slug>/` and `.agent/intake/<TS>-<slug>/`.
- No shell escape beyond the install / run scripts the artifact itself declares.

If any of these fences cannot be enforced on the current host (missing sandbox runtime, no network namespacing), G3 must downgrade to `needs-human` rather than silently relax.

## Behavior

### Setup - once per invocation

1. Resolve `<TS>` as `date -u +%Y%m%dT%H%M%SZ`.
2. Resolve `<slug>` from the source: for a URL, the canonical repo basename; for a pitch, a kebab-case of the first eight words.
3. Create `.agent/intake/<TS>-<slug>/` for records and `./tmp/quarantine/<TS>-<slug>/` for any cloned source. Both paths are written into the intake record at G0.
4. Verify `command -v codex`. If missing, mark the run `degraded` in the intake record and continue; G0/G1/G2 still run on Ollama-only fallbacks. Skip codex-specific advisor steps in G3 and G4.

### G0 - Intake

No network. No install. No run. The point of G0 is to record what was asked and by whom before anything else happens.

1. Capture the raw `<url-or-pitch>` argument and the requesting human (from `git config user.email` or the user's stated identity).
2. If the argument parses as a URL, resolve canonical form (strip tracking params, follow redirects via head-only WebFetch; do not download content).
3. If the URL points at a known forge (GitHub, GitLab, codeberg, sourcehut), record the resolved repo and, if the URL specifies a ref or release, the commit hash.
4. Write `.agent/intake/<TS>-<slug>/intake-record.json`:

   ```json
   {
     "ts": "<TS>",
     "slug": "<slug>",
     "argument": "<raw input>",
     "kind": "url|pitch",
     "source_url": "<canonical URL or null>",
     "resolved_repo": "<owner/name or null>",
     "commit_hash": "<sha or null>",
     "requesting_human": "<email>",
     "quarantine_path": "./tmp/quarantine/<TS>-<slug>/",
     "record_path": ".agent/intake/<TS>-<slug>/",
     "degraded": false
   }
   ```

5. Print the record path and proceed to G1. Do not prompt the human at G0 - the gate is automatic.

### G1 - Provenance

Network is opened for read-only metadata fetches against the resolved source. No clone, no install.

1. WebFetch the source URL. Capture: project name, declared license, primary authors / maintainers, release history (last 10 releases or tags), signed-release indicators (Sigstore / cosign metadata, SLSA attestations, signed tags).
2. If the source is a forge URL, also fetch the repo's metadata page for star count, fork count, last-push timestamp, default branch, and open-issue count. These are signals, not gates.
3. Resolve the OpenSSF Scorecard score if accessible (`api.securityscorecards.dev`). Record the score and the date of the last scan. Missing scorecard is not a failure; record `null`.
4. Cross-reference the resolved package (when applicable - npm / PyPI / crates.io / Go modules) against vulnerability databases (OSV, GHSA). Record any open advisories with severity.
5. Write `.agent/intake/<TS>-<slug>/provenance.json` with all of the above and a human-readable `.agent/intake/<TS>-<slug>/provenance-summary.md`.
6. **Fail closed** if the source URL cannot be reached, returns 4xx/5xx, or the resolved repo is gone. Mark G1 as `FAIL` in the intake record and short-circuit to G4 with verdict `reject`. Do not proceed to G2.

### G2 - Source / Supply-Chain

Clone the source into `./tmp/quarantine/<TS>-<slug>/`. Never into the active workspace. The clone is shallow (`--depth 1` at the resolved commit) unless deep history is needed for a signed-tag walk.

1. Detect manifest files (`package.json`, `pyproject.toml`, `requirements*.txt`, `go.mod`, `Cargo.toml`, `Gemfile`, `composer.json`, etc.) and matching lockfiles. Record the dep graph and produce an SBOM (CycloneDX or SPDX) under `.agent/intake/<TS>-<slug>/sbom.json`.
2. Diff the lockfile against the manifest - flag any dep present in the lockfile but unjustified by the manifest tree (transitive surprises, pinned shadows of public packages - typosquat surface).
3. Scan for suspicious strings: hard-coded URLs, base64 blobs over a threshold, `eval` / `exec` / `Function(` constructs in JS, `os.system` / `subprocess` with shell=True in Python, postinstall hooks in `package.json`, `setup.py` install hooks, `Makefile` targets that fetch over the network. Record findings in `.agent/intake/<TS>-<slug>/source-audit.md`.
4. Detect install scripts (`postinstall`, `preinstall`, `postpackage`, `setup.py` arbitrary code, `build.rs`) and explicitly enumerate them. The list of declared install / run commands is what G3 is allowed to execute - nothing more.
5. Detect network needs: which hosts the install or run paths are expected to reach. Pre-declare them so G3's network policy is a finite allowlist, not "open and hope."
6. Compute initial risk flags: pkg age < 30 days, single-maintainer with low commit count, no signed releases, scorecard < 5.0, any open critical advisory, presence of postinstall script.
7. Note the OpenSSF Scorecard subscores (Maintained, Code-Review, CII-Best-Practices, Dangerous-Workflow, Token-Permissions) when available. These feed G4.
8. **Refuse pre-compiled binaries.** If the source ships executables (no source for the binary) and the intake intends to vendor them, halt with the message in Refusals. Source-only artifacts proceed.

### G3 - Behavior Validation

Only runs if the source has executable code AND `--skip-sandbox` was not passed.

1. If the artifact is documentation, schema, dataset, or otherwise non-executable, skip G3 with an explicit reason recorded in `.agent/intake/<TS>-<slug>/sandbox-transcript.log` (header line: `SKIPPED: <reason>`).
2. Otherwise, execute the declared install commands in a sandbox bound to the quarantine path:

   - No env passthrough beyond the minimal set the artifact declares.
   - Network restricted to the hosts G2 enumerated.
   - Filesystem write restricted to the quarantine path.
   - Wall-clock cap; record the cap and the actual duration.

3. Run the declared smoke command (`npm test`, `pytest -q`, `cargo test`, or whatever the artifact's README documents as the verification step). Capture stdout / stderr verbatim.
4. Diff the post-run filesystem against the pre-run snapshot. Any write outside the quarantine path is a `FAIL` for G3.
5. Capture network attempts that hit the deny list - those are signal even if the install nominally succeeded.
6. Write `.agent/intake/<TS>-<slug>/sandbox-transcript.log` with a structured header (commands run, env, network policy, write policy) and the raw transcript below.
7. Verdict for G3: `PASS` (all declared commands ran clean, no policy violations), `FAIL` (policy violation or non-zero exit on a declared command), or `UNCOVERED` (commands ran but the artifact exposes behavior the smoke test did not exercise).

### G4 - Integration Decision

Deterministic. The recommendation is a function of the prior gates' outcomes - no agent judgment at this step. The function:

| Condition                                                                 | Recommendation         |
|---------------------------------------------------------------------------|------------------------|
| G1 `FAIL` or G2 `FAIL`                                                    | `reject`               |
| G3 `FAIL`                                                                 | `reject`               |
| G3 `UNCOVERED`                                                            | `needs-human`          |
| All green AND footprint small (< 10 deps, < 2k LOC, no install hooks)     | `candidate-allowlist`  |
| All green AND footprint large (>= 10 deps OR >= 2k LOC OR install hooks)  | `sandbox-eval`         |

Footprint thresholds are recorded in the intake record so they can be tuned per project. Write the verdict and the rationale (which row of the table fired) to `.agent/intake/<TS>-<slug>/decision.json` and print it inline.

### G5 - Doctrine + Policy

Only runs if G4 returned `candidate-allowlist` or `sandbox-eval`. `reject` and `needs-human` short-circuit here - `reject` ends the run, `needs-human` prints the open questions and waits.

1. Draft the `UPSTREAM.md` entry inline using the five-question METHODOLOGY schema from `governance/templates/UPSTREAM.md`. Invoke the helper:

   ```bash
   ./scripts/governance/upstream-entry-from-intake.sh .agent/intake/<TS>-<slug>/
   ```

   The helper reads `intake-record.json` + `provenance.json` + `decision.json` and emits a draft entry to stdout with the audit-trail row pre-filled (source URL, pinned commit, license, intake decision, links to the per-gate output files in the run directory) and the five METHODOLOGY answers as `<fill in>` placeholders for the human. Output stays in chat; nothing is appended to `UPSTREAM.md` until step 3.
2. Print the draft in chat and ask:

   ```
   G5 draft above. Fill the five METHODOLOGY questions inline, then reply
   "confirm" to append to UPSTREAM.md, or "abort" to stop without writing.
   ```

3. On `confirm`: touch `.agent/.gate-approve` (this is an additive write to a doc the human just signed off on), append the completed entry to `UPSTREAM.md` under today's day header (newest at top within the day), and write the audit-trail block referencing the run directory.
4. After the entry lands, propose the follow-on patch as a single inline diff for human review:

   - `governance/policy/cedar/allowlist.cedar` (or equivalent) - add the package / source to the project's allowlist with the pinned commit hash.
   - `methodology/PRINCIPLES.md`, `methodology/PROTOCOLS.md`, or `methodology/decisions/` - whichever doc the intake's question-5 answer indicated would change.

   Do not apply the doctrine patch until the human accepts it. The `UPSTREAM.md` entry is the commitment; the doctrine update is the consequence.

## Outputs

Every run writes:

- `.agent/intake/<TS>-<slug>/intake-record.json` - G0
- `.agent/intake/<TS>-<slug>/provenance.json` and `provenance-summary.md` - G1
- `.agent/intake/<TS>-<slug>/sbom.json` and `source-audit.md` - G2
- `.agent/intake/<TS>-<slug>/sandbox-transcript.log` - G3 (or `SKIPPED:` header)
- `.agent/intake/<TS>-<slug>/decision.json` - G4
- `./tmp/quarantine/<TS>-<slug>/` - the cloned source; never moved into the active tree by this skill
- An appended block in `UPSTREAM.md` - G5, only on human confirm

## Refusals

- **No URL or pitch.** If invoked with no argument, print:

  ```
  /codex:intake requires a source URL or a written pitch.
  Usage: /codex:intake <url-or-pitch>
  ```

- **Local file path mistake.** If `<url-or-pitch>` resolves to an existing local path, print:

  ```
  <path> looks like a local file, not an upstream source. /codex:intake
  is for external artifacts. For local-vendor decisions and in-tree
  governance edits, use /preflight govern.
  ```

  Do not start the pipeline.

- **Pre-compiled binary at G2.** If G2 detects shipped executables without source, halt with:

  ```
  Source ships pre-compiled binaries (<list>). /codex:intake refuses
  binary intake at G2. Binary intake requires a Binary justification
  heading per UPSTREAM.md, signed off by the project owner. Open the
  exception ticket separately; do not bypass G2.
  ```

- **No methodology/ tree in the project.** If the project has no `methodology/` directory, the G5 doctrine update has nowhere to land. Print:

  ```
  No methodology/ tree present in this project. /codex:intake's G5 step
  cannot land doctrine updates. Run /preflight govern first to scaffold
  methodology/, then re-run /codex:intake.
  ```

  And exit before G0.

- **Codex CLI missing.** If `command -v codex` fails, mark the run `degraded` in the intake record and continue with G0/G1/G2 on Ollama-only fallbacks. Skip codex-specific advisor steps in G3 and G4. Print:

  ```
  codex CLI not found at $PATH. /codex:intake is degraded - running
  G0/G1/G2 only. G3 sandbox transcript and G4 advisor checks are
  skipped. Install codex: npm i -g codex-cli
  ```

  Do not silently fall through to a green verdict.

- **G3 sandbox unavailable.** If the host cannot enforce the default-deny fence (no namespacing, no temp isolation), G3 downgrades to `needs-human` rather than running unsandboxed. Record the missing capability in `sandbox-transcript.log`.

## Examples

```
/codex:intake https://github.com/sindresorhus/p-limit
  -> G0 record: .agent/intake/20260515T084455Z-p-limit/
  -> G1 PASS: MIT, 47 releases, signed tags, scorecard 7.8, no open advisories
  -> G2 PASS: 0 deps, 412 LOC, no install hooks, no suspicious strings
  -> G3 PASS: npm test ran clean in 4.1s, no fence violations
  -> G4 verdict: candidate-allowlist (small footprint, all green)
  -> G5 draft below - fill the five METHODOLOGY questions inline:
     [draft printed]
```

```
/codex:intake https://gitlab.example.com/abandoned/thing
  -> G0 record: .agent/intake/20260515T085011Z-thing/
  -> G1 FAIL: source URL returned 404; repo appears removed
  -> G4 verdict: reject (G1 FAIL short-circuits to reject)
  -> run halted before G2; nothing cloned
```

```
/codex:intake https://github.com/some-vendor/cli-with-binaries
  -> G0 record: .agent/intake/20260515T085530Z-cli-with-binaries/
  -> G1 PASS
  -> G2 HALT: source ships pre-compiled binaries (./bin/agent-linux-amd64,
     ./bin/agent-darwin-arm64). /codex:intake refuses binary intake at G2.
     Binary intake requires a Binary justification heading per UPSTREAM.md,
     signed off by the project owner. Open the exception ticket separately;
     do not bypass G2.
```

```
/codex:intake ./vendor/local-thing
  -> ./vendor/local-thing looks like a local file, not an upstream source.
     /codex:intake is for external artifacts. For local-vendor decisions
     and in-tree governance edits, use /preflight govern.
```

```
/codex:intake https://example.org/methodology/red-team-checklist.md
  -> G0 record: .agent/intake/20260515T090218Z-red-team-checklist/
  -> G1 PASS: CC-BY-4.0, single-author doc, no advisories applicable
  -> G2 PASS: doc-only, no manifest, no install scripts, no executable code
  -> G3 SKIPPED: artifact is documentation; no executable surface to validate
  -> G4 verdict: candidate-allowlist (small footprint, all green)
  -> G5 draft below - note that question 2 (sequence) and question 3
     (triggers) are doctrine claims here, not code behavior; answer
     accordingly:
     [draft printed]
```
