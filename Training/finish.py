"""Train a local decision model on partial words from public English sentences."""
import argparse
import json
import random
from itertools import groupby
from pathlib import Path

import numpy as np
from context import sentences
from selection import calibrate


def simulate(path):
    rng = random.Random(9647)
    words = [(row[max(0,i-2):i], w) for row in sentences(path) for i,w in enumerate(row)
             if i and 3 <= len(w) <= 16 and w.isalpha()]
    rng.shuffle(words)
    for prefix, word in words[:85000]:
        k = rng.randint(3, min(10, len(word)))
        stem = word[:k]
        mode = rng.choice(["clean", "clean", "drop", "drop", "swap", "double", "nearby"])
        i = rng.randrange(1, len(stem)-1)
        if mode == "drop" and k >= 4:
            stem = stem[:i] + stem[i+1:]
        elif mode == "swap":
            stem = stem[:i] + stem[i+1] + stem[i] + stem[i+2:]
        elif mode == "double":
            stem = stem[:i] + stem[i:]
        elif mode == "nearby":
            row = next(r for r in ("qwertyuiop","asdfghjkl","zxcvbnm") if stem[i] in r)
            j = row.index(stem[i])
            adjacent = rng.choice([c for p,c in enumerate(row) if abs(j-p)==1])
            stem = stem[:i] + adjacent + stem[i+1:]
        print(" ".join(prefix), stem, word, sep="\t")


def examples(path):
    rng = random.Random(4252)
    # Cue rows may arrive in dictionary order. Sort the bounded group
    # for each prompt before sampling negatives or fitting weights.
    with path.open() as stream:
        for labels, group in groupby(stream, key=lambda row: row.count("\t") == 1):
            if labels:
                target = list(group)[-1].rstrip("\n").split("\t")[1]
                continue
            for row in sorted(group):
                first, second, alt, values = row.rstrip("\n").split("\t")
                if first == target or (target not in (alt, second) and rng.random() > .06):
                    continue
                x = np.fromstring(values,sep=",") / 1000
                assert x.size == 47
                yield x, int(target == alt)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--simulate", type=Path)
    mode.add_argument("--features", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    else:
        if not args.output:
            parser.error("--features requires --output")
        rows = list(examples(args.features))
        print(len(rows), "comparisons,", sum(y for _, y in rows), "alternative targets")
        model = json.loads(Path("Engine/context.txt").read_text())
        model["finish"] = calibrate(rows,units=12)
        args.output.write_text(json.dumps(model,separators=(",", ":")) + "\n")
