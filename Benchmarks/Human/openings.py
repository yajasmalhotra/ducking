"""Filter spelling controls or compare paired Space.swift sentence replays."""
import argparse
from base64 import b64decode
from collections import Counter, defaultdict
import json
from pathlib import Path
import sys


def swaps():
    # Generate the intended word first. Space.swift passes only the raw
    # letters into the editor. Keep valid alternatives as ambiguity tests.
    words = (line.strip() for line in Path("Engine/recognized.txt").read_text().splitlines()
             if not line.startswith("#"))
    for rank, word in enumerate(words):
        if rank >= 3000:
            break
        if not (word.isascii() and word.isalpha() and 5 <= len(word) <= 14):
            continue
        for i in range(len(word) - 1):
            if word[i] != word[i + 1]:
                raw = word[:i] + word[i + 1] + word[i] + word[i + 2:]
                print("swap", word, raw, "_", sep="\t")


def controls():
    # Exercise all controls with at least one unseen window, a necessary
    # condition for the added pass. Keep both centered and jittered samples.
    windows = b64decode(json.loads(Path("Engine/context.txt").read_text())["spelling"]["windows"])
    for line in sys.stdin:
        word = line.split("\t")[2]
        assert word.isascii() and word.isalpha() and word.islower()
        code = 0
        for i, digit in enumerate([ord(c)-96 for c in word]+[0]):
            code = (code % 27**3)*27 + digit
            if i >= 2 and not windows[code//8] & (1 << (code%8)):
                print(line, end="")
                break


def compare(before, after, contextual=False, highlight=False):
    groups = defaultdict(Counter)
    with before.open() as a, after.open() as b:
        for left, right in zip(a, b, strict=True):
            x, y = (line.rstrip("\n").split("\t") for line in (left, right))
            if highlight:
                assert len(x) in (8, 9) and len(x) == len(y)
                x.pop(-4)
                y.pop(-4)
            assert len(x) in (7, 8, 9) and x[:-3] == y[:-3]
            kind, target, raw, prefix = x[:4]
            assert (contextual or prefix == "_") and raw.islower()
            old, new = x[-3].lower(), y[-3].lower()
            c = groups[kind]
            c["inputs"] += 1
            c["correct before"] += old == target
            c["correct after"] += new == target
            c["lost"] += old == target and new != target
            c["wrong before"] += old not in (target, raw)
            c["wrong after"] += new not in (target, raw)
            c["added wrong"] += new not in (target, raw, old)
            c["changed"] += x[-3] != y[-3]
            if len(x) == 9:
                # The comparison above also verifies that adaptive tap
                # targets produced the same pre-Space text in each run.
                typed = x[-4].lower()
                c["remapped"] += typed != raw
                c["wrong replacement before"] += old not in (typed, target)
                c["wrong replacement after"] += new not in (typed, target)
                c["new wrong replacement"] += new not in (typed, target, old)
                c["lost correct taps"] += typed == target and new != target and old == target
            c["new preview mismatch"] += new != old and new != raw and y[-3] != y[-2]
            c["failed undo"] += y[-1] != "true"
            if not contextual:
                c["lost initial capital"] += not y[-3][0].isupper()
    for kind, stats in groups.items():
        print(kind, dict(stats))


def trace(path):
    """Separate adaptive key changes from Space edits in --record-taps output."""
    counts = Counter()
    with path.open() as source:
        for line in source:
            _, target, raw, _, _, typed, output, center, undo = line.rstrip("\n").split("\t")
            assert undo == "true"
            typed, output = typed.lower(), output.lower()
            if output in (target, raw):
                continue
            counts["wrong"] += 1
            if typed != output:
                counts["Space only" if typed == raw else "both"] += 1
                continue
            counts["touch only"] += 1
            duplicate = any(typed[i] == typed[i-1] and typed[:i]+typed[i+1:] == target
                            for i in range(1, len(typed)))
            if duplicate:
                counts["touch only with duplicate"] += 1
                counts["duplicate with correct center"] += center.lower() == target
    print(path.name, dict(counts))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--contextual", action="store_true", help="Compare lowercase runs with preceding text")
    parser.add_argument("--trace", action="store_true", help="Attribute wrong outputs in --record-taps runs")
    parser.add_argument("--controls", action="store_true")
    parser.add_argument("--swaps", action="store_true", help="Generate adjacent swaps for Space.swift --sentence")
    parser.add_argument("--highlight", action="store_true", help="Both runs used --record-highlight")
    parser.add_argument("runs", type=Path, nargs="*")
    args = parser.parse_args()
    if args.swaps:
        if args.runs or args.controls or args.highlight or args.contextual or args.trace:
            parser.error("Use --swaps alone")
        swaps()
    elif args.trace and args.runs and not (args.controls or args.highlight or args.contextual):
        for path in args.runs:
            trace(path)
    elif args.trace:
        parser.error("--trace requires one or more --record-taps runs and no other flags")
    elif args.controls and not args.runs and not args.contextual and not args.highlight:
        controls()
    elif not args.controls and len(args.runs) == 2:
        compare(*args.runs, contextual=args.contextual, highlight=args.highlight)
    else:
        parser.error("Specify --controls or provide two Space.swift runs")
