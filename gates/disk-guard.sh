#!/usr/bin/env bash
# disk-guard.sh — cheap pre-build check: does any mount have room for a build?
#
# Why this exists: on 2026-11-10 the pansa kernel OOM-killed physis-pro-web,
# syncthing, gh and python3, and SSH became unreachable. Root cause was cache
# and target/ pressure filling the root filesystem under concurrent cargo. On
# 2026-11-14 omo was found at 98% (23 G free) with 47 G of target/ dirs in
# worktrees whose branches had already merged.
#
# This is NOT the admission policy. `scripts/dev-loop.py::admission()` is the
# canonical rule (omo-only, >=4 GiB free RAM, cache disk < 85%, load <= 0.8*cores,
# <= 3 cargo processes) and it is what decides whether a run may start. This
# script exists so `just ci` can fail in two seconds with "free space first"
# instead of failing twenty minutes later somewhere unrelated — it answers the
# narrower question "is there disk to write build output at all?" and it does not
# try to re-derive the rest of the admission rule.
#
# The failure mode this catches is silent: a build does not fail when the disk is
# nearly full, it fails later, or the box dies.
#
# Usage:
#   disk-guard.sh [--min-free-gb N] [--path P]... [--explain]
#
# Exit 0 = go, exit 1 = stop (and it prints why). Never deletes anything.
set -uo pipefail

MIN_FREE_GB="${PHYSIS_DISK_MIN_FREE_GB:-10}"
PATHS=()
EXPLAIN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --min-free-gb) MIN_FREE_GB="$2"; shift 2 ;;
    --path) PATHS+=("$2"); shift 2 ;;
    --explain) EXPLAIN=1; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "disk-guard: unknown argument: $1" >&2; exit 2 ;;
  esac
done

# Default surfaces: root (where the OS and most caches live) plus any build
# cache roots that exist. A missing path is reported as skipped, never assumed
# healthy -- silence about an unmounted volume is how a guard lies.
if [ ${#PATHS[@]} -eq 0 ]; then
  PATHS=(/)
  for p in /mnt/faststore /mnt/bigstore /mnt/data-nvme; do
    [ -d "$p" ] && PATHS+=("$p")
  done
  # omo's build volume is mounted under a UUID-shaped name and is NTFS, not
  # ext4 — filtering by fstype silently skipped the one disk that mattered.
  # Discover by mount point instead, excluding the container/overlay noise.
  while IFS= read -r p; do
    [ -n "$p" ] && PATHS+=("$p")
  done < <(findmnt -rno TARGET 2>/dev/null \
             | grep -E '^/mnt/[0-9A-Fa-f-]{8,}$' || true)
fi

fail=0
printf '%-28s %8s %8s %6s  %s\n' MOUNT FREE_GB MIN_GB USE% VERDICT
for p in "${PATHS[@]}"; do
  if [ ! -d "$p" ]; then
    printf '%-28s %8s %8s %6s  %s\n' "$p" "-" "$MIN_FREE_GB" "-" "SKIP (not mounted)"
    continue
  fi
  read -r avail_kb use_pct < <(df -k --output=avail,pcent "$p" 2>/dev/null | tail -1 | awk '{print $1, $2}')
  avail_kb="${avail_kb:-0}"
  free_gb=$(( avail_kb / 1024 / 1024 ))
  if [ "$free_gb" -lt "$MIN_FREE_GB" ]; then
    verdict="STOP (below ${MIN_FREE_GB}G)"
    fail=1
  else
    verdict="ok"
  fi
  printf '%-28s %8s %8s %6s  %s\n' "$p" "$free_gb" "$MIN_FREE_GB" "$use_pct" "$verdict"
done

if [ "$fail" -ne 0 ]; then
  cat >&2 <<EOF

disk-guard: refusing to start a build: a mount is below ${MIN_FREE_GB}G free.

A build writes several GB and does not fail when the disk is nearly full -- it
fails later, somewhere unrelated, or takes the host down. Freeing space is a
deliberate operator action, not something this script does:
  - stale target/ dirs in worktrees whose branch is already merged
  - CARGO_TARGET_DIR pointing at a big volume (see FLEET.md)
  - old sccache / cargo registry copies

This is the disk check only. The full admission rule (free RAM, load, process
count, build worker) lives in scripts/dev-loop.py::admission().
Re-run after freeing space. Override deliberately with
PHYSIS_DISK_MIN_FREE_GB=<n> only when you have measured the headroom yourself.
EOF
  exit 1
fi

[ "$EXPLAIN" -eq 1 ] && echo "disk-guard: all surfaces have at least ${MIN_FREE_GB}G free."
exit 0
