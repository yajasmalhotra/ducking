"""Independent mixed tap errors on public English words, including both edges."""
import argparse
import random
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sentences", type=Path)
parser.add_argument("--seed", type=int, default=593617)
mode = parser.add_mutually_exclusive_group()
mode.add_argument("--mixed-graze", action="store_true",
                  help="An additional edge tap together with an independent slip, omission or swap")
mode.add_argument("--graze", action="store_true",
                  help="Touch a neighboring key near the boundary before hitting the intended key")
mode.add_argument("--extra", action="store_true",
                  help="Insert a repeated contact or neighboring key, retaining the other tap coordinates")
mode.add_argument("--omit", action="store_true",
                  help="Skip one internal contact while retaining the other clean tap coordinates")
mode.add_argument("--single-slip", action="store_true",
                  help="One internal neighboring key, paired with the same word and touch noise")
mode.add_argument("--edge-slip", action="store_true",
                  help="A single neighboring key at the beginning or end of a word")
mode.add_argument("--compound-motion", action="store_true",
                  help="An internal neighboring contact plus a second error with tap coordinates")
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


def compound_motion(word):
    # Select both errors before computing any coordinates. Leave at
    # least one key between them so a swap cannot overwrite the slip.
    i = rng.randrange(1, len(word)-1)
    j = rng.choice([k for k in range(len(word)) if abs(k-i) > 1])
    path = [(c, c) for c in word]
    path[i] = (rng.choice(near[word[i]]), word[i])
    op = rng.choice(["slip", "omit", "swap", "extra", "double"])
    if op == "omit":
        path.pop(j)
    elif op == "swap":
        k = j+1 if j+1 < len(word) else j-1
        if word[j] == word[k]:
            return
        path[j], path[k] = path[k], path[j]
    elif op == "double":
        path.insert(j, path[j])
    else:
        hit = rng.choice(near[word[j]])
        if op == "slip":
            path[j] = (hit, word[j])
        else:
            path.insert(j, (hit, word[j]))
    return "compound-" + op, *noisy_path(word, path)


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
    return "first" if end == 0 else "last", *noisy_path(word, keys)


def noisy_path(word, keys):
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
    return raw, taps(keys), taps([(c,c) for c in word])


def single_slip(word):
    i = rng.choice((0, len(word)-1)) if args.edge_slip else rng.randrange(1, len(word)-1)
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
paired = args.single_slip or args.edge_slip or args.omit or args.extra or args.graze or args.mixed_graze
for left,word in rng.sample(samples, 4000 if paired else 16000):
    if args.graze or args.mixed_graze:
        # Simulate a separate adjacent contact late in the word. The
        # next press still lands on the intended key. No model feedback.
        i = rng.randrange(2, len(word))
        hit = rng.choice(near[word[i]])
        contact = [f"{x + rng.uniform(.44, .49)*(y-x):.3f}"
                   for x, y in zip(centers[hit], centers[word[i]])]
        clean = [f"{x + min(.4, max(-.4, rng.gauss(0, .12))):.3f}"
                 for c in word for x in centers[c]]
        print("clean", word, word, left, ",".join(clean), sep="\t")
        path = [(c, clean[2*j:2*j+2]) for j,c in enumerate(word)]
        path.insert(i, (hit, contact))
        kind = "graze"
        if args.mixed_graze:
            j = rng.choice([k for k in range(len(word)) if abs(i-k) > 1])
            k = j + int(j > i)
            kind = rng.choice(["slip", "omit", "swap"])
            if kind == "omit":
                path.pop(k)
            elif kind == "swap":
                other = k+1 if k+1 < len(path) else k-1
                if path[other][0] == path[k][0]:
                    continue
                path[other], path[k] = path[k], path[other]
            else:
                letter = rng.choice(near[word[j]])
                path[k] = (letter, [f"{x:.3f}" for x in centers[letter]])
        print(kind, word, "".join(key for key,_ in path), left,
              ",".join(v for _,coords in path for v in coords), sep="\t")
        continue
    if args.extra:
        # Touch the intended key twice, or catch a neighbor just
        # before or after it. Reuse every original tap in the control.
        i = rng.randrange(len(word))
        repeat = rng.choice([False, True])
        key = word[i] if repeat else rng.choice(near[word[i]])
        index = i + rng.randrange(2)
        path = [(c, c) for c in word]
        path.insert(index, (key, word[i]))
        raw, points, _ = noisy_path(word, path)
        clean = points.split(",")
        del clean[2*index:2*index+2]
        print("clean", word, word, left, ",".join(clean), sep="\t")
        print("repeat" if repeat else "extra", word, raw, left, points, sep="\t")
        continue
    if args.omit:
        index = rng.randrange(1, len(word)-1)
        bias = rng.uniform(-.10, .10), rng.uniform(-.08, .08)
        taps = [",".join(f"{x + min(.49, max(-.49, bias[axis] + rng.gauss(0, .11))):.3f}"
                         for axis, x in enumerate(centers[c])) for c in word]
        print("clean", word, word, left, ",".join(taps), sep="\t")
        del taps[index]
        print("omit", word, word[:index] + word[index+1:], left, ",".join(taps), sep="\t")
        continue
    if args.single_slip or args.edge_slip:
        raw, clean, miss = single_slip(word)
        print("clean", word, word, left, clean, sep="\t")
        print("slip", word, raw, left, miss, sep="\t")
        continue
    if args.endpoint_motion or args.compound_motion:
        trial = endpoint_motion(word) if args.endpoint_motion else compound_motion(word)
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
