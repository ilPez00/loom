#!/usr/bin/env bash
# lint-ratchet.sh — turn a lint command that already passes into a gate that bites.
#
# The problem this solves, measured on praxis_webapp 2026-09-01:
#
#     $ npm run lint
#     ✖ 2164 problems (0 errors, 2164 warnings)
#     $ echo $?
#     0
#
# As a loop gate that is nearly worthless. It exits 0 today and will exit 0 after
# a model adds a hundred more `any`s. It can only catch NEW errors, never new
# warnings — and in a codebase with 2164 existing warnings, warnings are where
# the decay actually happens.
#
# Fixing all 2164 first is not realistic and not necessary. A ratchet is: record
# today's count as the ceiling, fail if it rises, and lower the ceiling whenever
# it drops. The codebase can then only get cleaner, one commit at a time, without
# anyone having to schedule a cleanup sprint.
#
# Usage:
#   lint-ratchet.sh --cmd "npm run lint" --baseline .lint-baseline
#   lint-ratchet.sh --cmd "npm run lint" --baseline .lint-baseline --init
#   lint-ratchet.sh --cmd "cargo clippy --all-targets" --baseline .clippy-baseline \
#                   --pattern '^warning: ' 
#
# Options:
#   --cmd CMD          the lint command (required)
#   --baseline FILE    where the ceiling is stored (required)
#   --pattern REGEX    what counts as one warning (default: 'warning')
#   --init             record the current count and exit 0
#   --strict           also fail when the count DROPS without updating the
#                      baseline (use in CI, so the file stays honest)
set -uo pipefail
CMD=""; BASE=""; PAT="warning"; INIT=0; STRICT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --cmd) CMD="$2"; shift 2;;
    --baseline) BASE="$2"; shift 2;;
    --pattern) PAT="$2"; shift 2;;
    --init) INIT=1; shift;;
    --strict) STRICT=1; shift;;
    *) echo "unknown option: $1" >&2; exit 2;;
  esac
done
[ -n "$CMD" ] && [ -n "$BASE" ] || { echo "usage: lint-ratchet.sh --cmd CMD --baseline FILE" >&2; exit 2; }

out="$(eval "$CMD" 2>&1)"; rc=$?
count="$(printf '%s\n' "$out" | grep -cE "$PAT")"

# A lint command that fails outright (real errors, or a crash) is a failure
# regardless of the count. The ratchet is about warnings, not about hiding errors.
if [ "$rc" -ne 0 ]; then
  echo "lint-ratchet: '$CMD' exited $rc — that is a hard failure, not a warning count."
  printf '%s\n' "$out" | tail -30
  exit "$rc"
fi

if [ "$INIT" = "1" ]; then
  echo "$count" > "$BASE"
  echo "lint-ratchet: baseline set to $count (from '$CMD')"
  exit 0
fi

if [ ! -f "$BASE" ]; then
  echo "lint-ratchet: no baseline at $BASE. Create it once with --init, and COMMIT it."
  echo "              current count would be $count."
  exit 2
fi

ceiling="$(tr -dc '0-9' < "$BASE")"
: "${ceiling:=0}"

if [ "$count" -gt "$ceiling" ]; then
  echo "lint-ratchet: FAIL — warnings rose ${ceiling} -> ${count} (+$((count - ceiling)))."
  echo "              Fix what you added. Do not raise the baseline to make this pass;"
  echo "              the baseline only ever goes down."
  # Show only the new-looking lines, else the model drowns in 2000 pre-existing ones.
  printf '%s\n' "$out" | grep -E "$PAT" | tail -20
  exit 1
fi

if [ "$count" -lt "$ceiling" ]; then
  if [ "$STRICT" = "1" ]; then
    echo "lint-ratchet: warnings dropped ${ceiling} -> ${count}. Lower the baseline:"
    echo "              echo $count > $BASE   # and commit it"
    exit 1
  fi
  echo "$count" > "$BASE"
  echo "lint-ratchet: PASS — warnings dropped ${ceiling} -> ${count}; baseline lowered. Commit $BASE."
  exit 0
fi

echo "lint-ratchet: PASS — $count warnings, unchanged (ceiling $ceiling)."
