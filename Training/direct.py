"""Train a straight-stroke reranker from separate public and simulated motor data."""
import argparse
import math
import pathlib
import random
import re

import train

CENTERS = {c: (i + (11-len(row))/2, j+.5)
           for j, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
           for i, c in enumerate(row)}


def simulate(rng, letters):
    # Accelerate and brake along a bowed path. The thumb may be offset
    # throughout, drift as it travels, and release too early or too late.
    start, end = (CENTERS[c] for c in letters)
    length = math.dist(start, end)
    direction = [(e-s)/length for s, e in zip(start, end)]
    offset = [rng.gauss(0, .18), rng.gauss(0, .16)]
    a = [s+o+rng.gauss(0, .22) for s, o in zip(start, offset)]
    slide = rng.gauss(.11, .36)
    b = [e+o+d*slide+rng.gauss(0, .27) for e, o, d in zip(end, offset, direction)]
    duration = rng.uniform(.085, .24) + length*.012
    n = round(duration*rng.choice([60, 120]))
    bow = rng.gauss(0, .16)
    pace = rng.uniform(.65, 1.5)
    points = []
    for i in range(n):
        t = (i/(n-1))**pace
        u = .5 - .5*math.cos(math.pi*t)
        for x, y, bend, limit in zip(a, b, [-direction[1], direction[0]], (10, 3)):
            pos = x+(y-x)*u + bend*bow*4*u*(1-u) + rng.gauss(0, .025)
            points.append(f"{min(limit, max(0, pos)):.5f}")
    return f"{duration:.5f}\t" + " ".join(points)


def generate(sentences):
    rng = random.Random(4241)
    # Sample phrases with their actual context. Longer sequences provide
    # examples of passing a third key intentionally.
    examples = []
    for sentence in re.split("[^a-z' ]+", sentences.read_text().lower().replace("’", "'")):
        tokens = re.findall("[a-z]+(?:'[a-z]+)?", sentence)
        for i, w in enumerate(tokens):
            if 2 <= len(w) <= 4 and len(set(w.replace("'", ""))) >= 2:
                examples.append((w, " ".join(tokens[max(0, i-2):i])))
    pool = [w for w in train.conversational() if len(w) == 2 and w.isalpha() and w[0] != w[1]]
    # Include informal vocabulary mid-sentence too. Use the same neutral
    # context distribution for formal and informal two-letter gestures.
    cues = "yeah no hmm honestly sure maybe actually well so really ok cool think guess know mean".split()
    rows = rng.sample(examples, 18000)
    for w in pool*4:
        rows.append((w, rng.choice(cues) if rng.random() < .64 else ""))
    rng.shuffle(rows)
    for w, prefix in rows:
        if len(w) == 2 and rng.random() < .85:
            print(w, prefix, simulate(rng, w), sep="\t")
        else:
            print(w, prefix, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompts", type=pathlib.Path)
    parser.add_argument("sources", type=pathlib.Path, nargs="*")
    args = parser.parse_args()
    if args.prompts:
        generate(args.prompts)
    elif args.sources:
        data = b"".join(path.read_bytes() for path in args.sources)
        for row in train.train(data, dimensions=(26, 12)):
            print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
    else:
        parser.error("provide --prompts FILE or the binary training sets")
