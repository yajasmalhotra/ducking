"""Calibrate the motion evidence needed to change a personalized swipe."""
import argparse
import json
from pathlib import Path
import random

from selection import calibrate


def comparisons(path, rng):
    pending = []
    for line in path.open():
        f = line.rstrip().split("\t")
        if f[0] == "prior":
            pending.append((f[1], f[2], f[3]))
        elif len(f) == 4:
            if f[0] == "gesture" and pending:
                # Give each gesture at most one vote. When the first guess
                # is correct, sample a plausible but incorrect alternative.
                if f[1] == pending[0][0]:
                    row = rng.choice(pending)
                else:
                    row = next((r for r in pending if r[1] == f[1]), None)
                if row:
                    x = [int(n)/1000 for n in row[2].split(",")]
                    if len(x) != 50:
                        raise ValueError("Expected 50 features")
                    yield x, int(row[1] == f[1])
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", type=Path, required=True)
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    rng = random.Random(239418)
    data = [row for file in args.logs for row in comparisons(file, rng)]
    print(len(data), "comparisons,", sum(y for _,y in data), "correct alternatives")
    model = json.loads(args.install.read_text())
    model["preference"] = calibrate(data, units=12)
    args.install.write_text(json.dumps(model, separators=(",",":"))+"\n")
