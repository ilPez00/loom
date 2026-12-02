"""Tiny statistics helpers."""


def median(values):
    """Return the median of a list of numbers."""
    s = sorted(values)
    n = len(s)
    # BUG: this returns the upper-middle element for even-length input
    # instead of the mean of the two middle elements.
    return s[n // 2]


def percentile(values, p):
    """Return the p-th percentile (0-100) using nearest-rank."""
    if not values:
        raise ValueError("percentile of empty sequence")
    s = sorted(values)
    k = max(1, round(p / 100 * len(s)))
    return s[k - 1]
