"""Learn the motion difference between fast sweeps and release slips."""
import argparse
import math
import random
import sys

from selection import calibrate


def simulate():
    rng = random.Random(393019)
    for _ in range(21000):
        # Match endpoints, total duration and nominal sample rate within each pair.
        dt = rng.uniform(.035, .125)
        n = round(dt*rng.choice([60, 80, 90, 120, 144, 180]))
        if n < 3:
            continue
        start = [rng.uniform(1, 9), rng.uniform(.4, 2.6)]
        length = rng.uniform(.5, rng.choice([1.45, 2.0, 4.5, 7]))
        angle = rng.uniform(0, 2*math.pi)
        dx, dy = math.cos(angle)*length, math.sin(angle)*length
        bend = rng.uniform(-.22, .22)
        noise = rng.uniform(.004, .045)
        for swipe in [False, True]:
            # Vary takeoff, speed, braking and sensor cadence independently
            # of the evaluation generator. Include paths with no idle events.
            delay = rng.uniform(0, .20) if swipe else rng.uniform(.18, .93)
            power = rng.uniform(.67, 1.5) if swipe else rng.uniform(.75, 2.6)
            braking = rng.uniform(.65, 1.12)
            points, times = [], []
            for i in range(n+1):
                t = (i+(rng.uniform(-.25,.25) if 0 < i < n else 0))/n
                s = max(0, (t-delay)/(1-delay))**power
                if swipe:
                    ease = s*s*(3-2*s)
                    s += (ease-s)*braking
                if 0 < t < delay and rng.random() < .5:
                    continue
                arc = 4*s*(1-s)*bend/length
                for value in (start[0]+dx*s+dy*arc, start[1]+dy*s-dx*arc):
                    jitter = rng.gauss(0, noise) if 0 < i < n else 0
                    points.append(f"{value+jitter:.5f}")
                times.append(f"{dt*t:.5f}")
            print("a", "", dt, " ".join(points), " ".join(times),
                  "short" if swipe else "release", sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", action="store_true")
    args = parser.parse_args()
    if args.simulate:
        simulate()
    else:
        rows = []
        for line in sys.stdin:
            kind, *values = line.split()
            rows.append(([float(x) for x in values], int(kind=="short")))
        print(len(rows), "examples", file=sys.stderr)
        net = calibrate(rows, units=8)
        print("    private static let fastBias = %.8g" % net["bias"])
        print("    private static let fastWeights: [[Double]] = [")
        for row in net["weights"]:
            print("        ["+",".join("%.8g" % v for v in row)+"],")
        print("    ]")
