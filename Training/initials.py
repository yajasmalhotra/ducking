"""Learn shape evidence for a short form retrieved by conversational context."""
import argparse
import json
from pathlib import Path
import random
import re

import numpy as np

from direct import CENTERS
from recognition import spelling
from selection import calibrate
from timing import motion
from train import conversational, ROOT


def path(word):
    keys = np.array([CENTERS[c] for c in spelling(word)])
    axis = np.cumsum(np.r_[0, np.linalg.norm(np.diff(keys, axis=0), axis=1)])
    t = np.linspace(0, axis[-1], 12)
    return np.stack([np.interp(t, axis, a) for a in keys.T], axis=1)


def simulate():
    source = (ROOT/"Engine/Predictor.swift").read_text()
    cues = {}
    for name in ("acronymCues", "weakCues"):
        table = source.split("static let "+name+":")[1].split("\n    ]")[0]
        for cue, row in re.findall(r'"([a-z ]+)":\[([^\]]+)\]', table):
            for term in re.findall(r'"([a-z]+)"', row):
                cues.setdefault(term, []).append(cue)
    rng = random.Random(495612)
    words = sorted(set(w for w in conversational() if w.isalpha() and len(spelling(w)) >= 2))
    shapes = np.array([path(w) for w in words])
    for term, prefixes in sorted(cues.items()):
        error = np.linalg.norm(shapes-path(term), axis=2)
        distance = error.mean(axis=1) + 0.3*(error[:,0]+error[:,-1])
        rivals = [words[i] for i in distance.argsort() if spelling(words[i]) != spelling(term)][:18]
        for i in range(600):
            if i % 3 == 0:
                target = term
            else:
                target = rivals[int(len(rivals)*rng.random()**2)]
            duration, xy = motion(target, rng)
            count = len(xy.split())//2
            times = " ".join(str(j*duration/(count-1)) for j in range(count))
            print(target, rng.choice(prefixes), duration, xy, times, "sample", sep="\t")


def rows(log):
    batch = []
    for line in log.open():
        fields = line.split("\t")
        if fields[0] == "initial":
            batch.append(fields)
        elif fields[0] == "sample":
            for _, candidate, winner, data in batch:
                target = fields[1]
                values = [int(v)/1000 for v in data.split(",")]
                if len(values) != 72:
                    raise ValueError("Unexpected feature count")
                # Include ambiguous negatives even when the normal
                # decoder also missed the requested everyday spelling.
                yield values, int(target == candidate)
            batch.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", action="store_true")
    parser.add_argument("--log", type=Path)
    parser.add_argument("--context", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate()
    elif args.log and args.context and args.output:
        examples = list(rows(args.log))
        print(len(examples), "comparisons,", sum(y for _, y in examples), "positive")
        model = json.loads(args.context.read_text())
        model["initials"] = calibrate(examples, units=12)
        args.output.write_text(json.dumps(model, separators=(",", ":"))+"\n")
    else:
        parser.error("Choose --simulate or provide --log, --context and --output")
