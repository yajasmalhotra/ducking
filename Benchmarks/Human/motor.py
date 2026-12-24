"""Independent mixed tap errors on public English words, including both edges."""
import argparse
import random
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sentences", type=Path)
parser.add_argument("--seed", type=int, default=593617)
args = parser.parse_args()
rng = random.Random(args.seed)
centers = {c:(col + (10-len(row))/2 + .5, y+.5)
           for y,row in enumerate(("qwertyuiop","asdfghjkl","zxcvbnm"))
           for col,c in enumerate(row)}
near = {c:[k for k,(u,v) in centers.items() if k != c and (x-u)**2+(y-v)**2 < 1.26]
        for c,(x,y) in centers.items()}
samples = []
for line in args.sentences.read_text().splitlines():
    for phrase in re.split("[^a-z' ]+", line.lower().replace("’","'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?",phrase)
        for left,word in zip(["_"]+words,words):
            if 6 <= len(word) <= 13 and word.isalpha():
                samples.append((left,word))


def simulate(target):
    # Choose the two positions before mutation. They can be adjacent.
    positions = sorted(rng.sample(range(len(target)),2),reverse=True)
    raw = list(target)
    for i in positions:
        op = rng.choice(["near","near","omit","double","extra","reverse"])
        if op == "near":
            raw[i] = rng.choice(near[raw[i]])
        elif op == "omit":
            raw.pop(i)
        elif op == "double":
            raw.insert(i,raw[i])
        elif op == "extra":
            raw.insert(i,rng.choice(near[raw[i]]))
        else:
            j = i+1 if i+1 < len(raw) else i-1
            if raw[i] == raw[j]:
                return None
            raw[i],raw[j] = raw[j],raw[i]
    return "".join(raw)


for left,word in rng.sample(samples,16000):
    raw = simulate(word)
    if not raw or raw == word:
        continue
    print("clean",word,word,left,sep="\t")
    kind = "edge" if word[0] != raw[0] or word[-1] != raw[-1] else "inside"
    print(kind,word,raw,left,sep="\t")
