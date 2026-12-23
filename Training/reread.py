"""Fit a sentence-level confidence check on recorded and simulated swipes."""
import argparse
import json
from pathlib import Path

import numpy as np

from selection import calibrate


def examples(paths):
    for source in paths:
        with source.open() as rows:
            for line in rows:
                target, first, alternative, values = line.lower().rstrip("\n").split("\t")
                x = np.fromstring(values, sep=",") / 1000
                assert len(x) == 60
                yield x, int(target == alternative)
                if target in (first, alternative):
                    # Reverse which word won at lift. Preserve the surrounding
                    # words and require the same meaning in both directions.
                    yield np.r_[x[:6], x[24:42], x[6:24], -x[42:]], int(target == first)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    rows = list(examples(args.logs))
    print(len(rows), "comparisons,", sum(y for _, y in rows), "alternative targets")
    model = json.loads(Path("Engine/context.txt").read_text())
    model["reread"] = calibrate(rows, units=16)
    args.destination.write_text(json.dumps(model, separators=(",", ":")) + "\n")
