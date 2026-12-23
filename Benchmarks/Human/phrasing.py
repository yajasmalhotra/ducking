"""Replay the same motions with and without a prefix, on both sides of each ambiguity."""
import sys

from contrast import swipe

pairs = [
    ("there's a typo", "i'm going to"),
    ("a typo", "want to"),
    ("made another typo", "on the top"),
    ("and a fork", "out the form"),
    ("grab a fork", "submit this form"),
    ("with my fork", "an application form"),
    ("please fold", "need some food"),
    ("can you edit", "the next exit"),
    ("an easy quiz", "please quit"),
    ("a short clip", "call a cop"),
    ("the team logo", "the front lock"),
    ("open the file", "can you fill"),
    ("video clips", "two clicks"),
    ("your new post", "much it cost"),
    ("the new font", "i just don't"),
    ("you can undo", "he went under"),
    ("a voice memo", "the main menu"),
    ("local git repo", "a long rope"),
    ("push the code", "a cold coke"),
    ("a useful tool", "me too"),
    ("use dark mode", "need some more"),
    ("the zip code", "a thick coat"),
    ("you can paste", "at this rate"),
    ("check the link", "what you like"),
    ("tap to mute", "take a minute"),
    ("the latest patch", "watch the match"),
    ("a bike lane", "running so late"),
    ("a green lime", "on the line"),
    ("the stone wall", "in the hall"),
    ("the right word", "back to work"),
    ("the first time", "i can type"),
    ("send that text", "the next test"),
]

for i, pair in enumerate(pairs):
    for j, phrase in enumerate(pair):
        prefix, _, target = phrase.rpartition(" ")
        for attempt in range(50):
            seed = (8725461 if "--check" in sys.argv else 3742510) + 141*i + 57*j + attempt
            duration, xy = swipe(target.replace("'", ""), seed)
            n = len(xy.split())//2
            times = " ".join(str(k*duration/(n-1)) for k in range(n))
            for context in ("", prefix):
                group = ("item" if j == 0 else "control") + ("Cue" if context else "Plain")
                print(target, context, duration, xy, times, "gesture", group, sep="\t")
