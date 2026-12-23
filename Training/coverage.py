"""Train the second-chance swipe selector on offline Intent replay output."""
import argparse
import json
import math
from pathlib import Path

from selection import calibrate
from train import ROOT


def examples(path, ranks):
    pending = None
    for line in path.open():
        fields = line.rstrip().split("\t")
        if len(fields) != 4:
            continue
        if fields[0] == "reserve":
            _, first, other, scores = fields
            features = [int(i) / 1000 for i in scores.split(",")]
            if len(features) != 44:
                raise ValueError("Expected 44 gesture and word features")
            rank = ranks.get(other, 65000)
            features.append(math.log(65536 / (rank + 1)))
            pending = first, other, features
            continue
        if pending and fields[0] == "gesture":
            first, other, x = pending
            target = fields[1]
            if x[3] - x[4] < 1.9 and target in (first, other):
                yield x, int(target == other)
        pending = None


def simulate():
    """Sample both sides of the four-letter subtitle frequency threshold."""
    import random
    from timing import motion
    rng = random.Random(82751)
    lines = (ROOT / "Engine/recognized.txt").read_text().splitlines()
    ranked = [w for w in lines if w and not w.startswith("#")]
    def pool(words):
        return [w for w in words if len(w) == 4 and len(set(w)) >= 2 and w.isascii() and w.isalpha()]
    typical = pool(ranked[:4000])
    compact = pool(ranked[4000:19500])
    words = typical * 6 + compact * 2
    rng.shuffle(words)
    for word in words:
        duration, xy = motion(word, rng)
        n = len(xy.split()) // 2
        if n < 6:
            continue
        times = " ".join(str(i * duration / (n-1)) for i in range(n))
        print(word, "", duration, xy, times, "gesture", sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="*")
    parser.add_argument("--simulate", action="store_true")
    parser.add_argument("--install", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate()
        raise SystemExit
    if not args.logs or not args.install:
        parser.error("pass --simulate or supply logs and --install")
    lines = (ROOT / "Engine/recognized.txt").read_text().splitlines()
    vocabulary = [w for w in lines if w and not w.startswith("#")]
    ranks = {w: i for i, w in enumerate(vocabulary)}
    rows = [r for path in args.logs for r in examples(path, ranks)]
    print(len(rows), "comparisons,", sum(label for _, label in rows), "recoveries")
    context = json.loads(args.install.read_text())
    context["recovery"] = calibrate(rows)
    args.install.write_text(json.dumps(context, separators=(",", ":")) + "\n")
