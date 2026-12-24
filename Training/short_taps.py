"""Simulate competing short repairs or fit a small candidate scorer."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import random
import re

from direct import CENTERS
from selection import calibrate
from train import ROOT


def generate(path, split, seed):
    rng = random.Random(seed)
    examples = []
    for line in path.read_text().splitlines():
        # Split complete sentences before sampling or generating any taps.
        n = int.from_bytes(sha256(line.lower().encode()).digest()[:4], "little") % 10
        if split != ("test" if n == 0 else "dev" if n == 1 else "train"):
            continue
        for phrase in re.split("[^a-z' ]+", line.lower().replace("’", "'")):
            words = re.findall("[a-z]+(?:'[a-z]+)?", phrase)
            for left, word in zip(["_"]+words, words):
                if 3 <= len(word) <= 5 and word.isalpha():
                    examples.append((left, word))
    neighbors = {c: [k for k, (u,v) in CENTERS.items() if k != c and (x-u)**2+(y-v)**2 < 1.26]
                 for c, (x,y) in CENTERS.items()}

    def mutate(word, kind):
        i = rng.randrange(len(word))
        c = word[i]
        k = rng.choice(neighbors[c])
        if kind == "neighbor":
            return word[:i]+k+word[i+1:], i
        if kind == "swap":
            i = min(i,len(word)-2)
            return word[:i]+word[i+1]+word[i]+word[i+2:], None
        if kind == "omit":
            return word[:i]+word[i+1:], None
        if kind == "extra":
            if training:
                # Taps can spill across either end of a word. Also include
                # keys above Space and unrelated two-thumb intrusions.
                side = rng.randrange(4)
                if side == 1:
                    i += 1
                elif side == 2:
                    i = rng.choice([0,len(word)])
                    k = rng.choice("zxcvbnm")
                elif side == 3:
                    i = rng.randrange(len(word)+1)
                    k = rng.choice(list(CENTERS))
            return word[:i]+k+word[i:], None
        return word[:i]+c+word[i:], None

    def contacts(raw, target, slip=None):
        coords = []
        for i,c in enumerate(raw):
            x,y = CENTERS[c]
            if i == slip:
                u,v = CENTERS[target[i]]
                amount = rng.uniform(.15,.49)
                x += (u-x)*amount
                y += (v-y)*amount
            else:
                x += max(-.38,min(.38,rng.gauss(0,.14)))
                y += max(-.38,min(.38,rng.gauss(0,.14)))
            coords.extend([x,y])
        return ",".join(f"{v:.3f}" for v in coords)

    training = split == "train"
    for left,target in rng.sample(examples, min(len(examples), 60000 if training else 6000)):
        kind = rng.choice(["neighbor"]*4 + ["swap"]*2 + ["omit","extra","repeat"])
        raw, slip = mutate(target, kind)
        if raw == target or not 3 <= len(raw) <= 5:
            continue
        if training and rng.random() < .09:
            raw,_ = mutate(raw,rng.choice(["swap","neighbor","repeat","omit"]))
            slip = None
            if raw == target or not 3 <= len(raw) <= 5:
                continue
        if rng.random() < .15:
            left = "_"
        if not training or rng.random() < .4:
            print(kind, target, raw, left, sep="\t")
            if training:
                continue
        print(kind+"-motion", target, raw, left, contacts(raw,target,slip), sep="\t")
        if not training:
            print("clean-motion",target,target,left,contacts(target,target),sep="\t")
            mixed,_ = mutate(raw,rng.choice(["swap","neighbor","repeat","omit"]))
            if mixed != target and mixed != raw and 3 <= len(mixed) <= 5:
                print("mixed",target,mixed,left,contacts(mixed,mixed),sep="\t")


def fit(features, output):
    rows, candidates = [], []
    with features.open() as source:
        for line in source:
            if line.startswith("candidate "):
                _, word, values = line.split()
                candidates.append((word,values))
            else:
                target = line.split("\t")[1]
                rows.extend(([float(v) for v in values.split(",")], int(word == target))
                            for word,values in candidates)
                candidates.clear()
    model = json.loads((ROOT/"Engine/context.txt").read_text())
    model["shortTaps"] = calibrate(rows,units=12)
    output.write_text(json.dumps(model,separators=(",",":"))+"\n")
    print(len(rows), "candidates")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["train","dev","test","fit"])
    parser.add_argument("source", type=Path)
    parser.add_argument("--seed", type=int, default=486109)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.mode == "fit":
        if not args.output:
            parser.error("--output is required to fit")
        fit(args.source,args.output)
    else:
        generate(args.source,args.mode,args.seed)
