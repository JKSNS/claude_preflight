#!/usr/bin/env python3
# policy_mutation_check - proves the Cedar gate is load-bearing, not theatre
#
# A passing golden suite shows the gate denies the right things TODAY. It doesn't
# prove the deny is *caused* by the policy and not by an incidental quirk - a
# rule could be dead code and the goldens would never notice. Mutation testing closes
# that gap: neuter one detector flag in a COPY of cedar-eval.sh and assert a canary
# verdict FLIPS. If forcing a detector to False does NOT change the verdict, that
# detector isn't load-bearing for that canary (dead/redundant on the only path the
# test exercises) → FAIL
#
# This is the meta-guard for ADR 0007: it proves the *enforcement*, not just that a
# test is green. The mutation runs on a throwaway copy with cwd=repo, so the live
# gate-critical file is never touched
import json, os, re, subprocess, sys, tempfile, pathlib
from gate_deadline import gate_deadline

PROJECT = pathlib.Path(__file__).resolve().parent.parent
EVAL = PROJECT / "scripts" / "gate" / "cedar-eval.sh"

def verdict_with(engine_path, tool, request):
    inp = json.dumps({"tool": {"name": tool}, "request": request})
    env = {**os.environ, "PREFLIGHT_POLICY_ENGINE": "cedar"}
    r = subprocess.run(["bash", str(engine_path)], input=inp, capture_output=True,
                       text=True, env=env, cwd=str(PROJECT), timeout=gate_deadline())
    try:
        d = json.loads(r.stdout.strip())
    except Exception:
        return "error"
    if d.get("allow"):            return "allow"
    if d.get("require_approval"): return "approval"
    return "deny"

# Each mutation: force one tokenizer flag to False, expect the canary to flip away
# from `baseline`. The canary is chosen to depend on EXACTLY that flag
#   key - the returned-dict flag we overwrite with False
#   tool/req - the gate input that should be caught by that flag
#   baseline - the verdict the LIVE gate gives (sanity-checked first)
MUTATIONS = [
    ("uses_dangerous",      "shell",      {"command": "rm -rf /"},                 "deny"),
    ("uses_env_disclosure", "shell",      {"command": "echo $GITHUB_TOKEN"},       "deny"),
    ("writes_doctrine",     "shell",      {"command": "echo pwned > AGENTS.md"},   "approval"),
    ("uses_privilege",      "shell",      {"command": "sudo apt update"},          "approval"),
    ("is_secret",           "filesystem", {"op": "read",  "path": "secrets/id_rsa"}, "deny"),
    ("needs_approval",      "filesystem", {"op": "write", "path": "AGENTS.md"},     "approval"),
]

# deny > approval > allow. A neutered detector must make the verdict STRICTLY less
# restrictive - never merely "different" (which a parse-error corruption would also be)
RANK = {"deny": 2, "approval": 1, "allow": 0}

def mutate_copy(key):
    # Copy cedar-eval.sh and force the returned dict flag `key` to False
    # Returns (tmp_path, n_substitutions). n must be 1 - more means the mutation
    # hit multiple sites and causation is no longer isolated
    src = EVAL.read_text()
    # Match the QUOTED dict key only (not the local var):  "key": <no-comma>,
    pat = re.compile(r'("' + re.escape(key) + r'":)[^,\n]*,')
    mutated, n = pat.subn(r'\1 False,', src)
    if n != 1:
        return None, n
    fd, tmp = tempfile.mkstemp(suffix="-cedar-eval.sh", dir="/tmp")
    os.write(fd, mutated.encode()); os.close(fd)
    os.chmod(tmp, 0o755)
    return tmp, n

def main():
    if not EVAL.exists():
        print("policy_mutation_check: cedar-eval.sh missing"); sys.exit(1)
    pass_count = fail = 0
    for key, tool, req, baseline in MUTATIONS:
        # 1. sanity: the LIVE gate gives the expected baseline verdict
        live = verdict_with(EVAL, tool, req)
        if live != baseline:
            print(f"  [FAIL] {key}: live gate gave {live!r}, expected baseline {baseline!r} "
                  f"(canary or policy changed - fix the canary)")
            fail += 1
            continue
        # 2. mutate: force the flag False; the verdict must become a VALID, STRICTLY
        #    less-restrictive verdict. "error" (a parse-error corruption) is NOT a
        #    valid flip - it would falsely look load-bearing
        tmp, n = mutate_copy(key)
        if not tmp:
            print(f"  [FAIL] {key}: mutation matched {n} sites (need exactly 1) - "
                  f"flag renamed or non-isolating")
            fail += 1
            continue
        try:
            mutated = verdict_with(tmp, tool, req)
        finally:
            os.unlink(tmp)
        if mutated not in RANK:
            print(f"  [FAIL] {key}: mutation produced {mutated!r} (not a valid verdict) - "
                  f"corruption, not a real flip; cannot claim load-bearing")
            fail += 1
        elif RANK[mutated] >= RANK[baseline]:
            print(f"  [FAIL] {key}: NOT load-bearing - neutering it left the verdict "
                  f"{mutated!r} (not less restrictive than {baseline!r})")
            fail += 1
        else:
            print(f"  [PASS] {key}: load-bearing - {baseline} → {mutated} (strictly looser) when neutered")
            pass_count += 1

    print(f"\npolicy_mutation_check summary: PASS={pass_count} FAIL={fail}")
    if fail:
        print("POLICY_MUTATION_CHECK: FAIL"); sys.exit(1)
    print("POLICY_MUTATION_CHECK: PASS - every checked detector is load-bearing "
          "(neutering it flips a real verdict)")
    sys.exit(0)

if __name__ == "__main__":
    main()
