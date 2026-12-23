"""Fix the intended phrase before moving one keystroke toward an adjacent key."""
import argparse
from functools import lru_cache
from pathlib import Path
from random import Random

from contrast import keys

ROOT = Path(__file__).resolve().parents[2]
prompts = [
    ("we ate dinner", "are"), ("you ate breakfast", "are"), ("they ate together", "are"),
    ("we are ready", "ate"), ("who are you", "ate"), ("you are right", "ate"),
    ("a good day", "food"), ("really good news", "food"), ("good morning", "food"),
    ("some food for", "good"), ("the food was", "good"), ("more food please", "good"),
    ("i love you", "live"), ("we live here", "love"), ("i live in", "love"),
    ("a big deal", "bug"), ("that bug report", "big"), ("a bit more", "big"),
    ("just got home", "hot"), ("the hot water", "got"), ("really good food", "food"),
    ("we had lunch", "bad"), ("a bad idea", "had"), ("i feel like", "reel"),
    ("what day is", "say"), ("you say that", "day"), ("my best friend", "nest"),
    ("get some sleep", "dome"), ("a nice day", "mice"), ("two mice ran", "nice"),
    ("you get home", "yet"), ("the best part", "vest"), ("a test drive", "rest"),
    ("the rest of", "test"), ("i like it", "lime"), ("you can do", "van")
]


@lru_cache(None)
def neighbors(word):
    result = []
    for i, c in enumerate(word):
        for k in adjacent[c]:
            other = word[:i]+k+word[i+1:]
            if other in ranks:
                result.append(other)
    return sorted(result, key=ranks.get)


def emit(rng, phrase, other, repeat):
    head, right = phrase.rsplit(" ", 1)
    left, _, target = head.rpartition(" ")
    for _ in range(repeat):
        offset = rng.uniform(.36, .495)
        for literal, near, kind in [(other, target, "miss"), (target, other, "control")]:
            print(left, target, right, literal, near, f"{offset:.5f}", kind, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--recorded", type=Path)
    parser.add_argument("--seed", type=int, default=87331)
    args = parser.parse_args()
    words = [w for w in (ROOT/"Engine/recognized.txt").read_text().splitlines() if w.isalpha()]
    ranks = {word:i for i,word in enumerate(words[:10000])}
    adjacent = {c:[k for k,p in keys.items() if k != c and
                   (p[0]-x)**2+(p[1]-y)**2 <= 1.26] for c,(x,y) in keys.items()}
    rng = Random(args.seed)
    if args.recorded:
        for row in args.recorded.open():
            word, prefix, _, _, _, right = row.rstrip("\n").split("\t")
            if not (3 <= len(word) <= 9 and word in ranks and right.isascii() and right.isalpha()):
                continue
            rivals = neighbors(word)
            if rivals:
                emit(rng, " ".join((prefix.split()+[word,right])[-3:]), rng.choice(rivals[:3]), 1)
    else:
        for phrase, other in prompts:
            word = phrase.split()[-2]
            if len(word) != len(other) or sum(a!=b for a,b in zip(word,other)) != 1 or not all(
                a==b or b in adjacent[a] for a,b in zip(word,other)):
                raise ValueError((word,other))
            emit(rng, phrase, other, 16)
