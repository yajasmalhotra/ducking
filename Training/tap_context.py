"""Fit a local comparison of valid spellings on opposite sides of one key boundary."""
import argparse
from functools import lru_cache
import json
from pathlib import Path
import random

import numpy as np

from context import sentences
from direct import CENTERS
from selection import calibrate
from train import ROOT


def examples(path):
    ranks = {w:i for i,w in enumerate(w for w in (ROOT/"Engine/recognized.txt").read_text().splitlines()
                                     if w.isascii() and w.isalpha()) if i < 12000}
    adjacent = {c:[k for k,p in CENTERS.items() if k != c and
                   (p[0]-x)**2+(p[1]-y)**2 <= 1.26] for c,(x,y) in CENTERS.items()}

    @lru_cache(None)
    def rivals(word):
        items = (word[:i]+k+word[i+1:] for i,c in enumerate(word) for k in adjacent[c])
        return sorted((w for w in items if w in ranks), key=ranks.get)[:4]

    rng = random.Random(56771)
    rows = set()
    for sentence in sentences(path):
        for left, word, right in zip([""]+sentence, sentence, sentence[1:]):
            if 3 <= len(word) <= 9 and word in ranks and right.isalpha():
                for other in rivals(word):
                    rows.add((word,other,left,right))
    # Sample both directions of each comparison. The right answer is
    # equally often the literal key and its neighbor.
    for word, other, left, right in rng.sample(sorted(rows),min(len(rows),24000)):
        print(word, other, left, right, sep="\t")
        print(other, word, left, right, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sentences", type=Path)
    parser.add_argument("--features", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.sentences:
        examples(args.sentences)
    elif args.features and args.output:
        x = np.loadtxt(args.features, ndmin=2)/1000
        assert x.shape[1] == 24 and len(x)%2 == 0
        model = json.loads((ROOT/"Engine/context.txt").read_text())
        model["tapContext"] = calibrate([(row, i%2) for i,row in enumerate(x)], units=10)
        args.output.write_text(json.dumps(model,separators=(",", ":"))+"\n")
        print(len(x), "comparisons")
    else:
        parser.error("Provide --sentences or --features and --output")
