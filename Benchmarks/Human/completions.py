"""Generate simulated typing mistakes or score the visible prediction strip."""
import argparse
from collections import Counter
from contextlib import ExitStack
from random import Random

examples = {
    "conversation": (
        "thanks for helping|good morning|see you later|i should|check the comments|"
        "take a break|on the phone|some coffee|i'm not going|a little|catch a train"
    ),
    "specific": (
        "vibe coding|parallel subagents|harness engineering|tool calling|context window|"
        "semantic search|neural network|agent orchestration|doom scrolling|aura farming|"
        "weather whiplash|rage baiting|prompt caching|coding agents|agentic workflows|"
        "chronically online|a screenshot|parallel worktrees|context compaction|"
        "agent skills|machine learning"
    ),
    "controls": (
        "vibe check|parallel parking|harness straps|tool storage|context switching|"
        "semantic meaning|neural pathways|agent number|doom metal|aura reading|"
        "weather forecast|prompt response|coding challenge|agentic systems|"
        "a sweater|group project|parallel lines|context clues|"
        "agent orange|machine washable|inference costs"
    ),
}

neighbor = {c: row[(i + 1) if i + 1 < len(row) else i - 1]
            for row in ("qwertyuiop", "asdfghjkl", "zxcvbnm") for i, c in enumerate(row)}


def cases(phrases, varied=False, complete=False):
    rng = Random(357719)
    for group, prefix, word in phrases:
        if not prefix or not word.isascii() or not word.isalpha() or len(word) < 5:
            continue
        if complete:
            pos = rng.randrange(1, len(word)-1)
            yield group, prefix, word, "whole", word
            yield group, prefix, word, "missing", word[:pos] + word[pos+1:]
            yield group, prefix, word, "extra", word[:pos+1] + word[pos:]
            yield group, prefix, word, "adjacent", word[:pos] + neighbor[word[pos]] + word[pos+1:]
            continue
        if varied:
            # Pair a dropped key with the *same number of clean taps*.
            # Exercise the first interior tap through the penultimate one.
            length = rng.randint(3, min(8, len(word) - 2))
            pos = rng.randrange(1, length)
            yield group, prefix, word, "clean", word[:length]
            yield group, prefix, word, "skip", word[:pos] + word[pos+1:length+1]
            continue
        n = min(len(word) - 1, max(4, len(word) * 2 // 3))
        stem = word[:n]
        i = n // 2
        yield group, prefix, word, "clean", stem
        yield group, prefix, word, "nearby", stem[:i] + neighbor[stem[i]] + stem[i+1:]
        if stem[i] != stem[i-1]:
            yield group, prefix, word, "swap", stem[:i-1] + stem[i] + stem[i-1] + stem[i+1:]
        yield group, prefix, word, "skip", stem[:i] + stem[i+1:]
        yield group, prefix, word, "repeat", stem[:i+1] + stem[i:]


def prompts(path):
    if path:
        with open(path) as rows:
            for row in rows:
                word, prefix, *_ = row.rstrip("\n").split("\t")
                yield "recorded", prefix, word
    else:
        for group, phrases in examples.items():
            for phrase in phrases.split("|"):
                prefix, _, word = phrase.rpartition(" ")
                yield group, prefix, word


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompts", help="TSV from the public swipe replay, words only")
    parser.add_argument("--score", help="output from Completions.swift")
    parser.add_argument("--baseline", help="compare --score against an earlier run")
    parser.add_argument("--highlight", action="store_true", help="score highlighted words from --highlight output")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--complete", action="store_true", help="check complete words and one-key errors")
    mode.add_argument("--varied", action="store_true", help="vary prefix length and missing key")
    args = parser.parse_args()
    if args.baseline and not args.score:
        parser.error("--baseline requires --score")
    samples = cases(prompts(args.prompts), varied=args.varied, complete=args.complete)
    if not args.score:
        for _, prefix, _, _, fragment in samples:
            print(prefix, fragment, sep="\t")
    else:
        counts = Counter()
        with ExitStack() as files:
            inputs = [files.enter_context(open(path)) for path in (args.score, args.baseline) if path]
            for (group, _, word, kind, fragment), *rows in zip(samples, *inputs, strict=True):
                options = [row.lower().rstrip("\n").split("\t") for row in rows]
                highlights = [row.pop(0) for row in options] if args.highlight else []
                assert all(row[0] in ("", fragment) for row in options)
                hit = word == highlights[0] if args.highlight else word in options[0][1:]
                key = group, kind
                counts[key, "n"] += 1
                counts[key, "hit"] += hit
                if args.baseline:
                    old = word == highlights[1] if args.highlight else word in options[1][1:]
                    if args.highlight:
                        assert sorted(options[0]) == sorted(options[1])
                        counts[key, "highlightChanged"] += highlights[0] != highlights[1]
                        counts[key, "newHighlight"] += bool(highlights[0]) and not highlights[1]
                    counts[key, "before"] += old
                    counts[key, "gain"] += hit and not old
                    counts[key, "loss"] += old and not hit
                    counts[key, "firstChanged"] += options[0][1:2] != options[1][1:2]
        for key in sorted({k for k, _ in counts}):
            metrics = ("before", "gain", "loss", "firstChanged") if args.baseline else ()
            if args.baseline and args.highlight:
                metrics += ("highlightChanged", "newHighlight")
            print(*key, counts[key, "hit"], "/", counts[key, "n"],
                  *(f"{m}={counts[key, m]}" for m in metrics))
