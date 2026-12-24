"""Compare matching tab-separated runs from Autocorrect.swift."""
from collections import Counter, defaultdict
import sys

counts = defaultdict(Counter)
times = [[], []]
with open(sys.argv[1]) as before, open(sys.argv[2]) as after:
    for a,b in zip(before,after,strict=True):
        row = a.rstrip().split("\t")
        new = b.rstrip().split("\t")
        assert row[:4] == new[:4]
        group,target,raw,_ = row[:4]
        c = counts[group]
        c["total"] += 1
        for i,r in enumerate((row,new)):
            c["correct",i] += r[4] == target
            c["wrong",i] += r[4] not in (raw,target)
            times[i].append(int(r[5]))
        c["lost"] += row[4] == target and new[4] != target
        c["added wrong"] += new[4] not in (raw,target,row[4])
for group,c in counts.items():
    print(group,c["total"],"correct",c["correct",0],c["correct",1],
          "wrong",c["wrong",0],c["wrong",1],"lost",c["lost"],"added wrong",c["added wrong"])
for t in times:
    t.sort()
    print("median/p95/p99 us",*(t[int(len(t)*q)]/1000 for q in (.5,.95,.99)))
