#!/usr/bin/env bash
# jev-findings.sh — stop paying JEV for the same class of finding.
#
# JEV is a rubric oracle: it returns a score per quality dimension plus generic
# hints, not a root cause. Run it three times on the same file and the same
# dimensions come back weak each time. Re-running JEV there buys nothing; the
# finding is already known and either (a) needs a fix, or (b) needs to be
# compiled into a deterministic check so no model is consulted again.
#
# This gate is that decision, made mechanically. It reads the JEV observation
# history Physis already records (`physis system history jev_review`) and fails
# when a metric recurs on a file WITHOUT improving. It calls no model.
#
# Usage:
#   jev-findings.sh --root ~/dev/physis-pro --min 3
#   jev-findings.sh --root ~/dev/physis-pro --min 3 --file src/decisions.rs
#   jev-findings.sh --history /tmp/jev-history.txt --min 3
#
# Options:
#   --root DIR       Physis workspace root; history is read from it (default: .)
#   --history FILE   read a saved history instead of calling physis
#   --min N          recurrence threshold before the gate bites (default: 3)
#   --tol F          score improvement required, in points (default: 0.0)
#   --file P         only ratchet records whose task= is exactly P
#   --quiet          print only failures
#
# Exit: 0 no stagnation, 1 stagnation found, 2 usage error.
#
# Each failure names the file, the metric, the first and last recorded score,
# and how many evaluations said so. The fix is one of two things, and both are
# acceptable — the point is that a human (or a worker) chooses:
#   1. improve the metric, or
#   2. compile the finding into a unit test / lint / gate, so JEV is not asked
#      the same question again.
set -uo pipefail

ROOT="."; HISTORY=""; MIN=3; TOL=0.0; QUIET=0; FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="$2"; shift 2;;
    --history) HISTORY="$2"; shift 2;;
    --min) MIN="$2"; shift 2;;
    --tol) TOL="$2"; shift 2;;
    --file) FILE="$2"; shift 2;;
    --quiet) QUIET=1; shift;;
    *) echo "jev-findings: unknown option: $1" >&2; exit 2;;
  esac
done

if [ -z "$HISTORY" ]; then
  if ! command -v physis >/dev/null 2>&1; then
    echo "jev-findings: 'physis' not on PATH and no --history given" >&2
    exit 2
  fi
  HISTORY="$(mktemp)"
  trap 'rm -f "$HISTORY"' EXIT
  physis system --root "$ROOT" history jev_review >"$HISTORY" 2>/dev/null || {
    echo "jev-findings: could not read physis history for root '$ROOT'" >&2
    exit 2
  }
fi

if [ ! -s "$HISTORY" ]; then
  echo "jev-findings: no JEV history yet — nothing to ratchet."
  exit 0
fi

# One pass over the history, oldest-first. `physis system history` returns
# newest-first, so sort by the observation sequence before reading first/last —
# otherwise "first" is the latest run and every improving metric looks stagnant.
stagnant="$(
  grep '^obs:' "$HISTORY" | sort -t: -k2,2n | awk -v MIN="$MIN" -v TOL="$TOL" -v FILE="$FILE" '
    match($0, /task=[^ ]+/) { task = substr($0, RSTART+5, RLENGTH-5) }
    FILE != "" && task != FILE { next }
    match($0, /scores=[^ ]+/) {
      s = substr($0, RSTART+7, RLENGTH-7)
      if (s == "none" || task == "") next
      n = split(s, pairs, ",")
      for (i = 1; i <= n; i++) {
        split(pairs[i], kv, "=")
        if (kv[2] == "") continue
        key = task "|" kv[1]
        if (!(key in count)) { first[key] = kv[2]; order[++m] = key }
        count[key]++
        last[key] = kv[2]
      }
    }
    END {
      for (j = 1; j <= m; j++) {
        k = order[j]
        if (count[k] >= MIN && (last[k] + 0) <= (first[k] + 0) + TOL) {
          printf "%s first=%s last=%s n=%d\n", k, first[k], last[k], count[k]
        }
      }
    }
  '
)"

if [ -z "$stagnant" ]; then
  if [ "$QUIET" = "0" ]; then
    total="$(grep -c '^obs:' "$HISTORY" 2>/dev/null || echo 0)"
    echo "jev-findings: ok — no metric recurred >= $MIN times without improving (history rows: $total)."
  fi
  exit 0
fi

echo "jev-findings: JEV has flagged these >= $MIN times without improvement."
echo "expected: either the latest score > first score, or the finding compiled"
echo "          into a deterministic check (test/lint/gate) so JEV is not re-asked."
echo
while IFS= read -r line; do
  key="${line%% *}"; rest="${line#* }"
  file="${key%%|*}"; metric="${key##*|}"
  printf '  %s\n    metric=%s  %s\n' "$file" "$metric" "$rest"
done <<<"$stagnant"
echo
echo "action: fix the metric, or add a check that catches the class of defect."
exit 1
