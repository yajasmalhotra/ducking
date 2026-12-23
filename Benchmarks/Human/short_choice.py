"""Test short-word recovery in pairs, including deliberate uncommon readings."""
import argparse
from random import Random

from contrast import swipe
from sequence import gesture

pairs = [
    ("bread and","call anna"), ("black and","ask anne"),
    ("friends and","an ama"), ("in the","see you tmr"),
    ("take the","my tbr"), ("this is","tell us"),
    ("there is","join us"), ("as well as","please add"),
    ("part of","see if"), ("out of","what if"),
    ("i think of","yeah ig"), ("check in","yeah ik"),
    ("going to","hey yo"), ("lots of","my ootd"),
    ("choose it","that is ur"), ("she has","they had"),
    ("they are","we ate"), ("meet at","modern art"),
    ("one of","turn off"), ("sent by","my bf"),
    ("a bit","anything but"), ("just in","turn on"),
    ("say hi","i mean idc"), ("i can","the van"),
    ("time for","all four"), ("her son","see you soon"),
    ("the subagent","a subject"), ("agentic workflows","the workers"),
    ("they vibecoded","my code"), ("some screenshots","the screen"),
]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=623712)
    parser.add_argument("--wide", action="store_true", help="add a systematic bias and early or late lift")
    args = parser.parse_args()
    for i, pair in enumerate(pairs):
        for phrase in pair:
            prefix, _, word = phrase.rpartition(" ")
            for j in range(72):
                seed = args.seed + 100*i+j
                duration, xy = (swipe(word, seed) if j < 36 else gesture(word, Random(seed), j%2 == 1)[:2])
                if args.wide:
                    # An off-center landing, with a thumb arcing toward
                    # its own side at the end. Use the same errors on both.
                    rng = Random(seed+81349)
                    dx = rng.uniform(-.48, .48)
                    dy = rng.uniform(-.32, .32)
                    lift = rng.uniform(-.85, .85)
                    coords = [float(v) for v in xy.split()]
                    for k in range(0,len(coords),2):
                        t = k/(len(coords)-2)
                        coords[k] = max(0,min(10,coords[k]+dx+t*t*lift))
                        coords[k+1] = max(0,min(3,coords[k+1]+dy*(1-.6*t)))
                    xy = " ".join(f"{v:.5f}" for v in coords)
                print(word, prefix, duration, xy, sep="\t")
