#!/usr/bin/env bash
# no-weakened-tests.sh — fail if the diff weakens the test suite.
#
# The single most common way a weak model "passes" a test gate is to stop the
# test from running. This gate makes that a hard failure, so the loop cannot
# take the cheap way out.
#
# It counts skip/ignore markers across the tree and compares to a baseline, the
# same ratchet idea as lint-ratchet.sh, plus a hard check that no test file was
# deleted.
#
# Usage:
#   no-weakened-tests.sh --baseline .skips-baseline [--init]
#   no-weakened-tests.sh --baseline .skips-baseline --paths "tests/ src/"
set -uo pipefail
BASE=""; INIT=0; PATHS="."
while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) BASE="$2"; shift 2;;
    --paths) PATHS="$2"; shift 2;;
    --init) INIT=1; shift;;
    *) echo "unknown option: $1" >&2; exit 2;;
  esac
done
[ -n "$BASE" ] || { echo "usage: no-weakened-tests.sh --baseline FILE [--init]" >&2; exit 2; }

# Markers across the stacks in this fleet: jest/vitest, pytest, rust.
PATTERN='(\.skip\(|\.only\(|xit\(|xdescribe\(|@pytest\.mark\.skip|@unittest\.skip|#\[ignore\]|todo!\(\)|it\.todo)'
count=$(grep -rIn --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
        --include='*.py' --include='*.rs' -E "$PATTERN" $PATHS 2>/dev/null \
        | grep -viE 'node_modules|/dist/|/target/|\.min\.' | wc -l)

deleted=$(git diff --cached --name-status 2>/dev/null | awk '$1=="D"' | grep -cE '(test|spec)' || true)
[ -z "$deleted" ] && deleted=0
unstaged_del=$(git diff --name-status 2>/dev/null | awk '$1=="D"' | grep -cE '(test|spec)' || true)
[ -z "$unstaged_del" ] && unstaged_del=0
deleted=$((deleted + unstaged_del))

if [ "$INIT" = "1" ]; then
  echo "$count" > "$BASE"; echo "no-weakened-tests: baseline set to $count skip markers"; exit 0
fi
if [ "$deleted" -gt 0 ]; then
  echo "no-weakened-tests: FAIL — $deleted test file(s) deleted in this change."
  git diff --name-status | awk '$1=="D"' | grep -E '(test|spec)'
  exit 1
fi
[ -f "$BASE" ] || { echo "no-weakened-tests: no baseline at $BASE (run --init once and commit it). current=$count"; exit 2; }
ceiling="$(tr -dc '0-9' < "$BASE")"; : "${ceiling:=0}"
if [ "$count" -gt "$ceiling" ]; then
  echo "no-weakened-tests: FAIL — skip/ignore markers rose ${ceiling} -> ${count}."
  echo "              A test that does not run is not a passing test. Fix the code instead."
  exit 1
fi
[ "$count" -lt "$ceiling" ] && { echo "$count" > "$BASE"; echo "no-weakened-tests: PASS — skips dropped to $count; baseline lowered."; exit 0; }
echo "no-weakened-tests: PASS — $count skip markers, unchanged."
