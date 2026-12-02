# loom — agent notes

A gated agent-loop runner. python3 stdlib only, because it has to run on every
node including the Pi.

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
