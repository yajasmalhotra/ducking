"""Compare high-frequency short words with the final gesture winner."""
import argparse
import gzip
import json
from pathlib import Path
import random
import re
import sys

from selection import calibrate
from timing import motion
from train import ROOT


def simulate(sentences):
    rng = random.Random(177941)
    examples = []
    for sentence in re.split("[^a-z' ]+", sentences.read_text().lower().replace("’", "'")):
        row = re.findall("[a-z]+(?:'[a-z]+)?", sentence)
        for i, w in enumerate(row):
            if 2 <= len(w) <= 5 and w.isalpha() and len(set(w)) >= 2:
                examples.append((w, " ".join(row[max(0, i-2):i])))
    source = (ROOT/"Engine"/"Predictor.swift").read_text()
    slang = source.split("static let shorthand:", 1)[1].split('"""')[1].split()
    ranked = (ROOT/"Engine"/"recognized.txt").read_text().splitlines()
    short = [w for w in ranked if 2 <= len(w) <= 5 and w.isalpha()]
    # Deliberately include names and short message forms as counterexamples.
    prompts = rng.sample(examples, 24000)
    prompts += [(w,"") for w in short[:2000]*3+slang*12 if 2 <= len(w) <= 5 and len(set(w)) >= 2]
    rng.shuffle(prompts)
    for word, prefix in prompts:
        duration, xy = motion(word, rng)
        print(word, prefix, duration, xy, sep="\t")


def shifted():
    # Shift a recorded training stroke, clipping to the keyboard. Drift
    # affects both endpoints together, with some extra motion near lift.
    rng = random.Random(484191)
    source = (ROOT/"Engine"/"Predictor.swift").read_text()
    slang = source.split("static let shorthand:", 1)[1].split('"""')[1].split()
    prefixes = []
    for line in sys.stdin:
        w, left, time, xy = line.rstrip("\n").split("\t")[:4]
        if not (2 <= len(w) <= 4):
            continue
        prefixes.append(left)
        points = list(map(float, xy.split()))
        dx = rng.gauss(0,.33)
        dy = rng.gauss(0,.25)
        drift = rng.gauss(0,.39)
        for j in range(0,len(points),2):
            t = j/len(points)
            points[j] = min(10,max(0,points[j]+dx+drift*t*t))
            points[j+1] = min(3,max(0,points[j+1]+dy))
        print(w,left,time," ".join(f"{v:.5f}" for v in points),sep="\t")
    # The ordinary text corpus contains very little messaging shorthand.
    # Simulate these with *nonempty* prefixes too, so a code or initialism
    # remains reachable when the previous word is a poor predictor.
    short = [w for w in slang if len(w)<=4 and len(set(w))>=2]
    for word in short*48:
        print(word,rng.choice(prefixes),*motion(word,rng),sep="\t")


def rows(path):
    pending = []
    with gzip.open(path, "rt") as log:
        for line in log:
            fields = line.rstrip("\n").split("\t")
            if len(fields) == 4 and fields[0] == "compare":
                x = [int(v)/1000 for v in fields[3].split(",")]
                assert len(x) == 56
                pending.append((fields[1], fields[2], x))
            else:
                target, prefix, guesses = fields
                words = guesses.split()
                for first, other, x in pending:
                    assert first == words[0]
                    yield target, prefix, words, other, x
                pending.clear()


def fit(paths):
    data = [(x, int(w == other)) for path in paths
            for w, _, words, other, x in rows(path) if w in (words[0], other)]
    print(len(data), "comparisons,", sum(y for _, y in data), "corrections")
    return calibrate(data, units=10)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--simulate", type=Path)
    mode.add_argument("--shifted", action="store_true")
    mode.add_argument("--fit", type=Path)
    parser.add_argument("logs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.shifted:
        shifted()
    elif args.simulate:
        simulate(args.simulate)
    else:
        model = json.loads((ROOT/"Engine"/"context.txt").read_text())
        model["shortChoice"] = fit(args.logs)
        args.fit.write_text(json.dumps(model, separators=(",", ":"))+"\n")
