"""Reveal one typo instead of a partial word from a fixed list of prompts."""
from random import Random
import sys
from contrast import keys

rng = Random(25418)
for line in sys.stdin:
    target, prefix, *_ = line.rstrip("\n").split("\t")
    if len(target) < 4 or not all(c in keys for c in target):
        continue
    i = rng.randrange(len(target)-1)
    if rng.random() < .5 and target[i] != target[i+1]:
        typo = target[:i]+target[i+1]+target[i]+target[i+2:]
    else:
        x, y = keys[target[i]]
        neighbors = [c for c, (u,v) in keys.items() if 0 < (u-x)**2+(v-y)**2 < 1.6]
        typo = target[:i]+rng.choice(neighbors)+target[i+1:]
    print(target, prefix, typo, sep="\t")
