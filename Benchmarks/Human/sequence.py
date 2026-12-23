"""Choose the message first, then simulate a fast or interrupted stroke."""
import argparse
from math import cos, pi, hypot
from random import Random

from contrast import keys

groups = {
    "short": "as soon as|please add|she has|already had|i am|it is|join us|come in|turn on|go to|say hi|yeah ig|what if|leave it|on the|all three",
    "ordinary": "my career|the caterer|i posted|i post|these days|that sounds|my friends|a letter|no problem|this afternoon|online|the country|those people|in summer|eat dinner|the county",
    "long": "a subagent|multiple subagents|new worktrees|a screenshot|a subscription|i understand|the conversation|my appointment|the keyboard|my computer|a recommendation|your permission|this weekend|the restaurant|the neighborhood|an assignment",
    "specific": "our production|the productivity|they considered|it consisted|she transferred|it transformed|a photograph|the photographer|these organizations|your application|his championship|their relationship|new information|my invitation|the department|my apartment",
}


def gesture(word, rng, pause):
    path = [keys[c] for i, c in enumerate(word) if i == 0 or word[i-1] != c]
    # Each thumb has a constant bias, then arcs inward while reaching.
    side = rng.choice([-1, 1])
    offset = [side*.14+rng.gauss(0, .14), rng.gauss(0, .13)]
    path = [[v+offset[k]+rng.gauss(0, .22) for k, v in enumerate(point)] for point in path]
    bend = rng.uniform(.09, .37)
    hz = rng.choice([60, 90, 120])
    pace = rng.uniform(.033, .069)
    coast = rng.uniform(-.66, .41)/max(1, hypot(*(b-a for a,b in zip(*path[-2:]))))
    for k in range(2):
        path[-1][k] += coast*(path[-1][k]-path[-2][k])
    mark = rng.randrange(1, len(path)-1) if len(path) > 2 else 0
    points = []
    for i, b in enumerate(path):
        a, c = path[max(0, i-1)], path[min(len(path)-1, i+1)]
        n = max(2, round(pace*hz*rng.uniform(.65, 1.35)))
        for j in range(n):
            u = (j+.5)/n
            point = []
            for k, limit in enumerate([10, 3]):
                v = b[k]+.5*(a[k]-b[k])*(1-u)**2+.5*(c[k]-b[k])*u*u
                direct = b[k]+.5*((a if u < .5 else c)[k]-b[k])*abs(2*u-1)
                x = v*(1-bend)+direct*bend+side*.06*cos(pi*u)+rng.gauss(0, .032)
                point.append(min(limit, max(0, x)))
            points.append(point)
            if pause and i == mark and j == n//2:
                # Keep sampling a hesitant finger as it turns.
                for _ in range(round(.07*hz)):
                    points.append([v+rng.gauss(0, .023) for v in point])
    xy = " ".join(f"{v:.5f}" for p in points for v in p)
    times = " ".join(f"{i/hz:.5f}" for i in range(len(points)))
    return (len(points)-1)/hz, xy, times


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=732852)
    args = parser.parse_args()
    for i, (name, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases.split("|")):
            prefix, _, word = phrase.rpartition(" ")
            for k in range(64):
                rng = Random(args.seed+i*10000+j*100+k)
                pause = k%2 == 1
                print(word, prefix, *gesture(word, rng, pause), "gesture", name, "pause" if pause else "fast", sep="\t")
