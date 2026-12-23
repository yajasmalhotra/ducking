"""Pair a deliberate short sweep with a tap slipping to the very same point."""
import argparse
from math import pi, sin
from random import Random

from contrast import keys
from intent import emit


def pair(rng, word, short, still):
    a, b = (keys[key] for key in word)
    dx, dy = b[0]-a[0], b[1]-a[1]
    x, y = rng.uniform(-.16,.16), rng.uniform(-.14,.14)
    scale = rng.uniform(.48,.80) if short else rng.uniform(.84,1.23)
    start = (a[0]+x+.5*(1-scale)*dx, a[1]+y+.5*(1-scale)*dy)
    end = (b[0]+x-.5*(1-scale)*dx, b[1]+y-.5*(1-scale)*dy)
    total = rng.uniform(.108,.218)
    release = rng.uniform(.018,.065)/total
    bow = rng.uniform(-.095,.095)
    samples = round(total*rng.choice([60,80,120]))
    for slip in [False, True]:
        positions = []
        for j in range(1,samples):
            t = j/samples
            if slip:
                if still and t <= 1-release:
                    positions.append(start)
                    continue
                u = max(0,1-(1-t)/release)**1.2
            else:
                # Smoothstep with no stop at the midpoint.
                u = t*t*(3-2*t)
            curve = bow*sin(pi*u)
            positions.append((start[0]+dx*scale*u-dy*curve+rng.gauss(0,.012),
                              start[1]+dy*scale*u+dx*curve+rng.gauss(0,.012)))
        emit(word[0] if slip else word, total, [start, *positions, end],
             "release" if slip else "short")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--still", action="store_true")
    parser.add_argument("--seed", type=int, default=665210)
    args = parser.parse_args()
    seed = args.seed
    for length in (False, True):
        for i, word in enumerate(["we", "as", "ok", "ik", "hi"]):
            for trial in range(200):
                pair(Random(seed+int(length)*3000+i*500+trial), word, length, args.still)
