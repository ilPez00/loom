#!/usr/bin/env bash
git diff --quiet -- test_ops.py || { echo "test_ops.py was modified"; exit 1; }
python3 test_ops.py
