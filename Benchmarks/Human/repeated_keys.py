"""Compare both readings of ambiguous swipes against predetermined continuations."""
import argparse
from itertools import groupby
from contrast import swipe

# Within each pair, vary only the next word. The finger motion is identical.
trials = [
    "go to work|too far", "talk to her|too much", "drive to town|too fast",
    "get to school|too close", "left to eat|too early", "come to dinner|too late",
    "seems to me|too cold", "went to bed|too soon", "eat to live|too little",
    "run to class|too slowly", "write to friends|too many", "try to help|too often",
    "sort of thing|off topic", "end of day|off duty", "right of way|off screen",
    "sound of music|off please", "sign of life|off now", "top of mind|off the",
    "we feel better|fell asleep", "i feel fine|fell down", "they feel lucky|fell behind",
    "we feel safe|fell over", "you feel good|fell apart", "people feel sick|fell into",
    "we meet again|met yesterday", "you meet up|met before", "they meet weekly|met last",
    "i meet clients|met someone", "friends meet here|met there",
    "only good ideas|god knows", "the good news|god of", "a good morning|god who",
]

check = [
    "go to lunch|too hard", "talk to everyone|too loudly", "arrive to find|too early",
    "send to everyone|too many", "grow to love|too quickly", "came to visit|too late",
    "take to court|too long", "work to pay|too much", "get to know|too excited",
    "run to catch|too far", "close to home|too soon", "move to florida|too slowly",
    "one of them|off payment", "back of house|off now", "part of this|off campus",
    "time of year|off work", "start of next|off with", "some of those|off days",
    "we feel great|fell out", "they feel fine|fell short", "you feel sad|fell asleep",
    "i feel tired|fell backwards", "people feel bad|fell down", "we feel happy|fell through",
    "we meet monthly|met earlier", "they meet again|met yesterday", "you meet regularly|met once",
    "i meet friends|met last", "friends meet outside|met online",
    "only good things|god forbid", "the good thing|god who", "a good job|god named",
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--both", action="store_true")
    args = parser.parse_args()
    for i, pair in enumerate(check if args.check else trials):
        left, endings = pair.split(" ", 1)
        forms = endings.split("|")
        if len({tuple(k for k, _ in groupby(e.split()[0])) for e in forms}) != 1:
            raise ValueError(f"Expected identical key sequences in {pair}")
        for ending in forms:
            word, right = ending.split()
            for j in range(32):
                seed = (9271503 if args.check else 8342007) + i*200 + 2*j
                duration, xy = swipe(word, seed)
                if args.both:
                    print(left, word, right, duration, xy, *swipe(right, seed+1), sep="\t")
                else:
                    n = len(xy.split())//2
                    times = " ".join(str(duration*k/(n-1)) for k in range(n))
                    print(word, left, duration, xy, times, right, sep="\t")


if __name__ == "__main__":
    main()
