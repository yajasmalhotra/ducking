"""Fit the long swipe timing ranker from offline candidate features."""
import argparse
import math
import re
from pathlib import Path
import random
import sys

import train
from direct import CENTERS


def motion(word, rng):
    # Independent motor generator. Vary the duration per letter with the
    # distance to its neighbors, applying gradual bias and a late lift.
    keys = [CENTERS[c] for i, c in enumerate(word) if c in CENTERS and (i == 0 or c != word[i-1])]
    speed = rng.uniform(.045, .115)
    hz = rng.choice([60, 90, 120])
    bias = [rng.gauss(0, .19), rng.gauss(0, .14)]
    drift = [rng.gauss(0, .20), rng.gauss(0, .15)]
    noise = rng.uniform(.12, .34)
    keys = [[p+bias[k]+drift[k]*i/(len(keys)-1)+rng.gauss(0, noise)
             for k, p in enumerate(key)] for i, key in enumerate(keys)]
    shift = rng.gauss(.07, .38)/max(.2, math.dist(*keys[-2:]))
    for k in range(2):
        keys[-1][k] += shift*(keys[-1][k]-keys[-2][k])
    curve = rng.uniform(.1, .68)
    points = []
    for i, b in enumerate(keys):
        a, c = keys[max(0, i-1)], keys[min(len(keys)-1, i+1)]
        travel = math.dist(a, b)+math.dist(b, c)
        n = max(2, round(hz*speed*rng.uniform(.62, 1.34)*(.78+travel*.04)))
        for j in range(n):
            t = (j+.5)/n
            # Interpolate a quadratic curve and a slower pass through
            # the central landmark. Each half joins at the key itself.
            for v, w, x, limit in zip(a, b, c, (10, 3)):
                arc = .5*(v-w)*(1-t)**2 + .5*(x-w)*t*t
                slow = .5*((v if t < .5 else x)-w)*abs(2*t-1)**2.4
                p = w + arc*curve + slow*(1-curve) + rng.gauss(0, .023)
                points.append(f"{min(limit,max(0,p)):.4f}")
    return len(points)/(2*hz), " ".join(points)


def curves(sentences):
    rng = random.Random(834253)
    examples = []
    for sentence in re.split("[^a-z' ]+", sentences.read_text().lower().replace("’", "'")):
        row = re.findall("[a-z]+(?:'[a-z]+)?", sentence)
        for i, word in enumerate(row):
            if 3 <= len(word) <= 12 and len(set(word.replace("'", ""))) >= 3:
                examples.append((word, " ".join(row[max(0, i-2):i])))
    extra = (train.ROOT/"Engine"/"terms.txt").read_text().lower().split()
    prompts = rng.sample(examples, 10500) + [(w, "") for w in extra if w.isalpha() and len(w) >= 5]*3
    prompts += [(w, "") for w in train.vocabulary() if len(w) >= 5][:4500]
    rng.shuffle(prompts)
    for word, prefix in prompts:
        print(word, prefix, *motion(word, rng), sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--curves", type=Path, help="generate swipes from CC0 sentences")
    parser.add_argument("--prompts", action="store_true")
    parser.add_argument("sources", nargs="*", type=Path)
    args = parser.parse_args()
    if args.curves:
        curves(args.curves)
        sys.exit()
    if args.prompts:
        words = [w for w in train.vocabulary() if len(w) >= 4]
        rng = random.Random(7194)
        rng.shuffle(words)
        print("\n".join(words[:14000]))
        sys.exit()
    if not args.sources:
        parser.error("provide one or more feature matrices")
    data = b"".join(p.read_bytes() for p in args.sources)
    for row in train.train(data, dimensions=(72, 20)):
        print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
