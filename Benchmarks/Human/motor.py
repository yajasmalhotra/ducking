"""Independent mixed tap errors on public English words, including both edges."""
import argparse
import random
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sentences", type=Path)
parser.add_argument("--seed", type=int, default=593617)
mode = parser.add_mutually_exclusive_group()
mode.add_argument("--omit", action="store_true",
                  help="Skip one internal contact while retaining the other clean tap coordinates")
mode.add_argument("--single-slip", action="store_true",
                  help="One internal neighboring key, paired with the same word and touch noise")
mode.add_argument("--endpoint-motion", action="store_true",
                    help="Simulate one boundary mistake and a second slip with off-center taps")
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


def endpoint_motion(word):
    # Pick the intended positions first. Keep the second error clear of
    # the first so it cannot overwrite the endpoint during the edit.
    end = rng.choice((0, len(word)-1))
    middle = rng.randrange(2, len(word)-2)
    keys = [(c, c) for c in word]
    for i in sorted((end, middle), reverse=True):
        op = rng.choice(["near", "near", "omit", "swap", "extra"])
        c = word[i]
        if op == "near":
            keys[i] = (rng.choice(near[c]), c)
        elif op == "omit":
            keys.pop(i)
        elif op == "swap":
            j = i-1 if i == len(word)-1 else i+1
            if word[i] == word[j]:
                return
            keys[i], keys[j] = keys[j], keys[i]
        else:
            neighbor = rng.choice(near[c])
            keys.insert(i + int(i == len(word)-1), (neighbor, c))
    if keys[0][0] == word[0] and keys[-1][0] == word[-1]:
        return
    bias = [rng.uniform(-.11, .11), rng.uniform(-.08, .08)]

    def taps(path):
        coords = []
        for hit, aim in path:
            drift = rng.uniform(.18, .47)
            for axis, x in enumerate(centers[hit]):
                delta = drift*(centers[aim][axis]-x) + bias[axis] + rng.gauss(0, .13)
                coords.append(f"{x + min(.49, max(-.49, delta)):.3f}")
        return ",".join(coords)

    raw = "".join(hit for hit, _ in keys)
    return "first" if end == 0 else "last", raw, taps(keys), taps([(c,c) for c in word])


def single_slip(word):
    i = rng.randrange(1, len(word)-1)
    key = rng.choice(near[word[i]])
    raw = word[:i] + key + word[i+1:]
    # The sample is assigned to the neighboring key. A thumb can land
    # near the shared edge or farther into the wrong key. Reuse the
    # same directional bias and jitter for the clean control.
    drift = rng.uniform(0, .46)
    bias = rng.uniform(-.10, .10), rng.uniform(-.08, .08)
    clean, miss = [], []
    for intended, hit in zip(word, raw):
        for axis in range(2):
            x, y = centers[intended][axis], centers[hit][axis]
            error = bias[axis] + rng.gauss(0, .11)
            clean.append(f"{x + min(.49, max(-.49, error)):.3f}")
            miss.append(f"{y + min(.49, max(-.49, error + drift*(x-y))):.3f}")
    return raw, ",".join(clean), ",".join(miss)


if args.omit:
    samples = [(left, word) for left, word in samples if len(word) >= 7]
for left,word in rng.sample(samples, 4000 if args.single_slip or args.omit else 16000):
    if args.omit:
        index = rng.randrange(1, len(word)-1)
        bias = rng.uniform(-.10, .10), rng.uniform(-.08, .08)
        taps = [",".join(f"{x + min(.49, max(-.49, bias[axis] + rng.gauss(0, .11))):.3f}"
                         for axis, x in enumerate(centers[c])) for c in word]
        print("clean", word, word, left, ",".join(taps), sep="\t")
        del taps[index]
        print("omit", word, word[:index] + word[index+1:], left, ",".join(taps), sep="\t")
        continue
    if args.single_slip:
        raw, clean, miss = single_slip(word)
        print("clean", word, word, left, clean, sep="\t")
        print("slip", word, raw, left, miss, sep="\t")
        continue
    if args.endpoint_motion:
        trial = endpoint_motion(word)
        if trial:
            kind, raw, points, control = trial
            print("clean", word, word, left, control, sep="\t")
            print(kind, word, raw, left, points, sep="\t")
        continue
    raw = simulate(word)
    if not raw or raw == word:
        continue
    print("clean",word,word,left,sep="\t")
    kind = "edge" if word[0] != raw[0] or word[-1] != raw[-1] else "inside"
    print(kind,word,raw,left,sep="\t")
