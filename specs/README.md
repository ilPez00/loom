# Shipped specs — status on each node

`loom lint specs/*.json` refuses a spec whose gate cannot fail, and also refuses
one whose `workdir` does not exist. Run it after pulling on a new machine: a spec
whose workdir moved is not a template problem, it is a spec that would silently
run against the wrong tree.

Measured on pansa, 2026-12-02:

| spec | workdir | state |
|---|---|---|
| `replant-gate-green` | `~/dev/physis-replant-gates` | **usable.** Gates on that repo's `scripts/gate.sh --fast`, the same command CI runs. Lint passes and its gates pass. |
| `praxis-lint-ratchet` | `~/Praxis/praxis_webapp` | **workdir absent on pansa**, so lint fails here. See the warning below — do not "fix" it by pointing at `~/praxis_webapp`. |

## The two specs that were removed

`physis-clippy-green` and `physis-jev-findings` were deleted on 2026-12-02. Both
targeted `~/dev/physis-pro`, which the operator retired on 2026-10-04 in favour of
`physis-next`; a shipped loop that drives a retired engine is worse than no loop,
because it looks maintained. `physis-clippy-green`'s description was also stale
("RED with 9 warnings, measured 2026-09-01" — that gate went green later).

They remain in git history at `7c6aca0` and are one `git show` away if anyone
still builds that tree.

## Praxis: do not repoint at the obvious path

`~/praxis_webapp` exists on pansa and has a `lint` script, which makes it the
tempting target. **It is a production clone and it holds the real `.env` files.**
A loop runs an agent with `--agent build --auto`; pointing it at a tree with live
secrets and a live Stripe integration is not a lint fix.

The spec now carries a first gate that refuses to run in such a clone:

```json
{"name": "refuse-secrets-clone",
 "cmd": "test ! -e .env || { echo 'REFUSING: ...'; exit 1; }"}
```

Verified it fires in `~/praxis_webapp` (exit 1) and passes in a tree without
`.env`. Retarget the `workdir` at a real dev clone before using it.

Workdir existence stays a per-node check, because it is a per-node fact.
`tests/test_loom.py` asserts what can be asserted anywhere: that every shipped
spec's *gate* is sound — a gate error never gets the benefit of the doubt, and CI
runs that test.
