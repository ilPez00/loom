#!/usr/bin/env python3
"""Tests for loom's own two invariants.

loom exists because a loop with no gate cannot tell success from exhaustion, and
it enforces that on the specs it runs. Nothing enforced it on loom. These tests
cover the two refusals the README promises, because a rule that is only prose is
a rule that quietly stops working:

  1. `lint` rejects a spec with no gates.
  2. `lint` rejects a gate that can never fail (`|| true`, bare `true`).
  3. `lint` accepts a spec that has a real gate, so the check is not simply red.
  4. `run_gates` reports a failing gate as failed and stops at the first
     blocking failure (a loop that keeps going past a broken build wastes
     every iteration).

Run: python3 tests/test_loom.py        (stdlib only, no network, no model)
"""
import importlib.util
import json
import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec_ = importlib.util.spec_from_loader(
    "loom_cli", importlib.machinery.SourceFileLoader("loom_cli", str(ROOT / "loom")))
loom = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(loom)


def a_spec(**over):
    base = {
        "name": "t",
        "workdir": tempfile.gettempdir(),
        "engine": "dry",
        "unattended": True,
        "task": "A task long enough that lint does not warn about its length.",
        # Not `true`: loom rejects a gate that cannot fail, and right now the
        # live specs are the only place that was enforced.
        "gates": [{"name": "real", "cmd": "test -d ."}],
    }
    base.update(over)
    return base


class LintTests(unittest.TestCase):
    def test_no_gates_is_an_error(self):
        errors, _ = loom.lint(a_spec(gates=[]))
        self.assertTrue(any("no gates" in e for e in errors), errors)

    def test_a_gate_that_cannot_fail_is_an_error(self):
        for cmd in ("true || true", "true", "cargo test || true"):
            errors, _ = loom.lint(a_spec(gates=[{"name": "g", "cmd": cmd}]))
            self.assertTrue(
                any("can never fail" in e for e in errors),
                f"{cmd!r} was accepted: {errors}")

    def test_a_real_gate_passes(self):
        errors, _ = loom.lint(a_spec())
        self.assertEqual(errors, [], "a valid spec must lint clean")

    def test_missing_workdir_is_an_error(self):
        errors, _ = loom.lint(a_spec(workdir="/nonexistent/for/loom/test"))
        self.assertTrue(any("workdir does not exist" in e for e in errors), errors)


class GateRunTests(unittest.TestCase):
    """run_gates is what makes a loop stop; it must not report a lie."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def run_spec(self, gates):
        spec = a_spec(workdir=self.tmp.name, gates=gates)
        return loom.run_gates(spec, lambda *_: None)

    def test_passing_gate_is_reported_passed(self):
        results = self.run_spec([{"name": "ok", "cmd": "true"}])
        self.assertEqual(len(results), 1)
        self.assertTrue(results[0].passed)

    def test_failing_gate_is_reported_failed_with_output(self):
        results = self.run_spec([{"name": "bad", "cmd": "echo BROKEN-DETAIL; exit 3"}])
        self.assertEqual(results[0].rc, 3)
        self.assertFalse(results[0].passed)
        # The prompt carries this output; an empty error block makes a weak
        # model hallucinate success.
        self.assertIn("BROKEN-DETAIL", results[0].out)

    def test_blocking_failure_skips_remaining_gates(self):
        results = self.run_spec([
            {"name": "first", "cmd": "exit 1"},
            {"name": "never", "cmd": "true"},
        ])
        self.assertEqual([r.name for r in results], ["first"])

    def test_non_blocking_failure_continues(self):
        results = self.run_spec([
            {"name": "soft", "cmd": "exit 1", "blocking": False},
            {"name": "next", "cmd": "true"},
        ])
        self.assertEqual([r.name for r in results], ["soft", "next"])
        self.assertFalse(results[0].passed)
        self.assertTrue(results[1].passed)


class SpecFileTests(unittest.TestCase):
    """The shipped specs must stay valid: a broken template is a broken start."""

    def test_every_shipped_spec_has_a_sound_gate(self):
        for path in sorted((ROOT / "specs").glob("*.json")):
            with self.subTest(spec=path.name):
                data = loom.load_spec(path)
                errors, _ = loom.lint(data)
                # Match the error message, not the word "gate": the first version
                # of this test used `"gate" in e` and flagged a workdir path
                # containing "…-gates" as a gate error. A substring test that
                # catches its own fixture is the defect this repo exists to
                # refuse, so it is checked positively against the message prefix.
                gate_errors = [e for e in errors
                               if e.startswith("gate ") or e.startswith("no gates")
                               or "can never fail" in e]
                self.assertEqual(gate_errors, [], f"{path.name}: {gate_errors}")

    def test_templates_each_have_a_gate_key(self):
        for path in sorted((ROOT / "templates").glob("*.json")):
            with self.subTest(template=path.name):
                data = json.loads(path.read_text())
                self.assertIn("gates", data, f"{path.name} has no gates key")


if __name__ == "__main__":
    unittest.main(verbosity=2)
