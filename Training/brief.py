"""Calibrate ambiguous short words on public and simulated swipe data."""
import argparse
import json
from pathlib import Path
from random import Random

import numpy as np

from context import sentences
from selection import calibrate
from timing import motion


def simulate(source):
    rng = Random(433957)
    pool = []
    for sentence in sentences(source):
        for i, word in enumerate(sentence):
            if 2 <= len(word) <= 4 and word.isascii() and word.isalpha() and len(set(word)) > 1:
                pool.append((word, " ".join(sentence[max(0, i-2):i])))
    # Include both frequent words and varied, less frequent short contexts.
    distinct = sorted(set(pool))
    examples = rng.sample(pool, 24000) + rng.sample(distinct, 16000)
    rng.shuffle(examples)
    for word, prefix in examples:
        duration, xy = motion(word, rng)
        stream = xy.split()
        points = list(zip(stream[::2], stream[1::2]))
        step = rng.choice([1, 1, 2])
        points = points[:-1:step]+points[-1:]
        samples = " ".join(v for pair in points for v in pair)
        times = " ".join(f"{duration*i/(len(points)-1):.6f}" for i in range(len(points)))
        print(word, prefix, duration, samples, times, "gesture", sep="\t")


def comparisons(path):
    pending = []
    for line in path.open():
        f = line.rstrip("\n").split("\t")
        if f[0] == "brief" and len(f) == 4:
            pending.append(f[1:])
        elif len(f) == 5:
            if f[0] == "gesture":
                for lead, word, values in pending:
                    if f[3] == lead and f[1] in (lead, word):
                        x = np.fromstring(values, sep=",")/1000
                        assert len(x) == 95
                        # Match the eligibility checks before the runtime decision.
                        if (max(x[29], x[30]) < 1.1 and x[5] <= 2 and x[6] <= 4
                                and min(x[82], x[83]) > -10):
                            yield x, int(f[1] == word)
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--simulate", type=Path)
    action.add_argument("--fit", type=Path)
    parser.add_argument("logs", type=Path, nargs="*")
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    else:
        data = [row for path in args.logs for row in comparisons(path)]
        print(len(data), "comparisons,", sum(y for _, y in data), "alternative targets")
        model = json.loads(Path("Engine/context.txt").read_text())
        model["brief"] = calibrate(data, units=24)
        args.fit.write_text(json.dumps(model,separators=(",",":"))+"\n")
