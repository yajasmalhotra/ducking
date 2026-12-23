"""Generate simulated typing mistakes or score the visible prediction strip."""
import argparse
from collections import Counter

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


def cases(phrases):
    for group, prefix, word in phrases:
        if not prefix or not word.isascii() or not word.isalpha() or len(word) < 5:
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
    args = parser.parse_args()
    samples = cases(prompts(args.prompts))
    if not args.score:
        for _, prefix, _, _, fragment in samples:
            print(prefix, fragment, sep="\t")
    else:
        counts = Counter()
        with open(args.score) as rows:
            for (group, _, word, kind, fragment), row in zip(samples, rows, strict=True):
                offered = row.lower().rstrip("\n").split("\t")
                assert offered[0] in ("", fragment)
                key = group, kind
                counts[key, "n"] += 1
                counts[key, "hit"] += word in offered[1:]
        for key in sorted({k for k, _ in counts}):
            print(*key, counts[key, "hit"], "/", counts[key, "n"])
