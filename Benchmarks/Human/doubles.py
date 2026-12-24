"""Generate double-letter replays from English sentences, independent of the model."""
import argparse
from pathlib import Path
import re

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sentences", type=Path)
args = parser.parse_args()

seen = set()
for line in args.sentences.read_text().splitlines():
    for phrase in re.split("[^a-z' ]+", line.lower().replace("’", "'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?", phrase)
        for left, word in zip(["_"] + words, words):
            if word in seen or not 6 <= len(word) <= 13 or not word.isalpha():
                continue
            seen.add(word)
            pairs = list(re.finditer(r"([a-z])\1", word))
            if not pairs:
                continue
            print("clean", word, word, left, sep="\t")
            for pair in pairs:
                i, j = pair.span()
                c = word[i]
                extra = word[:i] + c + word[i:]
                # Keep stretched vowels, end emphasis and runs of four
                # as literal controls. Include all internal consonant pairs,
                # even in short or uncommon words the editor may leave alone.
                if c in "aeiouy" or i == 0 or j == len(word):
                    print("emphasis", extra, extra, left, sep="\t")
                else:
                    print("extra", word, extra, left, sep="\t")
                    print("missing", word, word[:i] + word[i+1:], left, sep="\t")
                    long_run = word[:i] + c + extra[i:]
                    print("extended", long_run, long_run, left, sep="\t")
