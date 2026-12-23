"""Generate independent correction attempts, future swipes and competing controls."""
import sys
from contrast import swipe

# Keep the prefix identical on both sides so context cannot solve the test alone.
pairs = [
    ("we", "ate", "are"), ("they", "ate", "are"), ("you", "ate", "are"),
    ("they", "are", "ate"), ("we", "are", "ate"), ("you", "are", "ate"),
    ("we", "got", "get"), ("they", "get", "got"),
    ("i", "sent", "send"), ("you", "gave", "have"),
    ("the", "shot", "slot"), ("my", "shirt", "short"),
    ("the", "form", "farm"), ("the", "farm", "form"),
    ("we", "rise", "ride"), ("the", "cost", "cast"),
    ("a", "plan", "pain"), ("a", "test", "text"),
    ("the", "list", "lost"), ("at", "home", "hope"),
    ("you", "feed", "feel"), ("my", "mom", "mum"),
    ("the", "bill", "ball"), ("the", "ball", "bill"),
    ("a", "case", "cake"), ("it", "was", "has"),
    ("the", "best", "beat"), ("that", "thing", "think"),
    ("the", "lake", "late"), ("the", "side", "site"),
    ("a", "note", "vote"), ("the", "road", "read"),
    ("that", "night", "light"), ("the", "team", "term"),
    ("yeah", "ig", "if"), ("only", "if", "ig"),
    ("say", "hi", "ho"), ("a", "subagent", "agent"),
]
if "--phrases" in sys.argv:
    for i, (prefix, intended, other) in enumerate(pairs[:3]):
        for j in range(156):
            seed = (3823710 if "--check" in sys.argv else 2793171) + i*1000 + 2*j
            role = "teach" if j < 20 else "confirm" if j < 36 else "future" if j < 96 else "control"
            corrected = role in ("teach", "future")
            target = intended if corrected else other
            next_word = ("dinner", "lunch", "breakfast")[i] if corrected else ("ready", "coming", "right")[i]
            print(i, prefix, target, role, *swipe(target, seed), next_word, *swipe(next_word, seed+1), sep="\t")
    sys.exit()

for i, (prefix, intended, other) in enumerate(pairs):
    for j in range(140):
        seed = (719903 if "--check" in sys.argv else 169731) + 191*i + j
        if j == 20 and "--confirm" in sys.argv:
            for k in range(16):
                print(i, prefix, other, "confirm", *swipe(other, seed+130+k), sep="\t")
        target = intended if j < 80 else other
        group = "teach" if j < 20 else "future" if j < 80 else "control"
        print(i, prefix, target, group, *swipe(target, seed), sep="\t")
