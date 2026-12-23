"""Compare short everyday word candidates using public and simulated input."""
import argparse
import json
from pathlib import Path
import random
import re

from selection import calibrate
from timing import motion
from train import ROOT


def simulate(sentences):
    code = (ROOT / "Engine/Predictor.swift").read_text()
    extras = code.split('static let compactWords = Set("""')[1].split('"""')[0].split()
    ranks = (ROOT / "Engine/recognized.txt").read_text().splitlines()
    base = [w for w in ranks if w and not w.startswith("#") and w.isalpha() and 2 <= len(w) <= 5]
    rng = random.Random(543170)
    pool = [(w,"") for w in extras * 65 + base[:240] * 9]
    phrases = []
    for sentence in re.split("[^a-z' ]+",sentences.read_text().lower().replace("’","'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?",sentence)
        for i,w in enumerate(words):
            if i and 2 <= len(w) <= 6:
                phrases.append((w," ".join(words[max(0,i-2):i])))
    extra = set(extras)
    examples = [row for row in phrases if row[0] in extra]
    pool += rng.sample(phrases,8000) + rng.choices(examples,k=5000)
    rng.shuffle(pool)
    for word,prefix in pool:
        letters = word.replace("'","")
        if len(set(letters)) < 2 or not letters.isascii():
            continue
        duration,xy = motion(letters,rng)
        count = len(xy.split()) // 2
        times = " ".join(str(j*duration/(count-1)) for j in range(count))
        print(word,prefix,duration,xy,times,"gesture",sep="\t")


def pairs(path):
    pending = []
    for line in path.open():
        f = line.strip().split("\t")
        if f[0] == "compare" and len(f) == 4:
            x = [int(n)/1000 for n in f[3].split(",")]
            if len(x) != 62:
                raise ValueError("Expected 62 inputs")
            pending.append((f[1],f[2],x))
        elif len(f) == 4:
            if f[0] == "gesture":
                for a,b,x in pending:
                    if f[1] in (a,b):
                        yield x, int(f[1] == b)
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", type=Path)
    parser.add_argument("--install", type=Path)
    parser.add_argument("logs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    elif args.install and args.logs:
        rows = [row for path in args.logs for row in pairs(path)]
        print(len(rows), "examples,", sum(y for _, y in rows), "preferred alternatives")
        context = json.loads(args.install.read_text())
        context["phrasing"] = calibrate(rows, units=16)
        args.install.write_text(json.dumps(context, separators=(",", ":")) + "\n")
    else:
        parser.error("supply --simulate or --install and the offline comparison logs")
