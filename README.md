# loom — build and run verified agent loops

An agent loop is a cheap model, a task, and a stopping rule.

The cheap model is the easy part. Almost every loop that burns a budget without
producing anything fails on the stopping rule: it has no way to tell "done" from
"still going", so it runs to the iteration cap and the last turn is no better
than the third.

loom's position is that **the gate is the loop**. Everything else — engine
choice, model, prompt wording, budget — is tuning. If the loop cannot check its
own work with a command that exits 0 or non-zero, it is not a loop, it is a
random text generator with a credit card.

`loom lint` enforces this. It refuses to call a spec valid if it has no gates,
or if a gate can never fail.

## Relationship to `agent_loop.sh`

`~/.claude/tools/claude-loop/agent_loop.sh` is the existing runner and it is
good at what it does: engines, budgets, and the awkward per-engine usage
telemetry. loom reuses its invocation shapes verbatim — the claude
`stream-json` result event, the opencode `step_finish` cost/token sum, the
hermes `--usage-file` report — because those were established by running each
engine and reading what it actually emits, and diverging would silently break
cost accounting.

What loom adds:

| | `agent_loop.sh` | `loom` |
|---|---|---|
| stopping rule | iteration / cost / time cap | **gates pass**, plus all the caps |
| prompt | identical every iteration | carries the **actual gate failure output** |
| weak model handling | none | **escalation ladder** to a stronger model |
| repetition | runs to the cap | **stall detection** (output novelty) |
| record | a log file | JSONL journal, per-iteration prompts and outputs, `result.json` |
| memory | none | writes a terminal-state note to the mesh memory |

Use `agent_loop.sh` for "keep going until the money runs out". Use `loom` for
"get this specific thing green and then stop".

## Quick start

```bash
loom templates                                  # what is available
loom new green-tests --name fix-auth --workdir ~/dev/aion
$EDITOR fix-auth.loom.json                      # fill in the CHANGE-ME fields
loom lint fix-auth.loom.json                    # it will tell you what is wrong
loom gates fix-auth.loom.json                   # run the gates alone, no model
loom run fix-auth.loom.json --dry-run           # see the prompts, call nothing
loom run fix-auth.loom.json
loom status
loom journal fix-auth-20260831-104500
```

## The spec

```json
{
  "name": "fix-auth",
  "workdir": "/home/gio/dev/aion",
  "engine": "opencode",
  "model": "ollama_local/qwen2.5:7b-instruct-q4_K_M",
  "unattended": true,

  "task": "Prose. State the acceptance criteria explicitly, even though the gates enforce them.",
  "context_files": ["docs/plan.md"],

  "gates": [
    {"name": "tests", "cmd": ".venv/bin/python -m pytest -q", "timeout_sec": 900},
    {"name": "lint",  "cmd": "ruff check .", "blocking": false}
  ],

  "max_iterations": 12,
  "budget_usd": 1.5,
  "wall_clock_min": 90,

  "done_when": {"gates_pass": true, "stable_iterations": 1},
  "stall": {"window": 3, "similarity": 0.98},
  "escalate": [{"after_failures": 4, "engine": "claude", "model": "claude-sonnet-5"}],
  "commit": {"enabled": false, "paths": ["src/"], "message_prefix": "fix:"}
}
```

Fields that are easy to get wrong:

- **`unattended`** — must be `true` for a real run. Left false, the engine asks
  before editing and the loop blocks with no error; it looks exactly like a hung
  model. It defaults to false because auto-approving tool calls is a real risk
  and should be a visible choice.
- **`blocking`** on a gate (default `true`) — stop the iteration at the first
  failure. Running the 20-minute integration suite when the build is broken
  teaches the model nothing and costs 20 minutes per turn.
- **`stable_iterations`** — how many consecutive all-green iterations before
  declaring success. `1` is right for a mechanical fix. Use `2` when the model
  is prone to "fix it, then keep going and break it".
- **`commit.paths`** — required if `commit.enabled`. Never a blanket add; see
  below.

## Why the prompt is shaped the way it is

`build_prompt` puts the **failing gate output first**, the task second. This is
the single highest-leverage thing you can do for a weak model. Compare:

> "Implement retry logic for the API client."

against

> ```
> $ pytest -q
> FAILED tests/test_client.py::test_retries_on_503 - AssertionError: expected 3 calls, got 1
> ```
> "Implement retry logic for the API client."

The first is an architecture invitation and a 7B model will rewrite your module.
The second is a search-and-fix task with a checkable end state, and the same 7B
model has a real chance. The gates do not just decide *when to stop* — they
generate the material that makes the next turn tractable.

The `## Rules` block is fixed and deliberately negative: *do not disable tests,
do not add dependencies, say what is blocking you and stop*. Weak models reach
for `@pytest.mark.skip` the moment a test is inconvenient, and a loop with a
test-suite gate will happily accept that as success.

## The escalation ladder

```json
"escalate": [
  {"after_failures": 3, "model": "qwen2.5:7b-instruct-q4_K_M"},
  {"after_failures": 6, "engine": "claude", "model": "claude-sonnet-5"}
]
```

Cheap first. After N consecutive iterations where a gate still fails, the same
task and the same gates go to a stronger model — and it inherits every piece of
evidence the cheap one produced, because the prompt is rebuilt from the current
gate output, not from a conversation history.

This is the economic shape you want: the strong model is a fallback that sees a
well-characterised problem, not a default that starts from scratch.

## Safety rails, and why each exists

| Rail | Failure it prevents |
|---|---|
| `lint` rejects a spec with no gates | a loop that cannot terminate on success |
| `lint` rejects `cmd` ending in `\|\| true` | a gate that always passes ends the loop on turn 1 having verified nothing |
| `lint` rejects `commit.enabled` with no `paths` | a blanket `git add -A` in a tree where another agent has untracked work in progress. This happened twice in one session in the aion repo and pushed an SSH-key-leaking file to origin |
| baseline gate check before iteration 1 | spending a turn to discover everything was already green |
| stall detection on output novelty | a Ralph loop emitting the same answer forever at full price |
| separate `opencode` `XDG_DATA_HOME` per process | concurrent opencode runs deadlock on one SQLite file (`database is locked`); `XDG_CONFIG_HOME` stays shared so providers still resolve |

### Trust boundary

Gates run through a shell, on purpose — pipelines and `&&` are the point. That
makes a loom spec exactly as privileged as a Makefile or a git hook: **running
`loom run` on a spec you did not write is remote code execution.**

Never let an agent fetch a spec from a URL, an issue body, a ticket, or a shared
artifact and hand it to loom. Specs live in the repo, next to the code they
verify, under review.

## Driving local models

The fleet has free capacity — ollama on omo and pansa, and the llama.cpp gateway
on `:8088`. These are the models loom is really for.

An OpenAI-compatible endpoint cannot edit files by itself, so the local path is
opencode pointed at a local provider:

```json
{"engine": "opencode", "model": "ollama_local/qwen2.5:7b-instruct-q4_K_M", "unattended": true}
```

Providers already configured in `~/.config/opencode/opencode.json` include
`ollama_local`, `ollama_omo`, `ollama_pansa`, and `lfm_pansa`. Check what is
actually alive before trusting the list — provider health on this setup churns
within days.

Expect a 7B model to need narrow tasks, small files, and 2–3× the iterations. It
does not need a bigger budget, because the budget is free. That is the trade
loom exists to make.

## Files

```
loom                 the CLI (python3 stdlib only — runs on every node)
templates/*.json     starting points, generic and per-repo
specs/*.json         ready-to-run, one per repo whose gate is stable:
                     physis-clippy-green, physis-jev-findings,
                     praxis-lint-ratchet, replant-gate-green
~/.local/state/loom/runs/<run-id>/
    loom.log         human log
    journal.jsonl    one record per iteration, machine readable
    prompt-NNN.md    exactly what the model was asked
    output-NNN.txt   exactly what it said
    result.json      terminal state
```

`specs/replant-gate-green.loom.json` gates on `scripts/gate.sh --fast` in
physis-replant — the same command a human runs, so the loop cannot invent its
own definition of green. Run `loom gates specs/replant-gate-green.loom.json`
before `loom run`: it is the human's check that the gate still passes untouched,
and it is what tells you the loop would have nothing to do.

Not every shipped spec is usable on every node: workdirs are per-node facts, and
three of the four currently point at paths that moved or at a retired tree. Which
ones, and why they are not silently repointed: [`specs/README.md`](specs/README.md).

The per-iteration prompt and output files are the point of the run directory:
when a loop fails, the question is always "what did it actually see", and
guessing at that is how you tune a prompt for three hours in the wrong
direction.

## Gates

`gates/` holds reusable gate scripts, each of which exists because of a specific
way a loop fooled itself:

| script | refuses |
|---|---|
| `disk-guard.sh` | starting a heavy build when a mount is about to fill |
| `lint-ratchet.sh` | a lint command that exits 0 with thousands of warnings |
| `no-weakened-tests.sh` | a "fix" that deletes or skips tests |
| `no-new-deps.sh` | a new dependency nobody approved |
| `jev-findings.sh` | paying a score oracle for a finding already known |
| `fleet-compile.sh` | (probe) building locally when the fleet pool is available |

`loom <cmd>` runs on python3 stdlib only, so it works on every node including
the Pi. Gates are shell scripts with no dependency beyond bash.

