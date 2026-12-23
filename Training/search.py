"""Learn when an ordered key sequence can recover a missing swipe."""
import argparse
import json
from pathlib import Path

import numpy as np

from selection import calibrate


def examples(path):
    pending = []
    with path.open() as rows:
        for line in rows:
            fields = line.rstrip("\n").split("\t")
            if fields[0] == "search":
                _, first, third, word, values = fields
                x = np.fromstring(values, sep=",") / 1000
                assert len(x) == 66
                pending.append((first, third, word, x))
            elif len(fields) == 5:
                kind, target, context, first, rest = fields
                if pending and kind == "gesture":
                    original = [first] + rest.split(",")
                    valid = [(w, x) for a, b, w, x in pending
                             if a == first and b == original[-1] and w not in original]
                    if valid:
                        yield target, context, original, valid
                pending.clear()


def fit(paths):
    rows = []
    for path in paths:
        for target, _, original, readings in examples(path):
            for word, x in readings:
                if target in (word, original[0]):
                    rows.append((x, int(target == word)))
    print(len(rows), "comparisons,", sum(y for _, y in rows), "recovered targets")
    return calibrate(rows, units=12)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    model = json.loads(Path("Engine/context.txt").read_text())
    model["search"] = fit(args.logs)
    args.destination.write_text(json.dumps(model, separators=(",", ":")) + "\n")
