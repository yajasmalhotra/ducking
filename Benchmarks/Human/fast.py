"""Match endpoints and hold time across a fast sweep and a slipping tap."""
import argparse
import math
from random import Random

from contrast import keys
from intent import emit

PHRASES = ("say hi", "as soon as", "can we", "it's ok", "yeah ik", "yeah ig",
           "what if", "one of", "here it", "that is", "go to", "log in",
           "turn on", "let me", "with us", "help my")


def pair(rng, phrase, stationary):
    cue, word = phrase.rsplit(" ", 1)
    a, b = (keys[c] for c in word)
    offset = rng.gauss(0, .15), rng.gauss(0, .12)
    shrink = rng.uniform(-.06, .18)
    start = [u+e+rng.gauss(0, .13) for u, e in zip(a, offset)]
    end = [v+e+(u-v)*shrink+rng.gauss(0, .16) for u, v, e in zip(a, b, offset)]
    duration = rng.uniform(.038, .114)
    count = round(duration*rng.choice([60, 90, 120, 144]))
    dx, dy = end[0]-start[0], end[1]-start[1]
    bow = rng.uniform(-.12, .12)
    onset = rng.uniform(.30, .85)
    ease = rng.uniform(.72, 1.6)
    # Generate both contacts with the same sensor noise. A missed motion
    # sample after a stationary press is common at lower sampling rates.
    phases = [j/count for j in range(1, count)]
    noise = [(rng.gauss(0, .017), rng.gauss(0, .017)) for _ in phases]
    for slip in [False, True]:
        path = [start]
        for t, (x, y) in zip(phases, noise):
            if slip:
                u = max(0, (t-onset)/(1-onset))**ease
                if stationary and u == 0:
                    path.append(start)
                    continue
            else:
                u = .5-.5*math.cos(math.pi*t**ease)
            bend = bow*math.sin(math.pi*u)
            path.append((start[0]+dx*u-dy*bend+x, start[1]+dy*u+dx*bend+y))
        path.append(end)
        emit(word[0] if slip else word, duration, path, "release" if slip else "short", cue)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=461651)
    parser.add_argument("--still", action="store_true")
    args = parser.parse_args()
    rng = Random(args.seed)
    for phrase in PHRASES:
        for _ in range(200):
            pair(rng, phrase, args.still)
