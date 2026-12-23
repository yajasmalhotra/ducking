"""Replay identical motion under matching, neutral and competing contexts."""
import argparse
from collections import Counter
from pathlib import Path
from random import Random

from contrast import swipe
from sequence import gesture

# Each row pairs the left and right targets and two preceding phrases.
# A neutral comparison uses the same subject where both tenses fit.
groups = {
    "tense": ("the dog|my boss|the car|her sister|your email|my computer|the city|our team|he|she|this|it", "has", "had"),
    "agreement": ("she|he|who|it|everyone|who else|nobody|somebody", "has", "had"),
    "particle": ("sign|log|interested|resulted|participate|believe|she lives|fill|invest|join|born|stuck", "in", "on"),
    "pronoun": ("tell|let|join|show|ask|for|help|call|give|see|with|find", "us", "is"),
    "conditional": ("what|even|ask|only|wonder|see|know|not sure|check|decide|tell me|as", "if", "of"),
}
contrast = {
    "agreement": "we|you|i|they|we both|if i|they all|have you",
    "particle": "turn|switch|depends|carry|focus|working|based|rely|count|hold|hang|going",
    "pronoun": "there|who|where|what|that|here|she|he|this|which|it|how",
    "conditional": "one|end|part|because|out|some|kind|lots|type|instead|a lot|full",
}


def generate(seed, trials):
    for i, (group, (prompts, a, b)) in enumerate(groups.items()):
        alt = contrast.get(group, prompts).split("|")
        for j, left in enumerate(prompts.split("|")):
            right = alt[j]
            for k in range(trials):
                n = seed + i*10000 + j*100 + k
                for word, prefix, other in [(a, left, right), (b, right, left)]:
                    if k % 2:
                        duration, xy, times = gesture(word, Random(n), k % 4 == 1)
                    else:
                        duration, xy = swipe(word, n)
                        count = len(xy.split())//2
                        times = " ".join(f"{duration*m/(count-1):.6f}" for m in range(count))
                    yield word, prefix, duration, xy, times, "gesture", group, "intended"
                    if prefix != other:
                        yield word, other, duration, xy, times, "gesture", group, "reversed"


def predictions(path):
    with path.open() as rows:
        for line in rows:
            if line.startswith("gesture\t"):
                _, word, prefix, first, others = line.rstrip("\n").split("\t")
                yield word, prefix, [first] + others.split(",")


def compare(paths):
    inputs, baseline, current = paths
    counts = {}
    with inputs.open() as rows:
        for i, (line, old, new) in enumerate(zip(rows, predictions(baseline), predictions(current), strict=True), 1):
            word, prefix, _, _, _, _, group, mode = line.rstrip("\n").split("\t")
            if old[:2] != (word, prefix) or new[:2] != (word, prefix):
                raise ValueError(f"Prompt mismatch at row {i}")
            a, b = old[2], new[2]
            if sorted(a) != sorted(b):
                raise ValueError(f"Candidates changed at row {i}")
            before, after = a[0] == word, b[0] == word
            counts.setdefault((group, mode), Counter()).update(
                trials=1, before=before, after=after, offered=word in b,
                gains=after and not before, losses=before and not after)
    print("group mode trials before after offered gains losses")
    for key, count in counts.items():
        print(*key, *count.values())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=631552)
    parser.add_argument("--trials", type=int, default=48)
    parser.add_argument("--compare", type=Path, nargs=3, metavar=("GESTURES", "BEFORE", "AFTER"))
    args = parser.parse_args()
    if args.compare:
        compare(args.compare)
        raise SystemExit
    for row in generate(args.seed, args.trials):
        print(*row, sep="\t")
