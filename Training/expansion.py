"""Learn how much motion evidence a long, low-frequency word needs."""
import argparse
import json
from pathlib import Path
import random

from detail import entries
from selection import calibrate
from timing import motion
from train import ROOT


def simulate(source):
    rng = random.Random(370806)
    extra = [w for w,_ in entries(source)]
    everyday = (ROOT/"Engine/recognized.txt").read_text().splitlines()
    terms = (ROOT/"Engine/terms.txt").read_text().lower().split()
    familiar = [w for w in everyday[:8000]+terms*5 if w.isascii() and w.isalpha() and len(w)>=4]
    prompts = rng.sample(extra,3000)+rng.choices(familiar,k=11000)
    rng.shuffle(prompts)
    for word in prompts:
        if len(set(word)) < 2:
            continue
        duration,xy = motion(word,rng)
        count = len(xy.split())//2
        times = " ".join(str(j*duration/(count-1)) for j in range(count))
        print(word,"",duration,xy,times,"gesture",sep="\t")


def comparisons(path):
    pending = []
    for line in path.open():
        f = line.rstrip().split("\t")
        if f[0] == "detail":
            x = [int(n)/1000 for n in f[3].split(",")]
            if len(x) != 44:
                raise ValueError("Expected 44 features")
            pending.append((f[1],f[2],x))
        elif len(f)==4:
            if f[0] == "gesture":
                for a,b,x in pending:
                    if f[1] in (a,b):
                        yield x,int(f[1]==b)
            pending.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate",type=Path)
    parser.add_argument("--install",type=Path)
    parser.add_argument("logs",type=Path,nargs="*")
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    elif args.logs and args.install:
        rows = [item for path in args.logs for item in comparisons(path)]
        print(len(rows),"comparisons,",sum(y for _,y in rows),"wins for extended vocabulary")
        context = json.loads(args.install.read_text())
        context["detail"] = calibrate(rows,units=12)
        args.install.write_text(json.dumps(context,separators=(",",":"))+"\n")
    else:
        parser.error("provide --simulate or supply --install and training comparison logs")
