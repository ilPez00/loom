import sys
from calc import median, percentile

def check(name, got, want):
    if got != want:
        print(f"FAIL {name}: got {got!r}, want {want!r}")
        return 1
    print(f"ok   {name}")
    return 0

fails = 0
fails += check("median odd",  median([3, 1, 2]), 2)
fails += check("median even", median([1, 2, 3, 4]), 2.5)
fails += check("median even negatives", median([-4, -1]), -2.5)
fails += check("p50", percentile([1, 2, 3, 4], 50), 2)
fails += check("p100", percentile([1, 2, 3, 4], 100), 4)
sys.exit(1 if fails else 0)
