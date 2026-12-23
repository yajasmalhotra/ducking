"""Learn how to compare a typed spelling with the top swipe result."""
from pathlib import Path
import argparse
import random
import sys

import numpy as np

root = Path(__file__).resolve().parents[1]


def generate():
    sys.path.insert(0, str(root / "Benchmarks" / "Human"))
    from sequence import gesture
    from contrast import keys, swipe

    rng = random.Random(667201)
    words = [w for w in (root / "Engine" / "recognized.txt").read_text().splitlines()
             if w.isalpha() and w.isascii() and w.islower() and 5 <= len(w) <= 13][:6000]
    for word in words:
        # Invent a related product name, clipped form or adjacent spelling.
        pos = rng.randrange(len(word))
        near = [c for c, (x,y) in keys.items() if 0 < (x-keys[word[pos]][0])**2 + (y-keys[word[pos]][1])**2 < 1.6]
        name = rng.choice([word[:pos]+rng.choice(near)+word[pos+1:],
                           word[:pos]+rng.choice("aeioulnrst")+word[pos:],
                           word[:-1]+rng.choice(["ly","ify","io","sy","r","en","ix"]),
                           word[:rng.randrange(3,len(word))]+rng.choice(words)[-4:]])
        if len(set(name)) < 4:
            continue
        for target, label in [(name,"correct"), (name,"positive"), (word,"negative")]:
            if rng.randrange(2):
                motion = gesture(target,rng,bool(rng.randrange(2)))
            else:
                duration, xy = swipe(target,rng.randrange(10000000))
                n = len(xy.split())//2
                motion = duration, xy, " ".join(f"{i*duration/(n-1):.6f}" for i in range(n))
            print(target, "", *motion, "gesture", label, sep="\t")


def rows(path):
    pending = None
    for line in path.open():
        if line.startswith("typed\t"):
            _,name,word,x = line.split()
            pending = name,word,np.fromstring(x,sep=",") / 1000
        elif pending is not None:
            name,word,x = pending
            pending = None
            kind,target,*_ = line.split()
            if target in (name,word) and len(word) >= 4:
                yield x, int(target == name)


def train(path):
    x,y = map(np.array,zip(*rows(path)))
    print(len(y), "comparisons,", y.sum(), "name gestures")
    mean,scale = x.mean(axis=0), x.std(axis=0)
    x = np.column_stack((np.ones(len(y)),(x-mean)/scale))
    w = np.zeros(x.shape[1])
    for _ in range(30):
        p = 1 / (1 + np.exp(-(x @ w)))
        gradient = x.T @ (p-y) + w
        hessian = (x.T * (p*(1-p))) @ x + np.eye(len(w))
        w -= np.linalg.solve(hessian,gradient)
    w[1:] /= scale
    w[0] -= mean @ w[1:]
    print(", ".join(f"{v:.6f}" for v in w))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fit", type=Path)
    args = parser.parse_args()
    if args.fit:
        train(args.fit)
    else:
        generate()
