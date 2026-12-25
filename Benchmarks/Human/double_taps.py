"""Generate repeated and neighboring key mistakes, or compare two Space.swift runs."""
import argparse
from collections import Counter
from pathlib import Path
import random

KEYS = {c: (x + (10-len(row))/2, y)
        for y, row in enumerate(["qwertyuiop", "asdfghjkl", "zxcvbnm"])
        for x, c in enumerate(row)}
NEAR = {c: [k for k, (x, y) in KEYS.items() if k != c and (x-u)**2 + (y-v)**2 <= 1.25]
        for c, (u, v) in KEYS.items()}


def cases():
    rng = random.Random(159226)
    words = [s.strip() for s in Path("Engine/recognized.txt").read_text().splitlines()
             if not s.startswith("#")]
    for word in words[:6000]:
        if not word.isascii() or not word.isalpha() or not 5 <= len(word) <= 13:
            continue
        for i in range(1, len(word)-1):
            if len(word) == 5:
                for key in NEAR[word[i]]:
                    raw = word[:i] + key + word[i+1:]
                    yield "short", word, raw
                    j = rng.choice([j for j in range(len(word)) if j != i])
                    yield "two", word, raw[:j] + rng.choice(NEAR[word[j]]) + raw[j+1:]
            elif word[i] == word[i-1]:
                yield "missing", word, word[:i] + word[i+1:]
            elif i+1 < len(word)-1 and word[i] != word[i+1]:
                raw = word[:i+1] + word[i:]
                yield "extra", word, raw
                j = rng.choice([j for j in range(len(raw)) if j not in (i, i+1)])
                yield "pair", word, raw[:j] + rng.choice(NEAR[raw[j]]) + raw[j+1:]


def queries(context):
    rng = random.Random(159780)
    previous = "to the and my i for of his can is will just in a on very".split()
    for category, target, raw in cases():
        if not context:
            yield category, target, raw, "_"
        elif category == "two" and rng.random() < 0.7:
            yield category, target, raw, rng.choice(previous)


def compare(rows, before, after):
    stats = Counter()
    for query, old, new in zip(rows, before, after, strict=True):
        _, target, raw, _ = query
        a, b = (line.rstrip("\n").split("\t") for line in (old, new))
        assert len(a) == len(b) == 8 and tuple(a[:4]) == tuple(b[:4]) == query
        assert a[-1] == b[-1] == "true", ("Undo failed", query)
        first, second = a[5].lower(), b[5].lower()
        stats["total"] += 1
        stats["correct before"] += first == target
        stats["correct after"] += second == target
        if first == second:
            continue
        stats["lost"] += first == target
        stats["new correct"] += second == target
        stats["new wrong"] += second not in (target, raw)
        stats["changed against highlight"] += second != a[4].lower()
        if second != target:
            print("Review", query, first, second)
    print(dict(stats))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--context", action="store_true", help="Stress unrelated prefixes with two errors")
    parser.add_argument("--compare", nargs=2, type=Path, metavar=("BEFORE", "AFTER"))
    args = parser.parse_args()
    rows = queries(args.context)
    if args.compare:
        with args.compare[0].open() as before, args.compare[1].open() as after:
            compare(rows, before, after)
    else:
        for row in rows:
            print(*row, sep="\t")
