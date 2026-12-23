"""Create independent calibration motions, including fast, low-rate swipes."""
import argparse
from pathlib import Path
from random import Random

from timing import motion
from train import ROOT


def examples(sentences):
    rng = Random(852088)
    words = [w for w in (ROOT/"Engine"/"recognized.txt").read_text().splitlines()
             if w.isascii() and w.isalpha() and 5 <= len(w) <= 13 and len(set(w)) > 1]
    public = []
    for row in sentences.read_text().lower().splitlines():
        window = []
        for word in row.split():
            if word.isascii() and word.isalpha():
                if 2 <= len(word) <= 13 and len(set(word)) > 1:
                    public.append((word, " ".join(window[-2:])))
                window.append(word)
            else:
                window.clear()
    pool = rng.sample(public, 12000)+[(w, "") for w in words[:10000]]
    rng.shuffle(pool)
    for word, prefix in pool:
        duration, xy = motion(word, rng)
        points = xy.split()
        samples = list(zip(points[::2], points[1::2]))
        step = rng.choice([1, 2, 2, 3])
        points = samples[:-1:step]+samples[-1:]
        if rng.random() < .25:
            i = rng.randrange(len(points))
            points[i:i] = [points[i]]*rng.randint(1, 5)
        xy = " ".join(v for pair in points for v in pair)
        times = " ".join(str(i*duration/(len(points)-1)) for i in range(len(points)))
        print(word, prefix, duration, xy, times, "gesture", sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sentences", type=Path)
    examples(parser.parse_args().sentences)
