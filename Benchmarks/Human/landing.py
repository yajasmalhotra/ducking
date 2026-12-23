"""Matched prompts with a missed start, a missed landing and ordinary gestures."""
import argparse
from random import Random

from contrast import swipe

# Fix targets before simulating a gesture. Include legitimate neighboring
# words, abbreviations, and longer words with similar starts or endings.
groups = {
    "common": "just as|salt and|one of|there is|find out|log in|turn on|he has|you are|see you soon|say hi|go to",
    "neighbor": "please add|ask anna|what if|with us|this or|carry on|check in|we had|i ate|my son|over here|a typo",
    "chat": "yeah ig|honestly idk|i mean|you ok|my bad|i know|okay ik|all good|really tho|your vibe|its me|right now",
    "specific": "a subagent|two subagents|coding agents|context window|vibe coding|open source|small models|neural network|the kitchen|book flights|install packages|a keyboard",
}


def rows(seed, trials):
    for group, prompts in groups.items():
        for j, phrase in enumerate(prompts.split("|")):
            prefix, _, word = phrase.rpartition(" ")
            for k in range(trials):
                n = seed + j*1000 + k
                rng = Random(n+938)
                duration, trace = swipe(word, n)
                values = list(map(float, trace.split()))
                count = len(values)//2
                times = " ".join(f"{duration*i/(count-1):.6f}" for i in range(count))
                dx = rng.choice((-1, 1))*rng.uniform(.58, 1.12)
                dy = rng.uniform(-.42, .42)
                for mode in ("normal", "start", "lift"):
                    points = values.copy()
                    if mode != "normal":
                        for i in range(count):
                            t = i/(count-1)
                            distance = t if mode == "start" else 1-t
                            scale = max(0, 1-distance*3)**2
                            for c, (offset, limit) in enumerate(((dx, 10), (dy, 3))):
                                idx = 2*i+c
                                points[idx] = min(limit, max(0, points[idx]+offset*scale))
                    xy = " ".join(f"{v:.5f}" for v in points)
                    yield word, prefix, duration, xy, times, "gesture", group, mode


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=642917)
    parser.add_argument("--trials", type=int, default=32)
    args = parser.parse_args()
    for row in rows(args.seed, args.trials):
        print(*row, sep="\t")
