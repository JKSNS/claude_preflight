#!/usr/bin/env python3
# ollama_keepalive_audit.py - assert every Ollama inference call passes keep_alive
#
# Catches the failure mode discovered 2026-05-17: scripts hit /api/generate or
# /api/chat without keep_alive=0, leaving ~45GB VRAM resident for the default
# 5-min keepalive after EVERY call. A daemon that calls every 5 min keeps the
# model effectively pinned 24/7
#
# This test walks every script that mentions /api/generate or /api/chat and
# asserts that keep_alive appears within ±50 lines of the API call site
# A heuristic, not a parser, but tight enough to catch the common bug shape
#
# Exit 0 if all green. 1 if any violation
import pathlib
import re
import sys

PROJECT = pathlib.Path(__file__).resolve().parent.parent
SEARCH_DIRS = ["scripts", "hooks", "skills"]
ALLOWED_NO_KEEPALIVE = {
    # Documentation files where /api/generate may appear as an EXAMPLE in
    # prose (not an actual call). Add filename here with a justification
    "skills/graphify/SKILL.md": "documentation; example payload in prose, not executed",
    "scripts/graph/ollama-restart.sh": "this IS the restart script; its own defensive /api/generate would loop if it fired itself",
    "scripts/measure/self-test.sh":      "documentation comment naming the audit; no actual call",
    "tests/ollama_keepalive_audit.py": "test file itself contains the pattern as a regex",
}

CALL_PATTERN = re.compile(r"/api/(generate|chat)\b")
KEEPALIVE_PATTERN = re.compile(r"\bkeep_alive\b")
# Every inference call must ALSO fire ollama-restart.sh after the call, because
# keep_alive=0 is acknowledged but doesn't physically evict on some Ollama versions
RESTART_PATTERN = re.compile(r"ollama-restart\.sh")

violations = []
checked = 0

for d in SEARCH_DIRS:
    base = PROJECT / d
    if not base.is_dir():
        continue
    for f in base.rglob("*"):
        if not f.is_file():
            continue
        if f.suffix not in (".sh", ".py", ".md"):
            continue
        try:
            text = f.read_text(errors="replace")
        except Exception:
            continue
        if not CALL_PATTERN.search(text):
            continue
        rel = str(f.relative_to(PROJECT))
        if rel in ALLOWED_NO_KEEPALIVE:
            print(f"  [SKIP] {rel} - {ALLOWED_NO_KEEPALIVE[rel]}")
            continue
        checked += 1
        lines = text.splitlines()
        # For each call site, check ±50 lines for keep_alive AND ollama-restart.sh
        # Skip comment-only lines (header docstring or #-comment), since those are
        # documentation, not real calls
        def is_comment_only(line):
            s = line.strip()
            return s.startswith("#") or s.startswith("//") or s.startswith("/*") or s.startswith("*")
        ok = True
        for i, line in enumerate(lines):
            if not CALL_PATTERN.search(line):
                continue
            if is_comment_only(line):
                continue
            window_start = max(0, i - 50)
            window_end = min(len(lines), i + 50)
            window = "\n".join(lines[window_start:window_end])
            if not KEEPALIVE_PATTERN.search(window):
                violations.append((rel, i + 1, "keep_alive", line.strip()))
                ok = False
            if not RESTART_PATTERN.search(window):
                violations.append((rel, i + 1, "ollama-restart trigger", line.strip()))
                ok = False
        if ok:
            print(f"  [PASS] {rel}")
        else:
            print(f"  [FAIL] {rel}")

print()
if violations:
    print(f"OLLAMA AUDIT: {len(violations)} violation(s) across {checked} files")
    for f, ln, what, src in violations:
        print(f"  {f}:{ln} - missing {what} within ±50 lines")
        print(f"    {src[:100]}")
    print()
    print("Required for every /api/generate or /api/chat call:")
    print("  1. `keep_alive: 0` in request body (unload-on-call-finish hint)")
    print("  2. After the call, fire `bash scripts/graph/ollama-restart.sh &` - ")
    print("     keep_alive=0 is acknowledged by Ollama but doesn't physically")
    print("     evict on some versions; the restart trigger is the backstop.")
    sys.exit(1)
else:
    print(f"OLLAMA AUDIT: {checked}/{checked} call sites compliant (keep_alive + restart trigger both present)")
    sys.exit(0)
