# Shipped specs — status on each node

`loom lint specs/*.json` checks that a spec has a gate that can actually fail.
It also checks the `workdir` exists. Run it after pulling on a new machine: a
spec whose workdir moved is not a template problem, it is a spec that would
silently run against the wrong tree.

Measured on pansa, 2026-12-02:

| spec | workdir | state |
|---|---|---|
| `replant-gate-green` | `~/dev/physis-replant-gates` | **worktree-specific.** Points at the feature branch where `scripts/gate.sh` lives. Retarget at the main checkout once the branch merges. |
| `physis-clippy-green` | `~/dev/physis-pro` | workdir exists, but physis-pro is **retired** (see `~/AGENTS.md`): physis-next is the only engine. Its description ("RED with 9 warnings, measured 2026-09-01") is also stale — that gate went green later. Keep only if someone still builds that tree. |
| `physis-jev-findings` | `~/dev/physis-pro` | same retired-tree caveat. |
| `praxis-lint-ratchet` | `~/Praxis/praxis_webapp` | **does not exist on pansa.** The webapp is at `~/praxis_webapp` here (and `/mnt/pool/workspaces/praxis_webapp`, `/mnt/pool/github/praxis_webapp`). On another node the original path may be right, which is why it is not simply repointed. |

The three unusable ones are left in place rather than deleted or repointed,
for two reasons: the correct workdir is a per-node fact I cannot verify from
here, and a spec is the only record of which command a repo's green actually is.
Deleting them would lose that; repointing them to a path that happens to exist
would trade a loud failure for a quiet wrong tree.

What is not acceptable is that this was only discoverable by running `loom lint`
on each spec by hand. `tests/test_loom.py` now asserts that every shipped spec's
*gate* is sound (a gate error never gets the benefit of the doubt), and CI runs
it. Workdir existence stays a per-node check, because it is a per-node fact.
