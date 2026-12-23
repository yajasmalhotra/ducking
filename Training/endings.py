"""Train a small selector for swipes whose last few letters are ambiguous."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import random
import re

from selection import calibrate
from timing import motion
from train import ROOT


def ending(word):
    for i, suffix in enumerate(("ers","ing","ed","er","s"),1):
        if word.endswith(suffix) and not (suffix == "s" and word.endswith("ss")):
            base = word[:-len(suffix)]
            if suffix != "s" and len(base) >= 3 and base[-1] == base[-2]:
                base = base[:-1]
            return base.removesuffix("e"), i
    return word.removesuffix("e"), 0


def vocabulary():
    root = ROOT/"Engine"
    vocab = set((root/"recognized.txt").read_text().splitlines())
    vocab.update((root/"terms.txt").read_text().split())
    vocab.update(line.split("\t")[0] for line in (root/"model.tsv").read_text().splitlines())
    families = defaultdict(list)
    for word in sorted(vocab):
        if 4 <= len(word) <= 16 and re.fullmatch("[a-z]+",word):
            base, label = ending(word)
            if len(base) >= 3:
                families[base].append((word,label))
    return {w for family in families.values() if len(set(i for _,i in family)) > 1
            for w,_ in family}


def prompts(source, vocab):
    for sentence in re.split("[^a-z' ]+",source.read_text().lower().replace("’","'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?", sentence)
        for i, word in enumerate(words):
            if i and word in vocab:
                yield word," ".join(words[max(0,i-2):i])


def simulate(source):
    rng = random.Random(984190)
    vocab = vocabulary()
    rows = list(prompts(source,vocab))
    items = rng.sample(rows,12000)
    # Add rarer word families. No phrase is provided on these strokes.
    items.extend((word,"") for word in rng.sample(sorted(vocab),min(7000,len(vocab))))
    rng.shuffle(items)
    for word, prefix in items:
        duration, xy = motion(word,rng)
        n = len(xy.split())//2
        times = " ".join(f"{duration*i/(n-1):.5f}" for i in range(n))
        print(word,prefix,duration,xy,times,"gesture",sep="\t")


def recorded(path):
    words = vocabulary()
    for line in path.open():
        word, prefix, duration, xy = line.rstrip().split("\t")
        if word in words:
            n = len(xy.split())//2
            if n < 4:
                continue
            times = " ".join(f"{float(duration)*i/(n-1):.5f}" for i in range(n))
            print(word,prefix,duration,xy,times,"gesture",sep="\t")


def prior(source):
    counts = defaultdict(Counter)
    total = Counter()
    for word, phrase in prompts(source,vocabulary()):
        k = ending(word)[1]
        counts[phrase.split()[-1]][k] += 1
        total[k] += 1
    result = {}
    for prefix, c in sorted(counts.items()):
        n = sum(c.values())
        if n < 85:
            continue
        # Shrink small samples toward the overall rate for each ending.
        result[prefix] = [round(10*math.log((c[k]/(total[k]/sum(total.values()))+32)/(n+32)))
                          for k in range(6)]
    return result


def comparisons(path, cues):
    hits = {}
    for line in path.open():
        fields = line.rstrip("\n").split("\t")
        if fields[0] == "detail":
            hits = {}
            for entry in fields[1].split():
                word, raw = entry.split(":")
                hits[word] = [int(v)/1000 for v in raw.split(",")]
        elif len(fields) == 5:
            _, target, phrase, lead, _ = fields
            if lead in hits:
                base, form = ending(lead)
                context = cues.get(phrase.split(" ")[-1],[0]*6)
                a = hits[lead]
                for word,b in hits.items():
                    stem, label = ending(word)
                    if not (lead.isalpha() and word.isalpha() and len(base) >= 3 and
                            target in (word,lead) and base == stem and form != label and b[0]-a[0] <= 2.5):
                        continue
                    # Mirror SwipeEnding.score, keeping the target out of x.
                    left, right = context[form]*.1, context[label]*.1
                    x = [b[0]-a[0], min(5,a[0]), min(5,b[0]), a[1], b[1], b[1]-a[1],
                         a[2], b[2], b[2]-a[2], min(a[3]+40,40), min(b[3]+40,40),
                         min(15,max(-15,b[3]-a[3])), left, right, right-left,
                         len(lead), len(word)-len(lead), int(lead[-1]==word[-1]), a[4], b[4], a[5], b[5]]
                    yield x, int(word==target)
            hits = {}


def fit(source, logs, destination):
    cues = prior(source)
    data = [row for log in logs for row in comparisons(log,cues)]
    print(len(data),"comparisons,",sum(y for x,y in data),"correct alternatives")
    context = json.loads((ROOT/"Engine/context.txt").read_text())
    context["endings"] = {"cues":cues, "choice":calibrate(data,units=10)}
    destination.write_text(json.dumps(context,separators=(",",":"))+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source",type=Path)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--simulate",action="store_true")
    action.add_argument("--recorded",action="store_true")
    action.add_argument("--fit",nargs=2,type=Path,metavar=("SIM","RECORDED"))
    parser.add_argument("--out",type=Path)
    args = parser.parse_args()
    if args.recorded:
        recorded(args.source)
    elif args.simulate:
        simulate(args.source)
    elif args.out:
        fit(args.source,args.fit,args.out)
    else:
        parser.error("--fit needs --out")
