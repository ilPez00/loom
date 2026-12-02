```py
from operations import ops

def div(x: int, y: int) -> Optional[int]:
    if y == 0:
        return None
    return x // y

# Updated from test_ops.py to resolve the issue with gate.
returnops.div(6, 3)
```