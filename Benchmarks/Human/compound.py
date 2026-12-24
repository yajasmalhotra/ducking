"""Simulate a border miss with a second error, or jitter on clean words."""
import argparse
import random
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("inputs", type=Path, help="Four-column autocorrect replay")
parser.add_argument("--seed", type=int, required=True)
parser.add_argument("--controls", action="store_true")
args = parser.parse_args()
rng = random.Random(args.seed)
keys = {c: (i + (10-len(row))/2 + .5, j+.5)
        for j, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
        for i, c in enumerate(row)}


def emit(kind, target, raw, left, miss=-1, intended=None):
    coords = []
    for i, c in enumerate(raw):
        x, y = keys[c]
        if i == miss:
            u, v = keys[intended]
            amount = rng.uniform(.24, .49)
            x, y = x + amount*(u-x), y + amount*(v-y)
        else:
            x += max(-.49, min(.49, rng.gauss(0, .16)))
            y += max(-.49, min(.49, rng.gauss(0, .16)))
        coords.extend((f"{x:.3f}", f"{y:.3f}"))
    print(kind, target, raw, left, ",".join(coords), sep="\t")


with args.inputs.open() as stream:
    for line in stream:
        group, word, raw, left = line.rstrip().split("\t")
        if args.controls:
            if raw == word and set(word) <= keys.keys():
                emit(group, word, raw, left)
            continue
        if group != "clean" or not 7 <= len(word) <= 13:
            continue
        for kind in ("repeat", "swap"):
            for _ in range(5):
                i = rng.randrange(1, len(word)-1)
                intended = word[i]
                x, y = keys[intended]
                neighbor = rng.choice([k for k, (u, v) in keys.items()
                                       if 0 < (x-u)**2 + (y-v)**2 <= 1.25])
                letters = list(word)
                letters[i] = neighbor
                choices = [j for j in range(1, len(word)-2)
                           if i not in (j, j+1) and letters[j] != letters[j+1]]
                j = rng.choice(choices)
                if kind == "swap":
                    letters[j], letters[j+1] = letters[j+1], letters[j]
                else:
                    letters.insert(j, letters[j])
                    i += j < i
                emit(kind, word, "".join(letters), left, i, intended)
