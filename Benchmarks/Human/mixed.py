"""Swipe a predetermined word, then tap its right neighbor exactly."""
import argparse
from pathlib import Path
from contrast import swipe

# Alternate subjects and meanings. Keep both sides of an ambiguous swipe.
targets = [
    "we ate dinner", "we are ready", "they ate breakfast", "they are hungry",
    "you ate lunch", "you are coming", "we ate pizza", "we are here",
    "they ate something", "they are working", "you ate together", "you are right",
]
other = [
    "good morning", "food poisoning", "pretty good idea", "some food for",
    "they will be", "did well today", "go to work", "go too far",
    "an app for", "i am going", "we met before", "can meet up",
    "the food was", "a good time", "to meet you", "you met her",
    "come in here", "turn on the", "lots of people", "turn off my",
    "a big deal", "a bit more", "out of town", "ask if they",
    "how are you", "it is fine", "tell us about", "he is working",
    "call me back", "did we meet", "in my house", "give it back",
    "just got home", "from the store", "this is true", "you can see",
    "lmk if you", "yeah ig so", "well idk yet", "i feel like",
]


def emit(prefix, word, right, duration, xy, times):
    print(word, prefix, duration, xy, times, right, sep="\t")


def generated(phrases, seed):
    for i, phrase in enumerate(phrases):
        head, right = phrase.rsplit(" ", 1)
        prefix, _, word = head.rpartition(" ")
        for trial in range(80):
            duration, xy = swipe(word, seed+1000*i+trial)
            n = len(xy.split())//2
            times = " ".join(str(duration*j/(n-1)) for j in range(n))
            emit(prefix, word, right, duration, xy, times)


def recorded(path):
    # Keep adjacent rows only where the next row's own verified cue
    # matches the target and the preceding word (if present).
    previous = None
    for line in path.open():
        row = line.rstrip().split("\t")
        if previous is not None and previous[5] == "gesture":
            word, prefix, duration, xy, times, _ = previous
            right = row[0]
            if (row[1].split() == (prefix.split()+[word])[-2:]
                    and right.isalpha() and 2 <= len(right) <= 14):
                emit(prefix, word, right, duration, xy, times)
        previous = row


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--recorded",type=Path)
    parser.add_argument("--controls",action="store_true")
    parser.add_argument("--check",action="store_true")
    args = parser.parse_args()
    if args.recorded:
        recorded(args.recorded)
    else:
        generated(other if args.controls else targets,
                  (3568182 if args.check else 7493611)+(113003 if args.controls else 0))
