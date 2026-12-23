"""Generate pairs distinguished by one extra key, or fit their comparison."""
import argparse
import collections
from pathlib import Path
import random
import re
import sys

import train
from timing import motion


def prompts(source):
    def path(word):
        return re.sub(r"(.)\1+", r"\1", word.replace("'", ""))

    # Group by physical path. Repeated letters and apostrophes are handled
    # by the language model elsewhere.
    words = {}
    for word in (train.ROOT/"Engine"/"recognized.txt").read_text().splitlines()[4:2004]:
        if word.isalpha() and 2 <= len(path(word)) <= 6:
            words.setdefault(path(word), word)
    pairs = collections.defaultdict(list)
    rng = random.Random(72801)
    for long, word in words.items():
        for j in range(1, len(long)-1):
            short = path(long[:j]+long[j+1:])
            if short in words and long not in pairs[short]:
                pairs[short].append(long)
                pairs[long].append(short)
    for line in source.open():
        word, _, _, xy = line.rstrip().split("\t")
        spelling = path(word)
        for other in pairs.get(spelling, []):
            print(spelling, other, xy, sep="\t")
    for i, spelling in enumerate(words):
        for other in pairs.get(spelling, []):
            # More variation for the most frequent short words.
            for _ in range(190 if i < 75 else 55):
                _, xy = motion(spelling, rng)
                print(spelling, other, xy, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompts", type=Path, help="prepared public training rows")
    parser.add_argument("source", nargs="?", type=Path, help="binary features")
    args = parser.parse_args()
    if args.prompts:
        prompts(args.prompts)
        sys.exit()
    if not args.source:
        parser.error("provide a training feature matrix")
    data = args.source.read_bytes()
    for row in train.train(data, dimensions=(72, 20), choices=2):
        print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
