"""Estimate short swipe choices from context, including the start of a message."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
from random import Random

from context import sentences
from direct import simulate
from selection import calibrate
from timing import motion
from train import ROOT


def vocabulary():
    source = (ROOT/"Engine/Predictor.swift").read_text()
    return source.split('static let everydayPairs = Set("""')[1].split('"""')[0].split()


def examples(source):
    pairs = set(vocabulary())
    for words in sentences(source):
        for i, word in enumerate(words):
            if i and word in pairs:
                yield word, " ".join(words[max(0,i-2):i])


def generate(source):
    rng = Random(245016)
    prompts = list(examples(source))
    data = rng.sample(prompts,42000)
    data += rng.choices([row for row in prompts if " " not in row[1]],k=7000)
    # Informal conversation includes reactions and fragments uncommon
    # in transcribed prose. Vary the prefixes for the entire vocabulary.
    for word in vocabulary():
        for _ in range(140):
            data.append((word,rng.choice("sure hey lol yeah really alright okay wait wow nice well maybe".split())))
    # Include standalone responses to a question. Ambiguous replies
    # should keep both a common spelling and a conversational shortcut.
    for word in ("ig","ik","ok","if","hi","fr"):
        for _ in range(320):
            data.append((word,rng.choice("sure lol yeah alright okay maybe honestly well".split())))
    rng.shuffle(data)
    for word, prefix in data:
        if rng.random() < 0.5:
            duration, xy = simulate(rng,word).split("\t")
        else:
            duration, xy = motion(word,rng)
        n = len(xy.split())//2
        times = " ".join(f"{float(duration)*i/(n-1):.5f}" for i in range(n))
        print(word,prefix,duration,xy,times,"gesture",sep="\t")


def observations(source):
    counts = defaultdict(Counter)
    for word, prefix in examples(source):
        context = prefix.split()
        counts[context[-1]][word] += 1
        if len(context) == 1:
            counts["^"+prefix][word] += 1
    # Only retain well-supported events. Log compression gives about
    # the same influence to a few dozen examples as several hundred.
    return {key:{w:round(10*math.log1p(n)) for w,n in sorted(row.items()) if n >= 8}
            for key,row in sorted(counts.items()) if max(row.values()) >= 8}


def features(x, counts, prefix, lead, alt):
    prev = prefix.split()[-1]
    key = "^"+prev if " " not in prefix and "^"+prev in counts else prev
    row = counts.get(key,{})
    a,b = row.get(lead,0)*.1,row.get(alt,0)*.1
    return [x[i] for i in (1,3,4,5,7,8,72,73)] + [
        x[j+k] for j in (9,30) for k in (0,1,2,3,9,10,13,14,16,17,19,20)
    ] + [a,b,b-a,x[43]-x[22],x[44]-x[23],x[46]-x[25]]


def training(stream, counts):
    candidates = []
    words = set(vocabulary())
    for line in stream:
        fields = line.rstrip("\n").split("\t")
        if fields[0] == "ends":
            candidates.append(fields[1:])
        elif fields[0] == "gesture":
            _,target,prefix,_,_ = fields
            for lead,alt,raw in candidates:
                if not prefix or target not in (lead,alt) or alt not in words:
                    continue
                x = [int(t)/1000 for t in raw.split(",")]
                yield features(x,counts,prefix,lead,alt),int(target==alt)
            candidates.clear()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--simulate", action="store_true")
    action.add_argument("--fit", type=Path)
    args = parser.parse_args()
    if args.simulate:
        generate(args.source)
    else:
        import sys
        counts = observations(args.source)
        data = list(training(sys.stdin,counts))
        print(len(counts),"rows",len(data),"matches",sum(y for _,y in data),"alternate targets")
        model = json.loads((ROOT/"Engine/context.txt").read_text())
        model["pairContext"] = dict(counts=counts,choice=calibrate(data,units=10))
        args.fit.write_text(json.dumps(model,separators=(",",":"))+"\n")
