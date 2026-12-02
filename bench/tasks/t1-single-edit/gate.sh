#!/usr/bin/env bash
# A gate must SAY why it failed. `[ "$(cat f)" = "READY" ]` is a valid pass/fail
# test and a useless teacher: loom puts the gate's output in the next prompt, so
# a silent gate hands the model an empty error block and it invents progress.
got="$(cat status.txt 2>/dev/null)"
if [ "$got" = "READY" ]; then exit 0; fi
echo "status.txt does not contain the required value."
echo "  expected exactly: READY"
echo "  actual contents : ${got:-<file missing or empty>}"
exit 1
