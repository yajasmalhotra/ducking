"""Train a small comparison for neighboring keys on common short swipes."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
from random import Random

import numpy as np

from context import sentences
from direct import simulate
from selection import calibrate
from timing import motion

pairs = [("has", "had"), ("in", "on"), ("us", "is"), ("if", "of")]
labels = {w: i for pair in pairs for i, w in enumerate(pair)}


def generate(path):
    rng = Random(589347)
    prompts = defaultdict(list)
    for row in sentences(path):
        for i, word in enumerate(row):
            if word in labels and i:
                prompts[word].append(" ".join(row[max(i-2, 0):i]))
    for left, right in pairs:
        for word in (left, right):
            for i in range(3000):
                prefix = rng.choice(prompts[word])
                # Grammar alone cannot determine the tense. Draw the same
                # subjects for both readings in some of the examples.
                if left == "has" and i % 3 == 0:
                    prefix = rng.choice(["he", "she", "it", "this", "that", "who", "the train", "a child"])
                if i % 7 == 0:
                    prefix = ""
                if len(word) == 2 and rng.random() < .5:
                    duration, xy = simulate(rng, word).split("\t")
                else:
                    duration, xy = motion(word, rng)
                # Vary the bias across the entire swipe and the coast at lift.
                offset = rng.gauss(0, .17)
                coast = rng.uniform(-.48, .31)
                data = list(map(float, xy.split()))
                n = len(data)//2
                for j in range(n):
                    end = max(0, 3*j/(n-1)-2)
                    dx = offset + end*coast*(1 if left == "has" else -1)
                    data[2*j] = min(10, max(0, data[2*j]+dx))
                times = " ".join(f"{float(duration)*j/(n-1):.6f}" for j in range(n))
                xy = " ".join(f"{x:.5f}" for x in data)
                print(word, prefix, duration, xy, times, "gesture", sep="\t")


def read(path):
    pending = None
    with path.open() as rows:
        for line in rows:
            fields = line.rstrip("\n").split("\t")
            if fields[0] == "neighbors":
                _, first, other, values = fields
                x = np.fromstring(values, sep=",")/1000
                assert len(x) == 28
                pending = first, other, x
            elif fields[0] == "gesture" and pending is not None:
                _, word, prefix, original, rest = fields
                first, other, x = pending
                pending = None
                if first == original and other in rest.split(",") and word in (first, other):
                    yield word, prefix, first, other, x


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--simulate", type=Path)
    mode.add_argument("--fit", type=Path)
    parser.add_argument("logs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.simulate:
        generate(args.simulate)
    else:
        data = [(x, labels[w]) for path in args.logs for w, _, _, _, x in read(path)]
        print(len(data), "examples")
        model = json.loads(Path("Engine/context.txt").read_text())
        model["neighbors"] = calibrate(data, units=8)
        args.fit.write_text(json.dumps(model, separators=(",", ":"))+"\n")
