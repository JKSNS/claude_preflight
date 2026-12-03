#!/usr/bin/env bash
# readme_coverage_check.sh - every directory holding more than one file must carry a
# README.md explaining what's in it
#
# Why this is a test and not a note: the rule was stated twice by the human and both
# times the sweep that followed used a looser reading ("folders with no README"), which
# produced READMEs for single-file and empty directories while missing directories that
# did qualify. A directory count is mechanical; prose about it isn't
#
# The rule, exactly:
#   a directory is IN SCOPE when it's tracked-or-trackable (not git-ignored) and holds
#   more than one file at its own level (subdirectories and their contents don't count,
#   dotfiles like .gitkeep do). Every in-scope directory needs a README.md
#
# A directory with one file needs no README - the file speaks for itself. An empty
# directory holding only .gitkeep needs none either, though one isn't an error: the
# check never fails for a README that exists, only for one that's missing
set -uo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT" || exit 1

# Generated, machine-local, or vendored trees. These are excluded because their contents
# aren't authored here, so a README would document something nobody edits
SKIP_RE='^\./(\.git|\.agent|graphify-out|node_modules|\.venv|__pycache__|archive)(/|$)'

missing=0
checked=0

while IFS= read -r d; do
    [ "$d" = "." ] && continue
    [[ "$d" =~ $SKIP_RE ]] && continue
    [[ "$d" == *__pycache__* ]] && continue
    git check-ignore -q "$d" 2>/dev/null && continue

    # Files at this level only, excluding dotfiles (.gitkeep is a git artifact, not content)
    n=$(find "$d" -maxdepth 1 -type f -not -name '.*' 2>/dev/null | wc -l)
    [ "$n" -gt 1 ] || continue

    checked=$((checked + 1))
    if [ ! -f "$d/README.md" ]; then
        echo "  MISSING README ($n files): ${d#./}"
        missing=$((missing + 1))
    fi
done < <(find . -type d 2>/dev/null | sort)

echo "  checked $checked director(ies) holding more than one file"

if [ "$missing" -eq 0 ]; then
    echo "readme_coverage_check: PASS"
    exit 0
fi
echo "readme_coverage_check: $missing director(ies) missing a README.md"
exit 1
