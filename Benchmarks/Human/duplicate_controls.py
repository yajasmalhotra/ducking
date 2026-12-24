"""Aim one real letter toward an adjacent letter without adding any taps."""
from math import dist
import sys

centers = {c: (x + (11-len(row))/2, y + .5)
           for y, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
           for x, c in enumerate(row)}

# Read dictionary controls from spelling_controls.py --extra. Include
# both directions of every neighboring pair that can trigger a remap.
for line in sys.stdin:
    kind, word, raw, previous = line.strip().split("\t")
    assert word == raw and kind == "dictionary"
    for i in range(2, len(word)):
        for j in (i-1, i+1):
            if j >= len(word):
                continue
            a, b = centers[word[i]], centers[word[j]]
            if not 0 < dist(a, b) < 1.2:
                continue
            points = list(map(centers.get, word))
            points[i] = tuple(x + .49*(y-x) for x, y in zip(a, b))
            coords = ",".join(f"{v:.3f}" for point in points for v in point)
            print(kind, word, raw, previous, coords, sep="\t")
