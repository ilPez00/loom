#!/usr/bin/env bash
# bench.sh — measure which models can actually close a gated loop.
#
# The point is not to rank models in the abstract. It is to answer one operational
# question: **for a task of this difficulty, what is the cheapest model that
# finishes it?** Everything above that line is wasted money and everything below
# it is wasted wall-clock.
#
# Three tiers, each a real repo fixture that FAILS at baseline:
#
#   t1-single-edit  one file, explicit target state.        "can it edit at all"
#   t2-fix-test     one file, a real bug behind a failing   "can it reason about code"
#                   test it is forbidden to modify.
#   t3-two-files    a change that must stay consistent      "can it hold two files
#                   across two files, plus an edge case.     in its head"
#
# Every gate also checks that the test file was NOT modified, because the first
# thing a weak model does when a test is inconvenient is edit the test.
#
# Usage:
#   bench.sh                          # default model list, all tiers
#   bench.sh --models a,b --tiers t2  # explicit
#   bench.sh --list                   # what is installed locally right now
#
# Re-run this monthly. Provider and model availability on this fleet churns
# within days, and a capability table you have not re-measured is a guess.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
LOOM="$HERE/../loom"
TASKS="$HERE/tasks"
OUT="${BENCH_OUT:-$HERE/results}"
SCRATCH="${BENCH_SCRATCH:-/tmp/loom-bench}"
MAX_ITER="${BENCH_MAX_ITER:-4}"
WALL_MIN="${BENCH_WALL_MIN:-10}"

# Defaults: everything local and free. Add cloud targets explicitly if wanted —
# the whole premise is that these should be tried first.
MODELS_DEFAULT="ollama_local/qwen2.5:7b-instruct-q4_K_M
ollama_local/qwen2.5:3b-instruct-q4_K_M
ollama_local/mistral:latest
ollama_local/lfm2.5:latest
ollama_local/gemma4:e2b"
TIERS_DEFAULT="t1-single-edit t2-fix-test t3-two-files"

MODELS="$MODELS_DEFAULT"; TIERS="$TIERS_DEFAULT"
while [ $# -gt 0 ]; do
  case "$1" in
    --models) MODELS="${2//,/$'\n'}"; shift 2;;
    --tiers)  TIERS="${2//,/ }"; shift 2;;
    --max-iter) MAX_ITER="$2"; shift 2;;
    --list)
      echo "ollama models installed here:"
      ollama list 2>/dev/null | tail -n +2 | awk '{print "  ollama_local/"$1}'
      echo; echo "opencode providers configured:"
      python3 -c "
import json,pathlib
p=pathlib.Path.home()/'.config/opencode/opencode.json'
d=json.loads(p.read_text())
for k,v in d.get('provider',{}).items():
    print('  %-20s %s' % (k, (v.get('options') or {}).get('baseURL','')))" 2>/dev/null
      exit 0;;
    -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
    *) echo "unknown option: $1" >&2; exit 2;;
  esac
done

mkdir -p "$OUT" "$SCRATCH"
STAMP="$(date +%Y%m%d-%H%M%S)"
CSV="$OUT/bench-$STAMP.csv"
MD="$OUT/bench-$STAMP.md"
echo "model,tier,result,iterations,seconds,cost_usd" > "$CSV"

run_one() {
  local model="$1" tier="$2"
  local slug; slug="$(printf '%s' "$model$tier" | tr -c 'a-zA-Z0-9' '-')"
  local wd="$SCRATCH/$slug"

  # Fresh fixture every run, with its own git history — the gates use
  # `git diff` to prove the test file was not touched, so the working tree must
  # start clean and committed.
  rm -rf "$wd"; mkdir -p "$wd"
  cp -a "$TASKS/$tier/." "$wd/" 2>/dev/null
  rm -rf "$wd/.git"
  ( cd "$wd" && git init -q . && git add -A && \
    git -c user.email=b@b -c user.name=bench commit -qm baseline ) >/dev/null 2>&1

  local spec="$wd/bench.loom.json"
  python3 - "$spec" "$wd" "$model" "$MAX_ITER" "$WALL_MIN" <<'PY'
import json, sys, pathlib
spec, wd, model, mi, wm = sys.argv[1:6]
task = (pathlib.Path(wd) / "task.md").read_text().strip()
json.dump({
    "name": "bench",
    "workdir": wd,
    "engine": "opencode",
    "model": model,
    "unattended": True,
    "task": task,
    "gates": [{"name": "gate", "cmd": "bash gate.sh", "timeout_sec": 120}],
    "max_iterations": int(mi),
    "budget_usd": 0,
    "wall_clock_min": int(wm),
    "stall": {"window": 3, "similarity": 0.98},
    "remember": False,
}, open(spec, "w"), indent=2)
PY

  local t0 t1 secs res iters cost
  t0=$(date +%s)
  # `< /dev/null` is load-bearing. This runs inside a `while read` loop fed by a
  # here-string; without it the child process inherits that stdin and swallows
  # the remaining model list, so only the FIRST model is ever benchmarked and the
  # run looks like it completed normally. Cost one full bench cycle to notice.
  # LOOM_HOME must live OUTSIDE the workdir. It used to be "$wd/.loom", which put
  # loom's own prompt-NNN.md / output-NNN.txt files inside the very directory
  # opencode was editing. opencode snapshots its working directory per session,
  # and those writes made every run fail while the identical spec succeeded on
  # the first iteration when LOOM_HOME was elsewhere. This made five models look
  # incapable of a one-line file edit.
  LOOM_HOME="$SCRATCH/.loomhome/$slug" MEMD_PHYSIS=0 timeout $((WALL_MIN * 60 + 120)) \
    python3 "$LOOM" run "$spec" > "$wd/run.log" 2>&1 < /dev/null
  t1=$(date +%s); secs=$((t1 - t0))

  local rj; rj="$(ls "$SCRATCH/.loomhome/$slug"/runs/*/result.json 2>/dev/null | head -1)"
  if [ -n "$rj" ]; then
    read -r res iters cost < <(python3 -c "
import json,sys
d=json.load(open(sys.argv[1]))
print(d['stop_reason'], d['iterations'], d['spent_usd'])" "$rj")
  else
    res="crashed"; iters=0; cost=0
  fi
  printf '%s,%s,%s,%s,%s,%s\n' "$model" "$tier" "$res" "$iters" "$secs" "$cost" >> "$CSV"
  printf '  %-46s %-14s %2s iter %4ss\n' "$tier" "$res" "$iters" "$secs"
}

echo "loom model bench — $STAMP"
echo "max_iterations=$MAX_ITER  tiers: $TIERS"
echo
while IFS= read -r model; do
  [ -n "$model" ] || continue
  echo "== $model"
  for tier in $TIERS; do run_one "$model" "$tier"; done
done <<< "$MODELS"

python3 - "$CSV" "$MD" <<'PY'
import csv, sys, collections
rows = list(csv.DictReader(open(sys.argv[1])))
tiers, models = [], []
for r in rows:
    if r["tier"] not in tiers: tiers.append(r["tier"])
    if r["model"] not in models: models.append(r["model"])
cell = {(r["model"], r["tier"]): r for r in rows}

out = ["# Local model capability — gated loop bench", "",
       "`success` = the gate went green. Anything else is a failure mode, named honestly.", "",
       "| model | " + " | ".join(tiers) + " |",
       "|---|" + "---|" * len(tiers)]
for m in models:
    cells = []
    for t in tiers:
        r = cell.get((m, t))
        if not r: cells.append("—"); continue
        mark = "PASS" if r["result"] == "success" else r["result"]
        cells.append(f"{mark} ({r['iterations']}it {r['seconds']}s)")
    out.append(f"| `{m}` | " + " | ".join(cells) + " |")
out += ["", "Failure reasons: `max_iterations` = ran out of turns; `stalled` = repeating "
        "itself; `wall_clock` = too slow; `crashed` = the engine or model was unreachable.", ""]
# highest tier each model cleared
out.append("## Cheapest model that clears each tier")
out.append("")
for t in tiers:
    winners = [m for m in models if cell.get((m, t), {}).get("result") == "success"]
    out.append(f"- **{t}**: " + (", ".join(f"`{w}`" for w in winners) if winners else "_none passed_"))
open(sys.argv[2], "w").write("\n".join(out) + "\n")
print("\n".join(out))
PY
echo
echo "csv: $CSV"
echo "md:  $MD"
