"""Train the two-key swipe comparison on public and generated motions."""
import argparse
import json
from pathlib import Path
from random import Random

from context import sentences
from direct import simulate
from selection import calibrate
from timing import motion

WORDS = "hi go no it is up us if in on to do me we he be my so by at ok oh of as am or an ya yo ig rn fr ik ah um id ai tv dm".split()


def generate(path):
    rng = Random(74153)
    phrases = [(word, " ".join(row[max(0,i-2):i]))
               for row in sentences(path) for i,word in enumerate(row)
               if word in WORDS]
    rows = rng.sample(phrases, 26000)
    # Mix sentence starts and deliberately unhelpful prefixes so the
    # classifier can learn shortcuts as well as formal readings.
    cues = "maybe fine hey yeah well honestly cool sure alright wait bro ok guess anyway really so".split()
    for word in WORDS:
        for _ in range(400 if word not in ("ai","tv","id","dm","um","ah") else 50):
            rows.append((word, rng.choice(cues) if rng.random() < .45 else ""))
    # Draw neighboring intents in identical contexts. Both "if" and "ig"
    # are possible after a cue like "okay". A cue cannot decide on its own.
    for rivals in ("ig if it of","ik ok in on","am an","is us","yo to"):
        eligible = [prefix for word,prefix in phrases if word in rivals.split() and prefix]
        for _ in range(450):
            cue = rng.choice(eligible) if rng.random() < .6 else rng.choice(cues)
            rows.extend((word,cue) for word in rivals.split())
    rng.shuffle(rows)
    for word, prefix in rows:
        if rng.random() < .55:
            duration, xy = simulate(rng, word).split("\t")
        else:
            duration, xy = motion(word,rng)
            dx, dy = rng.gauss(.04,.28), rng.gauss(0,.22)
            coords = xy.split()
            n = len(coords)//2
            for i in range(n):
                for j,shift,limit in [(0,dx,10),(1,dy,3)]:
                    value = float(coords[2*i+j])+shift*i/(n-1)
                    coords[2*i+j] = str(max(0,min(limit,value)))
            xy = " ".join(coords)
        n = len(xy.split())//2
        times = " ".join(str(float(duration)*i/(n-1)) for i in range(n))
        print(word, prefix, duration, xy, times, "gesture", sep="\t")


def rows(file):
    options = []
    for line in file.open():
        f = line.rstrip().split("\t")
        if f[0] == "ends":
            options.append(f[1:])
        elif len(f) == 4:
            for lead, alt, features in options:
                if f[1] not in (lead, alt):
                    continue
                x = [int(v)/1000 for v in features.split(",")]
                if len(x) != 72:
                    raise ValueError("Unexpected comparison size")
                yield x, int(alt == f[1])
            options.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate", type=Path)
    parser.add_argument("--install", type=Path)
    parser.add_argument("--recorded", type=Path)
    parser.add_argument("--generated", type=Path)
    args = parser.parse_args()
    if args.simulate:
        generate(args.simulate)
    else:
        if not (args.recorded and args.generated and args.install):
            parser.error("Fitting needs --recorded, --generated and --install")
        # Give the smaller human set comparable weight to simulations.
        data = list(rows(args.recorded))*5 + list(rows(args.generated))
        print(len(data), "comparisons,", sum(y for _,y in data), "correct alternatives")
        model = json.loads(args.install.read_text())
        model["diagonal"] = calibrate(data, units=16)
        args.install.write_text(json.dumps(model, separators=(",",":"))+"\n")
