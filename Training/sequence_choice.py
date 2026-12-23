"""Calibrate CTC against the keyboard's leading word on separate gestures."""
import argparse
import json
from pathlib import Path

from selection import calibrate


def comparisons(path):
    pending = []
    for line in path.open():
        f = line.rstrip("\n").split("\t")
        if f[0] == "ctc":
            x = [int(n)/1000 for n in f[3].split(",")]
            assert len(x) == 38
            pending.append((f[1], f[2], x))
        elif len(f) == 5:
            if f[0] == "gesture":
                for a, b, x in pending:
                    if f[3] == a and f[1] in (a, b):
                        yield x, int(f[1] == b)
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("context", type=Path)
    parser.add_argument("layers", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    rows = [row for path in args.logs for row in comparisons(path)]
    print(len(rows), "comparisons,", sum(y for _, y in rows), "preferred alternatives")
    context = json.loads(args.context.read_text())
    context["sequence"] = json.loads(args.layers.read_text())
    context["sequenceChoice"] = calibrate(rows, units=12)
    args.output.write_text(json.dumps(context, separators=(",", ":")) + "\n")
