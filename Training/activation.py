"""Fit the on-device tap vs short swipe decision from simulated movements."""
import argparse
import math
import random
import sys

from direct import simulate
from timing import motion
from selection import calibrate


def tap(rng, kind):
    # A tap may travel across an entire key at release. Include both smooth
    # and accelerating slips, drifting taps and rolls back toward the origin.
    duration = rng.uniform(.052, .28)
    n = round(duration*rng.choice([60, 80, 90, 120, 144])) + 1
    angle = rng.random()*math.tau
    start = (rng.uniform(1, 9), rng.uniform(.4, 2.6))
    span = rng.uniform(.35, 1.65) if kind == "release" else rng.uniform(.28, .89)
    fraction = min(1, rng.uniform(.009, .078)/duration)
    power = rng.uniform(.7, 2.0)
    noise = rng.uniform(.004, .041)
    curve = rng.gauss(0, .09)
    points = []
    for j in range(n):
        t = j/(n-1)
        if kind == "release":
            phase = max(0, 1-(1-t)/fraction)**power
        elif kind == "rock":
            phase = math.sin(math.pi*t)**power
        else:
            phase = t**power
        for v, direction, side, limit in zip(start, (math.cos(angle), math.sin(angle)),
                                             (-math.sin(angle), math.cos(angle)), (10, 3)):
            pos = v + span*phase*direction + side*curve*4*phase*(1-phase) + rng.gauss(0, noise)
            points.append(f"{min(limit, max(0, pos)):.5f}")
    return duration, " ".join(points)


def samples():
    rng = random.Random(73531)
    pairs = "we as ok ik hi uh fr ed re jk er ty aw de".split()
    turns = "red dad was did eye ask saw oil pop sad pop lol try fed sew dew see the".split()
    for _ in range(10000):
        word = rng.choice(pairs)
        dt, coords = simulate(rng, word).split("\t")
        yield "short", word, float(dt), coords
        word = rng.choice(pairs+turns)
        yield "short", word, *motion(word, rng)
        for kind in ("release", "drift", "rock"):
            yield kind, "a", *tap(rng, kind)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", action="store_true")
    args = parser.parse_args()
    if args.simulate:
        for kind, word, duration, xy in samples():
            count = len(xy.split())//2
            ts = " ".join(str(j*duration/(count-1)) for j in range(count))
            print(word, "", duration, xy, ts, kind, sep="\t")
    else:
        data = []
        for line in sys.stdin:
            kind, *values = line.split()
            data.append(([float(x) for x in values], int(kind == "short")))
        print(len(data), "training rows", file=sys.stderr)
        net = calibrate(data, units=8)
        print("    private static let bias = %.8g" % net["bias"])
        print("    private static let weights: [[Double]] = [")
        for row in net["weights"]:
            print("        [" + ",".join("%.8g" % v for v in row) + "],")
        print("    ]")
