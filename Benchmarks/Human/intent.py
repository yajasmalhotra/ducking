"""Stress deliberate short strokes and accidental movement. All coordinates in key units."""
import math
from random import Random
import sys

from contrast import keys, swipe


def emit(word, duration, points, kind):
    n = len(points)
    xy = " ".join(f"{v:.5f}" for pair in points for v in pair)
    times = " ".join(f"{i*duration/(n-1):.5f}" for i in range(n))
    print(word, "", duration, xy, times, kind, sep="\t")


def controls(rng, kind):
    word = rng.choice("asdfghjklertyuio")
    x, y = keys[word]
    x += rng.uniform(-.35, .35)
    y += rng.uniform(-.35, .35)
    angle = rng.uniform(-math.pi, math.pi)
    duration = rng.uniform(.055, .19)
    rate = rng.choice([60, 90, 120])
    n = round(duration * rate) + 1
    span = rng.uniform(.45, 1.45)
    release = rng.uniform(.008, .06) if kind == "release" else 0
    points = []
    # Stress cases, deliberately exaggerated to cross key boundaries.
    for i in range(n):
        t = i / (n-1)
        if kind == "slip":
            # Movement concentrated in the last 1–3 samples.
            phase = max(0, 1-(n-1-i)/3)**1.6
        elif kind == "release":
            phase = max(0, 1-(1-t)*duration/release)
        elif kind == "rock":
            # Roll forward then back onto the original key.
            phase = math.sin(math.pi*t)**2 * .76
        elif kind == "drift":
            # Smooth sub-key drift. Hard to distinguish from a short sweep.
            phase = t * .52
        else:
            # A second contact or an unfinished tapped word.
            phase = t
        r = span * phase
        points.append((x+math.cos(angle)*r+rng.gauss(0, .025),
                       y+math.sin(angle)*r+rng.gauss(0, .025)))
    emit(word, duration, points, kind)


def main(split):
    seed = {"dev": 873043, "check": 911207}[split]
    rng = Random(seed)
    for kind in ["slip", "rock", "drift", "overlap", "midword"]:
        for _ in range(1000):
            controls(rng, kind)
    for _ in range(1000):
        controls(rng, "release")
    for index, word in enumerate("we as in ok ik hi on no he me go so it oh up is by at to of".split()):
        for j in range(100):
            duration, line = swipe(word, seed+index*181+j)
            vals = list(map(float, line.split()))
            points = list(zip(vals[::2], vals[1::2]))
            emit(word, duration, points, "short")


if __name__ == "__main__":
    main(sys.argv[1])
