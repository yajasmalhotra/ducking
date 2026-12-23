"""Compare intentional drags with late slips using irregular sampling."""
import argparse
from math import hypot
from random import Random

from contrast import keys


PHRASES = ("can we", "say hi", "instead of", "go to", "let me", "in my",
           "what if", "think of", "that is", "ask us", "here it", "turn on")


def pair(rng, phrase):
    prefix, word = phrase.split()
    a, b = [(x + rng.gauss(0, .18), y + rng.gauss(0, .13)) for x, y in map(keys.get, word)]
    duration = rng.uniform(.04, .135)
    n = max(3, round(duration * rng.choice([60, 80, 90, 120, 144, 180])))
    times = [0] + [(i + rng.uniform(-.24, .24)) / n for i in range(1, n)] + [1]
    dx, dy = b[0] - a[0], b[1] - a[1]
    distance = hypot(dx, dy)
    curve = rng.uniform(-.2, .2)
    for slip in (False, True):
        # Integrate a trapezoidal speed profile. Both paths share duration,
        # endpoints, sensor times and bend. Only the drag brakes before lift.
        onset = rng.uniform(.4, .9) if slip else rng.uniform(0, .32)
        accel = rng.uniform(.08, .9)
        brake = rng.uniform(.05, .48) if not slip else 0
        accel = min(accel, 1 - brake)
        peak = 1 / (1 - (accel + brake) / 2)
        noise = rng.uniform(.003, .03)
        points = []
        for t in times:
            u = max(0, (t - onset) / (1 - onset))
            if u < accel:
                v = peak * u * u / (2 * accel)
            elif u <= 1 - brake:
                v = peak * (u - accel / 2)
            else:
                v = 1 - peak * (1 - u)**2 / (2 * brake)
            arc = 4 * v * (1 - v) * curve
            x = a[0] + v * dx - arc * dy / distance
            y = a[1] + v * dy + arc * dx / distance
            if 0 < t < 1:
                x += rng.gauss(0, noise)
                y += rng.gauss(0, noise)
            points.append(f"{x:.5f} {y:.5f}")
        print(word[0] if slip else word, prefix, duration, " ".join(points),
              " ".join(f"{t * duration:.6f}" for t in times),
              "release" if slip else "short", sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=942177)
    args = parser.parse_args()
    rng = Random(args.seed)
    for phrase in PHRASES:
        for _ in range(800):
            pair(rng, phrase)
