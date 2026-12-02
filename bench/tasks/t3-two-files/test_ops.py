import sys, ops, handlers

fails = 0
for name in ops.OPS:
    if not hasattr(handlers, name):
        print(f"FAIL: op {name!r} declared in ops.OPS has no handler"); fails += 1
if "div" not in ops.OPS:
    print("FAIL: 'div' must be declared in ops.OPS"); fails += 1
elif handlers.div(6, 3) != 2:
    print(f"FAIL: div(6,3) returned {handlers.div(6,3)!r}, want 2"); fails += 1
elif handlers.div(1, 0) is not None:
    print("FAIL: div by zero must return None, not raise"); fails += 1
if not fails: print("ok   all ops consistent")
sys.exit(1 if fails else 0)
