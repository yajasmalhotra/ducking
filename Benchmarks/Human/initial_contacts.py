"""Probe small initial-key offsets, then merge the replay for mobile.py."""
import argparse
from math import dist
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("centered", type=Path, help="Contextual Space.swift output with --record-highlight")
parser.add_argument("replay", nargs="?", type=Path, help="Results from generated coordinates")
args = parser.parse_args()

centers = {c: (x + (11-len(row))/2, y + .5)
           for y, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
           for x, c in enumerate(row)}

# Pick the direction using only the visible suggestion. Never use the label.
replay = iter(args.replay.read_text().splitlines()) if args.replay else None
for line in args.centered.read_text().splitlines():
    fields = line.split("\t")
    tag, blank, raw, previous, highlight, output, middle, undo = fields
    assert tag == "mobile" and blank == "_" and undo == "true"
    if (len(raw) >= 6 and raw != middle and raw[1:] == middle[1:] and middle[0] in centers
            and dist(centers[raw[0]], centers[middle[0]]) <= 1.2):
        points = [f"{x + .07*(y-x):.4f}" for a, b in zip(raw, middle)
                  for x, y in zip(centers[a], centers[b])]
        query = fields[:4] + [",".join(points)]
        if replay is None:
            print(*query, sep="\t")
            continue
        result = next(replay).split("\t")
        assert result[:-4] == query and result[-1] == "true"
        fields = fields[:4] + result[-4:]
    if replay is not None:
        print(*fields, sep="\t")
if replay is not None:
    assert next(replay, None) is None
