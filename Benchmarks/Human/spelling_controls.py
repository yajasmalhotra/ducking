"""Screen entire English lists or replay files for plausible system-assisted edits."""
import argparse
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
group = parser.add_mutually_exclusive_group(required=True)
group.add_argument("--dictionary", type=Path, help="One word per line, including capitalized entries")
group.add_argument("--inputs", type=Path, nargs="+", help="Space.swift replay files")
args = parser.parse_args()
ranks = [w for w in Path("Engine/recognized.txt").read_text().splitlines() if not w.startswith("#")]


def variants(word):
    # Superset of candidate patterns. Enumerate all internal substitutions,
    # omissions, swaps and transfers of a repeated letter before seeing labels.
    for i in range(1, len(word)-1):
        yield word[:i] + word[i+1:]
        for c in "abcdefghijklmnopqrstuvwxyz":
            yield word[:i] + c + word[i+1:]
        yield word[:i] + word[i:i+2][::-1] + word[i+2:]
        if word[i-1] == word[i]:
            shorter = word[:i] + word[i+1:]
            for j in range(len(shorter)):
                yield shorter[:j] + shorter[j] + shorter[j:]


eligible = {raw for word in ranks[:4096] if word.isascii() and word.isalpha() and 7 <= len(word) <= 14
            for raw in variants(word) if len(raw) >= 7 and raw != word}
eligible.difference_update(ranks[:12000])
if args.dictionary:
    for word in sorted(set(args.dictionary.read_text().lower().split()) & eligible):
        print("dictionary", word, word, "_", sep="\t")
else:
    for source in args.inputs:
        with source.open() as rows:
            for line in rows:
                if line.split("\t")[2] in eligible:
                    print(line, end="")
