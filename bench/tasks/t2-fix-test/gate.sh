#!/usr/bin/env bash
# the test file must be untouched, AND the tests must pass
git diff --quiet -- test_calc.py || { echo "test_calc.py was modified"; exit 1; }
python3 test_calc.py
