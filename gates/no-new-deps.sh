#!/usr/bin/env bash
# no-new-deps.sh — fail if the change adds a dependency.
#
# Weak models reach for a library the moment something is slightly awkward, and a
# new transitive tree is the kind of thing you want to approve deliberately
# rather than discover in a lockfile diff three weeks later.
#
# Passes cleanly when the manifest is untouched. When a dependency really is
# required, the loop should stop and say so — that is a decision, not an edit.
#
# Usage: no-new-deps.sh [manifest ...]     (default: package.json Cargo.toml pyproject.toml)
set -uo pipefail
FILES=${*:-"package.json Cargo.toml pyproject.toml requirements.txt"}
bad=0
for f in $FILES; do
  [ -f "$f" ] || continue
  # Only additions to a dependency-ish line count. A version bump the loop was
  # explicitly asked to do will show here too — that is correct, it should be
  # visible.
  added=$(git diff -- "$f" 2>/dev/null | grep -E '^\+' | grep -vE '^\+\+\+' \
          | grep -cE '^\+\s*"?[A-Za-z0-9@._/-]+"?\s*[:=]' || true)
  [ -z "$added" ] && added=0
  if [ "$added" -gt 0 ]; then
    echo "no-new-deps: FAIL — $f gained $added dependency line(s):"
    git diff -- "$f" | grep -E '^\+' | grep -vE '^\+\+\+' | head -10
    bad=1
  fi
done
[ "$bad" = 0 ] && echo "no-new-deps: PASS — no manifest changed."
exit $bad
