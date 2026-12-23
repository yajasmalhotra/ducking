"""Prepare ordered recorded gestures or synthetic sentences for local review."""
import argparse
from pathlib import Path
from random import Random
import re
import sys

from search import offset
from sequence import gesture


def recorded():
    # Earlier training rows contain only coordinates and total duration.
    for line in sys.stdin:
        word, prefix, duration, path = line.rstrip("\n").split("\t")
        n = len(path.split()) // 2
        times = " ".join(str(i * float(duration) / max(n-1, 1)) for i in range(n))
        print(word, prefix, duration, path, times, "gesture", sep="\t")


def simulate(source):
    rng = Random(438951)
    phrases = []
    for text in re.split("[^a-z' ]+", source.read_text().lower().replace("’", "'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?", text)
        for i, w in enumerate(words[:-1]):
            if not w.isalpha() or len(set(w)) < 2 or len(w) > 10:
                continue
            phrases.append((w, " ".join(words[max(0, i-2):i]), " ".join(words[i+1:i+3])))
    for target, prefix, following in rng.sample(phrases, 40000):
        mode = rng.randrange(4)
        motion = gesture(target, rng, mode == 1) if mode < 2 else offset(target, rng, "start" if mode == 2 else "end")
        print(target, prefix, *motion, "gesture", following, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    else:
        recorded()
