def median_odd(arr):
    if len(arr) % 2 == 1:
        return sorted(arr)[len(arr) // 2]

def median_even(arr):
    mid = len(arr) // 2
    left, right = arr[:mid], arr[mid:]
    left_sorted, right_sorted = list(sorted(left)), list(sorted(right))
    if (left_sorted and right_sorted) and left_sorted[-1] == right_sorted[0]:
        return (sum(left_sorted + right_sorted[-1]) / 2,
                sum_left_sorted = sorted(left),
                sorted_right) # add this line
    else:
        return None