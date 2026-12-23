"""Fit the small lift-time classifier on simulated swipes, holds and slips."""
import argparse
import random
import sys

import activation
import fast
from selection import calibrate


def simulate():
    # Reuse the fast generator's matched contacts. Give a second set
    # irregular sampling and longer contacts, including smooth tap drift.
    fast.simulate()
    rng = random.Random(814561)
    for kind,word,duration,xy in activation.samples():
        points = xy.split()
        n = len(points)//2
        times = [(j+(rng.uniform(-.24,.24) if 0 < j < n-1 else 0))*duration/(n-1)
                 for j in range(n)]
        print(word,"",duration,xy," ".join(f"{t:.6f}" for t in times),kind,sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate",action="store_true")
    args = parser.parse_args()
    if args.simulate:
        simulate()
    else:
        rows = []
        for line in sys.stdin:
            kind,*x = line.split()
            assert len(x) == 15
            rows.append(([float(v) for v in x],int(kind == "short")))
        print(len(rows),"samples",sum(y for _,y in rows),"swipes",file=sys.stderr)
        net = calibrate(rows,units=8)
        print("    private static let phaseBias = %.8g" % net["bias"])
        print("    private static let phaseWeights: [[Double]] = [")
        for row in net["weights"]:
            print("        ["+",".join("%.8g" % v for v in row)+"],")
        print("    ]")
