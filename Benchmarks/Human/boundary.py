"""Move a tap toward the baseline highlight on correctly spelled dictionary words."""
import sys

centers = {c: (x + (10-len(row))/2 + .5, y + .5)
           for y, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
           for x, c in enumerate(row)}

# Use a single baseline run to fix the test points for both keyboards.
# The intended spelling stays unchanged even near the edge of the key.
for line in sys.stdin:
    kind, target, raw, prefix, highlight, output, center, reversible = line.rstrip().split("\t")
    assert kind == "dictionary" and target == raw and reversible == "true"
    if raw != output or len(highlight) != len(raw) or any(c not in centers for c in highlight):
        continue
    if sum(a != b for a, b in zip(raw, highlight)) != 1:
        continue
    coords = [f"{x + .46*(y-x):.3f}" for a, b in zip(raw, highlight)
              for x, y in zip(centers[a], centers[b])]
    print(kind, target, raw, prefix, ",".join(coords), sep="\t")
