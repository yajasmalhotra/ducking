"""Replay a recorded path at a shorter duration and limited sampling frequency."""
import argparse
from random import Random
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--seed", type=int, default=774057)
args = parser.parse_args()
rng = Random(args.seed)
for line in sys.stdin:
    fields = line.rstrip("\n").split("\t")
    if len(fields) < 6 or fields[5] != "gesture":
        continue
    t = list(map(float, fields[4].split()))
    xy = fields[3].split()
    if len(t) < 2 or t[-1] <= 0 or len(xy) != 2*len(t):
        continue
    hz = rng.choice((60, 90, 120))
    scale = rng.uniform(0.21, 0.52)
    keep = [0]
    for i in range(1, len(t)-1):
        if (t[i]-t[keep[-1]]) * scale * hz >= 1:
            keep.append(i)
    keep.append(len(t)-1)
    times = " ".join(f"{t[i]*scale:.6f}" for i in keep)
    coords = " ".join(v for i in keep for v in xy[2*i:2*i+2])
    print(*fields[:2], t[-1]*scale, coords, times, "gesture", hz, sep="\t")
