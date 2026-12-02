# loom — agent notes

A gated agent-loop runner. python3 stdlib only, because it has to run on every
node including the Pi.

## Gates

```bash
python3 -m py_compile loom && python3 tests/test_loom.py   # 10 tests, ~8ms
./loom lint specs/replant-gate-green.loom.json             # refuse a spec that cannot verify itself
./loom gates specs/replant-gate-green.loom.json            # run the gates, no model
```

`.github/workflows/ci.yml` runs the same steps on every push, plus an end-to-end
check that a gate-less spec is refused. Measured green 2026-12-02 in 5s.

That workflow was dead for an hour and the reason is worth keeping: this repo was
created private, private repos consume paid Actions minutes, and the account's
payment had failed — the job was refused before it started. It runs now because
the repo is public. If it is ever made private again, expect the same refusal
and do not read a red badge as a failing change.

## Saving work

This repo is under the fleet storage policy (`~/.config/agents/SYNC.md`): work is
saved when it is (1) committed here, (2) pushed to `origin`
(`github.com/ilPez00/loom`, private), and (3) present as a `git bundle` on a
storage tier. `fleet-sync` does all three; run it at the end of a session that
touched files.

The tree was untracked until 2026-12-02 — 1.1M with no repository, invisible to
fleet-sync, which silently skipped it. Stale `.git` directories inside
`bench/tasks/*` were removed at the same time; see that commit for why.


## The one invariant

**A loop with no verification gate is a random text generator with a budget.**
`loom lint` refuses such a spec, and refuses a gate that cannot fail (anything
ending `|| true`). Do not add an escape hatch for either.

Related invariants, each of which exists because it was violated:

- A gate must **print why it failed**. loom feeds gate output into the next
  prompt, so a silent gate (`test`, `grep -q`, bare `[ ... ]`) hands a weak model
  an empty error block and it hallucinates success.
- `commit.enabled` requires explicit `commit.paths`. A blanket `git add -A`
  once swept another agent's untracked work into a pushed commit.
- Engine failures are not model failures. opencode reports an unusable model as
  an `error` event with **exit 0**; loom maps that to `ENGINE_ERROR` and stops
  after two, because configuration cannot be fixed by more iterations.

## Gates

```bash
python3 -m py_compile loom
./loom lint templates/green-tests.json    # (fill CHANGE-ME fields first)
./loom gates <a real spec>
```

## Layout

`loom` (the CLI), `templates/` (starting points), `gates/` (reusable gate
scripts: lint-ratchet, no-weakened-tests, no-new-deps), `specs/` (ready-to-run),
`bench/` (which local model can close which tier of loop). See `README.md`.
