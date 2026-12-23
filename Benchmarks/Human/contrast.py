"""Synthetic swipes with fixed intents, corner cutting, drift and early or late lift."""
from math import ceil, hypot, sin, pi
from random import Random
import sys

groups = {
    "close": "as soon as|please add|one of|only if|she has|i had|here is|join us|on the|all three|lost its|turn it|just in|leave on|you were|can we|i said|it was|this is|go to|go out|meet at|it seems|be there|from here|come over|im so|on my|do you|she did",
    "messages": "hi|ig|idk|honestly idk|yeah ig|ikr|i mean|ok|no|oh|nah|fr|wyd|hmu|brb|smh|ngl|tbh|rn|dw|wya|lmk|omw|btw|for me|imma|finna|tryna|yo|yall",
    "specific": "a subagent|two subagents|parallel worktrees|the motherboard|an algorithm|the clipboard|incremental|the emulator|permissions|the compiler|our codebase|a screenshot|my passkey|a pull request|new guidelines|the assignment|the meeting|a reminder|a delivery|my password"
}
keys = {c: (x + (11-len(row))/2, y+.5)
        for y, row in enumerate(["qwertyuiop", "asdfghjkl", "zxcvbnm"])
        for x, c in enumerate(row)}


def swipe(word, seed):
    rng = Random(seed)
    path = [keys[c] for i, c in enumerate(word) if not i or word[i-1] != c]
    thumb = 1 if seed % 2 else -1
    speed = rng.uniform(.64, 1.25)
    cut = rng.uniform(.05, .43)
    bias = [thumb*.13 + rng.gauss(0, .12), rng.gauss(0, .14)]
    drift = [rng.gauss(0, .16), rng.gauss(0, .14)]
    targets = []
    for i, key in enumerate(path):
        t = i/(len(path)-1)
        targets.append([k+bias[j]+t*drift[j]+rng.gauss(0,.23) for j,k in enumerate(key)])
    # Finish a little early or coast beyond the last key.
    dx, dy = [a-b for a,b in zip(targets[-1],targets[-2])]
    shift = rng.uniform(-.44,.72)/max(.2,hypot(dx,dy))
    targets[-1][0] += dx*shift
    targets[-1][1] += dy*shift
    rate = rng.choice([60,90,120])
    points = []
    for i, b in enumerate(targets):
        a, c = targets[max(0,i-1)], targets[min(len(targets)-1,i+1)]
        count = ceil(rate * speed * rng.uniform(.059,.107))
        for step in range(count):
            phase = (step + .5)/count
            pos = []
            for j in range(2):
                start, end = (a[j]+b[j])/2, (c[j]+b[j])/2
                # Ease into and out of a corner, then blend with the chord.
                t = 2*phase-1
                piece = b[j]+t*t*((start if t < 0 else end)-b[j])
                chord = start+(end-start)*phase
                point = piece+(chord-piece)*cut*sin(pi*phase)+rng.gauss(0,.027)
                pos.append(min(10 if j == 0 else 3,max(0,point)))
            points.extend(pos)
    return len(points)/(2*rate), " ".join(f"{v:.5f}" for v in points)


if __name__ == "__main__":
    for i, phrase in enumerate(groups[sys.argv[1]].split("|")):
        prefix, _, word = phrase.rpartition(" ")
        for j in range(40):
            print(word, prefix, *swipe(word, 918473+i*61+j), sep="\t")
