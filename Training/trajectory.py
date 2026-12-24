"""Fit the lift-time trajectory model on the phase simulator's filtered rows."""
import sys

from selection import calibrate


if __name__ == "__main__":
    data = []
    for line in sys.stdin:
        kind, *values = line.split()
        assert len(values) == 21
        data.append(([float(x) for x in values], int(kind == "short")))
    print(len(data), "rows,", sum(y for _, y in data), "positive", file=sys.stderr)
    model = calibrate(data, units=12)
    print("    private static let trajectoryBias = %.8g" % model["bias"])
    print("    private static let trajectoryWeights: [[Double]] = [")
    for row in model["weights"]:
        print("        [" + ",".join("%.8g" % v for v in row) + "],")
    print("    ]")
