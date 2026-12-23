"""Preselected short intents with standard and exaggerated thumb drift."""
import math
import random
import sys

from contrast import swipe

groups = {
    "everyday": "the|and|at the|of the|with the|you and|me and|black and|are|for|has|had|that|were|out of|in|on|to|she|what if|there|where|not|just|with|it|hi|he|or|you|we|their",
    "messages": "tmr|see you tmr|tmrw|tbr|tbf|tbt|tbd|ig|yeah ig|idk|ikr|ama|rn|lol|tbh|btw|fr|ngl|brb|omw|lmk|smh|wyd|hmu|nah|wtf|ok|yep|yo|pls|yall|irl",
    "names": "anna|anne|ask anna|text anne|alex|dan|sam|amy|joe|john|tom|mary|will|june|ben|mike",
    "specific": "subagent|subagents|the clipboard|a worktree|my keyboard|the headphones|the battery|check the repo|a passkey|the compiler|slopaganda|friendslop|tokenmaxxing|ultraprocessed|the tournament|a subscription",
}

for group_id,(group,phrases) in enumerate(groups.items()):
    for i,phrase in enumerate(phrases.split("|")):
        prefix,_,target = phrase.rpartition(" ")
        for attempt in range(100):
            seed = (31721400 if "--check" in sys.argv else 21619400) + group_id*10000 + 181*i + attempt
            duration, xy = swipe(target,seed)
            count = len(xy.split())//2
            mode = "normal" if attempt < 50 else "drift"
            if mode == "drift":
                rng = random.Random(seed+105501)
                angle = rng.uniform(0,2*math.pi)
                amount = rng.uniform(.4,1.12)
                start = rng.uniform(.10,.65)
                vals = list(map(float,xy.split()))
                for j in range(count):
                    t = max(0,(j/(count-1)-start)/(1-start))
                    distance = amount*t*t*(3-2*t)
                    vals[2*j] = min(10,max(0,vals[2*j]+distance*math.cos(angle)))
                    vals[2*j+1] = min(3,max(0,vals[2*j+1]+distance*.75*math.sin(angle)))
                xy = " ".join(f"{v:.5f}" for v in vals)
            times = " ".join(str(t*duration/(count-1)) for t in range(count))
            print(target,prefix,duration,xy,times,"gesture",group,mode,sep="\t")
