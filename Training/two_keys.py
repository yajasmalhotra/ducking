"""Fit the two-letter suggestion model on simulated public sentence prefixes."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import random
import re

from direct import CENTERS
from selection import calibrate
from train import ROOT


def examples(path, train):
    rng = random.Random(246319)
    nearby = {c: [k for k, (u,v) in CENTERS.items() if k != c and (x-u)**2+(y-v)**2 < 1.26]
              for c, (x,y) in CENTERS.items()}
    rows = []
    for line in path.read_text().splitlines():
        bucket = int.from_bytes(sha256(line.lower().encode()).digest()[:4], "little") % 10
        if (bucket >= 2) != train:
            continue
        for phrase in re.split("[^a-z' ]+", line.lower().replace("’", "'")):
            words = re.findall("[a-z]+(?:'[a-z]+)?", phrase)
            for left, word in zip(["_"]+words, words):
                if len(word) > 2:
                    rows.append(("prefix",word,word[:2],left))
                if left == "_" or len(word) not in (2,3) or not word.isalpha():
                    continue
                if len(word) == 3:
                    if rng.random() < .4:
                        i = rng.randrange(2)
                        rows.append(("omission",word,word[:i]+word[i+1:],left))
                elif rng.random() < .3:
                    rows.append(("reversal",word,word[::-1],left))
                else:
                    i = rng.randrange(2)
                    raw = word[:i]+rng.choice(nearby[word[i]])+word[i+1:]
                    rows.append(("neighbor",word,raw,left))
    for row in rng.sample(rows, min(len(rows), 38000 if train else 12000)):
        print(*row, sep="\t")


def fit(path, output):
    data, options = [], []
    with path.open() as source:
        for line in source:
            if line.startswith("option "):
                _, word, x = line.split()
                options.append((word,x))
            else:
                target = line.split("\t")[1]
                data.extend(([int(v)/1000 for v in x.split(",")], int(word == target))
                            for word,x in options)
                options.clear()
    model = json.loads((ROOT/"Engine/context.txt").read_text())
    model["twoKeys"] = calibrate(data,units=12)
    output.write_text(json.dumps(model,separators=(",",":"))+"\n")
    print(len(data), "candidate rows")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["train","test","fit"])
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.mode == "fit":
        if not args.output:
            parser.error("--output is required to fit")
        fit(args.source,args.output)
    else:
        examples(args.source,args.mode == "train")
