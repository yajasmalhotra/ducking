"""Fit a second opinion on turns using human calibration and simulated strokes."""
import argparse
import json
from pathlib import Path

from selection import calibrate


def comparisons(path):
    pending = []
    for line in path.open():
        row = line.rstrip("\n").split("\t")
        if row[0] == "turn" and len(row) == 4:
            x = [int(n)/1000 for n in row[3].split(",")]
            assert len(x) == 56
            pending.append((row[1], row[2], x))
        elif len(row) == 5:
            if row[0] == "gesture":
                for lead, other, x in pending:
                    if lead == row[3] and row[1] in (lead, other):
                        yield x, int(row[1] == other)
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("context", type=Path)
    parser.add_argument("layers", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("logs", nargs="*", type=Path)
    args = parser.parse_args()
    context = json.loads(args.context.read_text())
    context["temporal"] = json.loads(args.layers.read_text())
    context.pop("turnChoice", None)
    if args.logs:
        examples = [row for path in args.logs for row in comparisons(path)]
        print(len(examples), "comparisons,", sum(y for _, y in examples), "preferred alternatives")
        context["turnChoice"] = calibrate(examples, units=12)
    args.output.write_text(json.dumps(context, separators=(",", ":")) + "\n")
