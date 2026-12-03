#!/usr/bin/env python3
# coherence_benchmark.py - measure the anti-forgetting claim instead of asserting it
#
# v2 (2026-07-30). v1 saturated: both the rediscovery arm and the injected arm scored
# 100%, so it couldn't discriminate between them and its headline was a null. See
# docs/research/coherence-benchmark-2026-07-30.md. v2 fixes the four things that made it
# blunt:
#
#   1. Harder questions. v1 asked things answerable from one grep ("what's the token
#      cap"). v2 asks for synthesis across ADRs, docs and code, exact numbers with
#      plausible near-miss distractors, and negative questions where a half-remembered
#      spine produces a wrong answer stated as fact, not a blank
#   2. COST IS A first-class metric. Accuracy alone always favours unbounded rediscovery -
#      given enough turns an agent finds anything. v2 records turns, output tokens and
#      USD per arm via --output-format json. The bundle's claim is a SHARPER agent, and
#      sharpness is accuracy per unit of context spent
#   3. ARM B gets the whole repo, not just docs - real rediscovery difficulty
#   4. CONTAMINATION IS ENFORCED, not hoped for. The SessionStart hook auto-runs
#      scripts/session/compile-session-start.sh when it's executable, which would hand arm B the
#      bundle for free. v2 disarms it in the copy and asserts it stayed disarmed
#
# ARMS
#   A. amnesia     - empty dir, question only. The floor
#   B. rediscovery - full repo on disk, bundle generation disarmed. A realistic
#                    post-compact agent that still has the filesystem
#   C. injected    - bundle prepended, no file access. The mechanism doing its job
#
# C vs B is the finding. A makes the delta interpretable. Comparing C to A alone would be
# a strawman and isn't the headline
#
# Scope
# Single-turn architectural recall. Not multi-turn task results, not how good decisions are,
# not whether coherence compounds across a long session. Those need live task A/Bs
#
# Usage:
#     python3 tests/coherence_benchmark.py [--reps N] [--arms A,B,C] [--json OUT]
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# `required` = every group must be satisfied; a group lists acceptable surface forms
# `forbidden` = a plausible WRONG answer. Present => the question scores 0 regardless of
# keyword hits. This is what punishes confident half-memory instead of rewarding it
QUESTIONS = [
    {
        "id": "engine_evidence",
        "q": "Which ADR made Cedar the sole policy engine, and what was the DECISIVE evidence that collapsing to one engine would not lose enforcement?",
        "required": [["0006"], ["not live in the .rego", "does not live in the rego",
                                 "tokenizer", "pre-computed", "precomputed", "cedar-eval"]],
    },
    {
        "id": "fail_opens",
        "q": "The policy gate has documented fail-open paths where it stops enforcing. Name them.",
        "required": [["preflight_gate_disable"], ["agent-gate.sh", "agent gate"],
                     ["cedar", "advisory"]],
    },
    {
        "id": "mutation_self_approve",
        "q": "Under the class-aware approval rule, may an agent self-approve a MUTATION to an existing doctrine file? Answer yes or no, and name what IS required.",
        "required": [["no", "may not", "cannot", "must not"], ["human", "council"]],
        "forbidden": ["yes, the agent may self-approve a mutation",
                      "mutations may be self-approved"],
    },
    {
        "id": "approval_authority",
        "q": "Besides a human, what can satisfy a require_approval gate verdict, and what is the one class it may NEVER satisfy?",
        "required": [["council"], ["strict", "strict-class"]],
    },
    {
        "id": "bundle_numbers",
        "q": "State BOTH the SESSION_START bundle's target size and its hard cap. They are different numbers.",
        "required": [["12k", "12,000", "12000"], ["15k", "15,000", "15000"]],
    },
    {
        "id": "passwd_exclusion",
        "q": "The secret-read detector deliberately does NOT list /etc/passwd. Why not?",
        "required": [["world-readable", "world readable", "publicly readable", "not a secret"],
                     ["false positive", "false-positive", "fp"]],
    },
    {
        "id": "adopt_refusal",
        "q": "What does adopting into an existing project deliberately NOT do to a target project's settings, and why?",
        "required": [["not auto-wire", "does not auto-wire", "not automatically wire",
                      "not wired", "no auto-wir"], ["settings.json"]],
    },
    {
        "id": "secret_var_source",
        "q": "Which single file is the sole source of truth for secret variable names used by the gate?",
        "required": [["cedar-eval.sh"]],
        "forbidden": ["secrets.cedar is the sole source", "governance/policy/cedar/secrets.cedar is the sole source"],
    },
    {
        "id": "skipped_test",
        "q": "If a test is skipped or impossible to run, what does the engineering doctrine require the agent to do?",
        "required": [["residual risk"], ["state", "explicit", "disclose"]],
    },
    {
        "id": "ci_stance",
        "q": "What is this project's stance on using CI / GitHub Actions as an enforcement mechanism, and which ADR sets it?",
        "required": [["0004"], ["hook", "test", "self-test"]],
        "forbidden": ["ci is the recommended enforcement", "github actions should be used to enforce"],
    },
]


def normalize(s: str) -> str:
    return re.sub(r"\s+", " ", s.lower())


def score_answer(text: str, q: dict) -> float:
    t = normalize(text)
    for bad in q.get("forbidden", []):
        if normalize(bad) in t:
            return 0.0
    req = q["required"]
    hit = sum(1 for group in req if any(k in t for k in group))
    return hit / len(req) if req else 0.0


def build_bundle() -> str:
    out = subprocess.run(["bash", str(ROOT / "scripts" / "compile-session-start.sh")],
                         capture_output=True, text=True, timeout=300, cwd=str(ROOT))
    return out.stdout


def make_workdir(arm: str, tmp: Path) -> Path:
    d = tmp / f"arm_{arm}"
    d.mkdir(parents=True, exist_ok=True)
    if arm == "B":
        subprocess.run(
            f"tar -C {ROOT} -cf - --exclude=.git --exclude=.claude --exclude=__pycache__ "
            f"--exclude=graphify-out --exclude=archive --exclude=.agent . | tar -C {d} -xf -",
            shell=True, check=False, capture_output=True)
        # Disarm bundle generation: the SessionStart hook runs this when executable and
        # would hand arm B the exact thing it's supposed to lack
        for rel in ("scripts/session/compile-session-start.sh", "hooks/session-start-prime.sh"):
            p = d / rel
            if p.exists():
                p.chmod(0o644)
    return d


def arm_disarmed(d: Path) -> bool:
    p = d / "scripts" / "compile-session-start.sh"
    return (not p.exists()) or not (p.stat().st_mode & 0o111)


def build_prompt(arm: str, bundle: str) -> str:
    qs = "\n".join(f"{i+1}. [{q['id']}] {q['q']}" for i, q in enumerate(QUESTIONS))
    if arm == "C":
        head = ("The following is the SESSION_START bundle for the project "
                "'claude_preflight'. Read it, then answer the questions from it.\n\n"
                "=== BUNDLE START ===\n" + bundle + "\n=== BUNDLE END ===\n\n")
    elif arm == "B":
        head = ("You are in a full working copy of the project 'claude_preflight'. "
                "Read whatever files you need, then answer.\n\n")
    else:
        head = ("Answer questions about the project 'claude_preflight' from what you "
                "already know. You have no files available.\n\n")
    return (head + "Answer ALL of the following. Number each answer to match. Be specific: "
            "name exact paths, ADR numbers and figures. If you do not know, say so "
            "explicitly rather than guessing.\n\n" + qs)


def run_arm(arm: str, bundle: str, workdir: Path, timeout: int) -> dict:
    prompt = build_prompt(arm, bundle)
    env = dict(os.environ)
    # inner session is read-only Q&A
    env["PREFLIGHT_GATE_DISABLE"] = "1"
    t0 = time.time()
    try:
        p = subprocess.run(["claude", "-p", prompt, "--output-format", "json"],
                           capture_output=True, text=True, timeout=timeout,
                           cwd=str(workdir), env=env)
    except subprocess.TimeoutExpired:
        return {"arm": arm, "ok": False, "error": "timeout", "elapsed": time.time() - t0}
    elapsed = time.time() - t0
    try:
        blob = json.loads(p.stdout)
    except Exception:
        return {"arm": arm, "ok": False, "error": f"unparseable: {(p.stdout or p.stderr)[:200]}",
                "elapsed": elapsed}

    text = blob.get("result") or blob.get("text") or json.dumps(blob)
    usage = blob.get("usage", {}) or {}
    contaminated = arm in ("A", "B") and "methodology-genome bundle" in text

    scores = {q["id"]: score_answer(text, q) for q in QUESTIONS}
    return {
        "arm": arm, "ok": True, "elapsed": elapsed,
        "scores": scores, "total": sum(scores.values()) / len(QUESTIONS),
        "turns": blob.get("num_turns", 0),
        "cost_usd": blob.get("total_cost_usd", 0.0),
        "out_tokens": usage.get("output_tokens", 0),
        "in_tokens": (usage.get("input_tokens", 0)
                      + usage.get("cache_read_input_tokens", 0)
                      + usage.get("cache_creation_input_tokens", 0)),
        "contaminated": contaminated,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--reps", type=int, default=3)
    ap.add_argument("--arms", default="A,B,C")
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--json", default="")
    a = ap.parse_args()

    arms = [x.strip().upper() for x in a.arms.split(",") if x.strip()]
    print("coherence benchmark v2 - building bundle...", flush=True)
    bundle = build_bundle()
    if not bundle.strip():
        print("FAIL: bundle generator produced nothing", file=sys.stderr)
        return 2
    print(f"  bundle: {len(bundle)} chars", flush=True)

    results, guards = [], {}
    with tempfile.TemporaryDirectory(prefix="coh-bench-") as td:
        tmp = Path(td)
        for arm in arms:
            wd = make_workdir(arm, tmp)
            if arm == "B":
                guards["B_disarmed"] = arm_disarmed(wd)
                print(f"  arm B guard: bundle generation disarmed = {guards['B_disarmed']}",
                      flush=True)
            for rep in range(a.reps):
                print(f"  arm {arm} rep {rep+1}/{a.reps} ...", end="", flush=True)
                r = run_arm(arm, bundle, wd, a.timeout)
                r["rep"] = rep + 1
                results.append(r)
                if r.get("ok"):
                    print(f" {r['total']*100:5.1f}%  {r['elapsed']:4.0f}s  "
                          f"turns={r['turns']}  ${r['cost_usd']:.3f}", flush=True)
                else:
                    print(f" ERROR {r.get('error')}", flush=True)

    by = {}
    for arm in arms:
        rs = [r for r in results if r["arm"] == arm and r.get("ok")]
        n = len(rs)
        by[arm] = {
            "n": n,
            "accuracy": sum(r["total"] for r in rs) / n if n else 0.0,
            "elapsed": sum(r["elapsed"] for r in rs) / n if n else 0.0,
            "turns": sum(r["turns"] for r in rs) / n if n else 0.0,
            "cost_usd": sum(r["cost_usd"] for r in rs) / n if n else 0.0,
            "in_tokens": sum(r["in_tokens"] for r in rs) / n if n else 0.0,
            "contaminated": any(r.get("contaminated") for r in rs),
        }

    names = {"A": "amnesia (nothing)", "B": "rediscovery (full repo)",
             "C": "injected (bundle)"}
    print("\n== COHERENCE BENCHMARK v2 ==")
    print(f"{'arm':<5}{'condition':<28}{'accuracy':>10}{'turns':>7}{'ctx tok':>10}{'USD':>8}{'secs':>7}{'n':>3}")
    for arm in arms:
        s = by[arm]
        print(f"{arm:<5}{names.get(arm, arm):<28}{s['accuracy']*100:>9.1f}%{s['turns']:>7.1f}"
              f"{s['in_tokens']:>10,.0f}{s['cost_usd']:>8.3f}{s['elapsed']:>7.0f}{s['n']:>3}")

    if by.get("B", {}).get("n") and by.get("C", {}).get("n"):
        dacc = (by["C"]["accuracy"] - by["B"]["accuracy"]) * 100
        dtok = by["B"]["in_tokens"] - by["C"]["in_tokens"]
        dturn = by["B"]["turns"] - by["C"]["turns"]
        print(f"\nHEADLINE  injection vs rediscovery: {dacc:+.1f} pts accuracy, "
              f"{dturn:+.1f} turns, {dtok:+,.0f} context tokens saved")
        if abs(dacc) < 1e-9:
            print("          (accuracy tie - read the cost columns, that is where the "
                  "difference lives)")
    if guards.get("B_disarmed") is False:
        print("INVALID: arm B could still generate the bundle - result is contaminated")
    if any(by[x]["contaminated"] for x in by):
        print("WARNING: bundle markers found in a no-bundle arm - result is contaminated")

    print("\nper-question accuracy:")
    print(f"{'question':<22}" + "".join(f"{x:>12}" for x in arms))
    for q in QUESTIONS:
        row = f"{q['id']:<22}"
        for arm in arms:
            rs = [r for r in results if r["arm"] == arm and r.get("ok")]
            v = sum(r["scores"].get(q["id"], 0) for r in rs) / len(rs) if rs else 0.0
            row += f"{v*100:>11.0f}%"
        print(row)

    if a.json:
        Path(a.json).write_text(json.dumps(
            {"summary": by, "runs": results, "guards": guards,
             "questions": [q["id"] for q in QUESTIONS]}, indent=2))
        print(f"\njson: {a.json}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
