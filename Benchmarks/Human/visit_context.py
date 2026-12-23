"""Reuse identical noisy motions after cues for competing words."""
import sys
from contrast import swipe

# Compare the same input with and without the cue. A good completion
# after one prefix can be wrong after another.
groups = [
    ("the", "three", "out of", "there are"),
    ("the", "three", "this is", "one two"),
    ("is", "its", "where", "one of"),
    ("we", "were", "can", "we"),
    ("or", "our", "one", "one of"),
    ("he", "here", "does", "come"),
    ("to", "two", "going", "one or"),
    ("for", "four", "thank you", "two plus"),
    ("at", "art", "look", "modern"),
    ("by", "buy", "written", "want to"),
]
for i, (a,b,cue_a,cue_b) in enumerate(groups):
    for j, (target, cue) in enumerate([(a,cue_a),(b,cue_b)]):
        for k in range(100):
            seed = (4287231 if "--check" in sys.argv else 7263929) + 1000*i+200*j+k
            duration, xy = swipe(target, seed)
            n = len(xy.split()) // 2
            times = " ".join(str(t*duration/(n-1)) for t in range(n))
            for prefix in ("",cue):
                print(target, prefix, duration, xy, times, "gesture", a+"/"+b, sep="\t")
