"""Compare two already visible completions from the on-device keyboard."""
import argparse
import json
import random
from pathlib import Path

import numpy as np

from selection import calibrate


def simulate():
    # Supplement the sentence sample with rarer words and strong phrases.
    # A doubled tap can be part of a finished word or of a longer one.
    rng = random.Random(87651)
    engine = Path("Engine")
    corpus = (engine / "Predictor.swift").read_text().split('static let corpus = """', 1)[1].split('"""')[0]
    pool = []
    for line in corpus.splitlines():
        for sentence in line.split("."):
            row = sentence.split()
            for i in range(1, len(row)):
                pool.extend([(" ".join(row[max(i-2, 0):i]), row[i])] * 8)
    for line in (engine / "model.tsv").read_text().splitlines():
        fields = line.split("\t")
        if len(fields) == 3:
            pool.extend([(fields[0], fields[1])] * 3)
    contexts = [p for p, _ in pool]
    for word in (engine / "recognized.txt").read_text().splitlines():
        pool.append((rng.choice(contexts), word))
    rng.shuffle(pool)
    for prefix, word in pool:
        if not word.isascii() or not word.isalpha() or not 4 <= len(word) <= 15:
            continue
        length = rng.randint(4, len(word))
        stem = word[:length]
        i = rng.randrange(1, length-1)
        mode = rng.randrange(6)
        if mode < 2:
            stem = stem[:i] + stem[i+1:]
        elif mode < 4:
            stem = stem[:i] + stem[i:]
        elif mode == 4:
            stem = stem[:i] + stem[i+1] + stem[i] + stem[i+2:]
        print(prefix, stem, word, sep="\t")


def examples(path):
    with path.open() as stream:
        for row in stream:
            fields = row.rstrip("\n").split("\t")
            if len(fields) == 2:
                target = fields[1]
                continue
            first, other, values = fields
            if target not in (first, other):
                continue
            x = np.fromstring(values, sep=",") / 1000
            assert len(x) == 60
            yield x, int(other == target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", action="store_true")
    parser.add_argument("--output", type=Path)
    parser.add_argument("features", nargs="*", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate()
        raise SystemExit(0)
    if not args.output or not args.features:
        parser.error("provide --output and at least one features file")
    rows = [row for path in args.features for row in examples(path)]
    print(len(rows), "comparisons,", sum(y for _, y in rows), "second-choice targets")
    model = json.loads(Path("Engine/context.txt").read_text())
    model["priority"] = calibrate(rows, units=12)
    args.output.write_text(json.dumps(model, separators=(",", ":"))+"\n")
