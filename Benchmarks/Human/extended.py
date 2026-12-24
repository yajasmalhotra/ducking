"""Build clean spelling controls or filter motor trials by exact extended vocabulary membership."""
import argparse
from pathlib import Path
import re
import struct
import sys


def entries():
    data = Path("Engine/detail.bin").read_bytes()
    assert data[:4] == b"DSW1"
    offsets = struct.unpack_from("<677I", data, 4)
    header = 4 + 677*4
    assert offsets[0] == 0 and len(data) == header + offsets[-1]*16
    for bucket, (lo, hi) in enumerate(zip(offsets, offsets[1:])):
        first, last = chr(97 + bucket//26), chr(97 + bucket%26)
        for i in range(lo, hi):
            code, = struct.unpack_from("<Q", data, header + i*16)
            inner = "".join(chr(97 + ((code >> (5*j)) & 31)) for j in range((code >> 60)-2))
            yield first + inner + last


parser = argparse.ArgumentParser(description=__doc__)
mode = parser.add_mutually_exclusive_group(required=True)
mode.add_argument("--omissions", action="store_true",
                  help="All internal omissions from the top 12,000 that also occur in the extended vocabulary")
mode.add_argument("--dictionary", type=Path, help="One word per line")
mode.add_argument("--sentences", type=Path, help="English sentence file used by motor.py")
mode.add_argument("--inputs", type=Path, nargs="+", help="Space.swift replay files")
args = parser.parse_args()
vocabulary = set(entries())
if args.omissions:
    ranked = Path("Engine/recognized.txt").read_text().splitlines()
    words = [word for word in ranked if not word.startswith("#")][:12000]
    for word in words:
        if not (word.isascii() and word.isalpha() and 8 <= len(word) <= 15):
            continue
        # Keep both readings when the raw spelling maps to multiple targets.
        for raw in sorted({word[:i] + word[i+1:] for i in range(2, len(word)-2)} & vocabulary):
            print("omission", word, raw, "the", sep="\t")
elif args.dictionary:
    for word in sorted(vocabulary.intersection(args.dictionary.read_text().lower().split())):
        print("dictionary", word, word, "the", sep="\t")
elif args.sentences:
    seen = set()
    for line in args.sentences.read_text().splitlines():
        for phrase in re.split("[^a-z' ]+", line.lower().replace("’", "'")):
            words = re.findall("[a-z]+(?:'[a-z]+)?", phrase)
            for left, word in zip(["_"] + words, words):
                if word in vocabulary and word not in seen:
                    print("natural", word, word, left, sep="\t")
                    seen.add(word)
else:
    # Select by raw input only, without looking at intended spellings.
    for source in args.inputs:
        with source.open() as rows:
            for line in rows:
                if line.split("\t")[2] in vocabulary:
                    sys.stdout.write(line)
