"""Compare identical motor noise on neighboring targets. Emit the Replay TSV format."""
import sys
from contrast import swipe

# Every prefix in a pair gets the same 100 motor seeds on both targets.
groups = {
    "dev": [
        ("ig if", ["", "yeah", "sure", "only", "what", "even", "ok", "fine"]),
        ("it of", ["", "one", "take", "out", "do"]),
        ("hi oh", ["", "say", "well"]),
        ("ik ok", ["", "yeah", "is that"]),
        ("idk idc", ["", "honestly"]),
    ],
    "check": [
        ("ig if", ["", "well", "cool", "i wonder", "see", "works", "alright", "but"]),
        ("it of", ["", "instead", "send", "end", "try"]),
        ("hi oh", ["", "tell her", "like"]),
        ("ik ok", ["", "sounds", "lol"]),
        ("idk idc", ["", "man"]),
    ],
}
split = sys.argv[1]
seed = {"dev": 130053, "check": 908710}[split]
for words, prefixes in groups[split]:
    for prefix in prefixes:
        for word in words.split():
            for j in range(100):
                print(word, prefix, *swipe(word, seed+j), sep="\t")
        seed += 173
