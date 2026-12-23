"""Train a comparison for common short words missing from the three swipe choices."""
import argparse
import json
from pathlib import Path
from random import Random

import numpy as np

from selection import calibrate


def drift(rows):
    # Use the natural simulation in brief.py and vary the landing or lift.
    # Ease the offset toward zero in the interior of the gesture.
    rng = Random(524809)
    for row in rows:
        fields = row.rstrip("\n").split("\t")
        coordinates = list(map(float, fields[3].split()))
        count = len(coordinates)//2
        dx = rng.choice((-1, 1))*rng.uniform(.45, 1.25)
        dy = rng.uniform(-.64, .64)
        landing = rng.choice((False, False, True))
        for i in range(count):
            t = i/(count-1)
            weight = max(0, 2*(1-t if landing else t)-1)
            for j, (delta, bound) in enumerate(((dx, 10), (dy, 3))):
                k = 2*i+j
                coordinates[k] = max(0, min(bound, coordinates[k]+weight*delta))
        fields[3] = " ".join(f"{v:.4f}" for v in coordinates)
        print(*fields, sep="\t")


def read(path):
    pending = []
    with path.open() as rows:
        for line in rows:
            fields = line.rstrip("\n").split("\t")
            if fields[0] == "drift" and len(fields) == 5:
                _, first, third, word, values = fields
                x = np.fromstring(values, sep=",") / 1000
                assert len(x) == 82
                pending.append((first, third, word, x))
            elif fields[0] == "gesture" and len(fields) == 5:
                _, target, context, first, rest = fields
                visible = [first] + rest.split(",")
                choices = [(w, x) for a, b, w, x in pending
                           if a == first and b == visible[-1] and w not in visible]
                if choices:
                    yield target, context, visible, choices
                pending.clear()


def examples(path):
    for target, _, visible, choices in read(path):
        for word, x in choices:
            if target in (word, visible[0], visible[-1]):
                yield x, int(word == target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--simulate", type=Path)
    mode.add_argument("--fit", type=Path)
    parser.add_argument("logs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.simulate:
        with args.simulate.open() as stream:
            drift(stream)
    else:
        data = [example for path in args.logs for example in examples(path)]
        print(len(data), "comparisons,", sum(y for _, y in data), "missing targets")
        model = json.loads(Path("Engine/context.txt").read_text())
        model["drift"] = calibrate(data, units=12)
        args.fit.write_text(json.dumps(model, separators=(",", ":"))+"\n")
