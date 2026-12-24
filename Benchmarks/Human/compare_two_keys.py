"""Score paired suggestion replays of the synthetic two-key prompts."""
from collections import Counter,defaultdict
import sys

totals = defaultdict(Counter)
with open(sys.argv[1]) as old, open(sys.argv[2]) as new:
    for a,b in zip(old,new,strict=True):
        x,y = a.rstrip().split("\t"),b.rstrip().split("\t")
        assert x[:4] == y[:4]
        kind, target, raw, left = x[:4]
        prev, now = [z[4].lower().split("|") for z in (x,y)]
        c = totals[kind]
        c["N"] += 1
        c["first before"] += prev[0] == target
        c["first after"] += now[0] == target
        c["either before"] += target in prev
        c["either after"] += target in now
        c["lost"] += target in prev and target not in now
for group,counts in totals.items():
    print(group, dict(counts))
