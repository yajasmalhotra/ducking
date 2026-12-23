"""Replay identical swipe motions in two messages with different punctuation."""
import argparse
from random import Random
import sys

from sequence import gesture

# Each phrase ends with a swiped word followed by a tapped word.
development = [
    ("they were happy", "i think we're happy"),
    ("we were going", "maybe we're going"),
    ("you were right", "i know we're right"),
    ("where were you", "we're late"),
    ("were they", "we're ready"),
    ("were we", "we're leaving"),
    ("on its way", "i think it's fine"),
    ("at its best", "maybe it's better"),
    ("for its size", "i know it's hard"),
    ("its name", "it's been"),
    ("its own", "it's time"),
    ("its owner", "it's cold"),
    ("that went well today", "i think we'll see"),
    ("as well as", "maybe we'll get"),
    ("well done", "we'll call"),
    ("well worth", "we'll meet"),
    ("well known", "we'll start"),
    ("feeling ill today", "i think i'll go"),
    ("ill effects", "i'll bring"),
    ("she lets me", "let's grab"),
    ("it lets you", "let's talk"),
]
check = [
    ("people were waiting", "guess we're waiting"),
    ("there were no", "now we're home"),
    ("both were working", "we're working"),
    ("why were they", "we're almost"),
    ("were those", "we're still"),
    ("were these", "we're together"),
    ("lost its shape", "hope it's good"),
    ("found its place", "now it's clear"),
    ("with its tail", "guess it's possible"),
    ("its color", "it's raining"),
    ("its job", "it's really"),
    ("its price", "it's getting"),
    ("doing well lately", "guess we'll have"),
    ("really well together", "then we'll find"),
    ("well played", "we'll need"),
    ("well deserved", "we'll send"),
    ("well written", "we'll try"),
    ("became ill yesterday", "maybe i'll come"),
    ("ill health", "i'll check"),
    ("he lets us", "let's find"),
    ("this lets people", "let's leave"),
]

# Written after freezing the Build 62 model. Include questions, plural
# subjects, ambiguous modifiers and less predictable conversational words.
challenge = [
    ("the tickets were sold", "we're sold"),
    ("my parents were busy", "we're busy"),
    ("the files were missing", "we're missing"),
    ("these were supposed", "we're supposed"),
    ("were any", "we're finally"),
    ("were our", "we're invited"),
    ("remember its password", "remember it's optional"),
    ("check its status", "i think it's safe"),
    ("if its battery", "if it's broken"),
    ("its only", "it's absolutely"),
    ("its first", "it's nearly"),
    ("its last", "it's over"),
    ("it ended well yesterday", "we'll text"),
    ("went well enough", "we'll figure"),
    ("well established", "we'll decide"),
    ("well organized", "we'll pick"),
    ("well prepared", "we'll probably"),
    ("he fell ill overnight", "i'll drive"),
    ("ill intent", "i'll explain"),
    ("the site lets visitors", "let's order"),
    ("the system lets anyone", "let's split"),
]

def recorded():
    # Use only adjacent recorded prompts whose two-word window verifies
    # the continuation. Preserve the actual earlier motion and timestamps.
    pending = None
    for line in sys.stdin:
        row = line.rstrip("\n").split("\t")
        if pending is not None and row[0].isascii() and row[0].isalpha():
            expected = (pending[1].split()+[pending[0]])[-2:]
            if row[1].split() == expected:
                print(*pending[:5],row[0],sep="\t")
        pending = row if row[5] == "gesture" and row[0] in (
            "we're","were","it's","its","we'll","well","ill","i'll","let's","lets"
        ) else None


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check",action="store_true")
    mode.add_argument("--challenge",action="store_true")
    parser.add_argument("--count",type=int,default=32)
    parser.add_argument("--both",action="store_true")
    parser.add_argument("--recorded",action="store_true")
    args = parser.parse_args()
    if args.recorded:
        recorded()
        sys.exit()
    pairs, start = development, 704113
    if args.check:
        pairs, start = check, 341290
    if args.challenge:
        pairs, start = challenge, 892384
    for i, pair in enumerate(pairs):
        for attempt in range(args.count):
            seed = start+i*100+attempt
            motion = None
            for phrase in pair:
                stem, right = phrase.rsplit(" ",1)
                left, _, word = stem.rpartition(" ")
                path = gesture(word.replace("'",""),Random(seed),attempt%2==1)
                assert motion is None or motion == path
                motion = path
                end = gesture(right,Random(seed+400000),attempt%3==2) if args.both else ()
                print(word, left, *path, right, *end, sep="\t")
