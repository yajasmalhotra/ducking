"""Compare target decisions and final words on identical synthetic input."""
from collections import Counter, defaultdict
from pathlib import Path
import sys

d = Path(sys.argv[1])
for mode in ("targets", "commit"):
    stats = defaultdict(Counter)
    for seed in (39275, 212055, 492385):
        stem = f"{seed}.{mode}."
        with (d / (stem+"old")).open() as before, (d / (stem+"new")).open() as after:
            for a, b in zip(before, after, strict=True):
                group, word, raw, x = a.rstrip("\n").split("\t")
                new_group, target, literal, y = b.rstrip("\n").split("\t")
                assert (group, word, raw) == (new_group, target, literal)
                for c in (stats[group], stats["all"]):
                    c["words"] += 1
                    c["literal correct"] += raw == word
                    c["literal lost before"] += raw == word != x
                    c["literal lost after"] += raw == word != y
                    c["new literal losses"] += raw == word == x != y
                    items = zip(word, x, y, strict=True) if mode == "targets" else [(word, x, y)]
                    for intended, old, new in items:
                        c["total"] += 1
                        c["wrong before"] += old != intended
                        c["wrong after"] += new != intended
                        c["gained"] += new == intended != old
                        c["lost"] += new != intended == old
    assert stats["all"]["words"] == 12600
    for group, counts in stats.items():
        print(mode, group, dict(counts))
