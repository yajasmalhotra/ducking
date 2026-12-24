"""Compile independent short-word ranks and observed spelling patterns."""
import argparse
from base64 import b64encode
import hashlib
from itertools import chain
import json
import math
from pathlib import Path
import re

from lexicon import ENGINE, SOURCE


def compile_spelling(source):
    data = source.read_bytes()
    if hashlib.sha256(data).hexdigest() != "b206f6daf6c60aa163800d6cd92b9ca0d0c891e4500c8e6a3e30df5a079bcb19":
        raise ValueError("Expected " + SOURCE.replace("_100000.", "_1000000."))
    ranked = data.decode().splitlines()
    # Quantized log2 ranks. 255 denotes no independent support.
    short = bytearray([255]) * 26**3
    for rank, word in enumerate(ranked[:50000], 1):
        if re.fullmatch("[a-z]{3}", word):
            a, b, c = (ord(ch)-97 for ch in word)
            short[(a*26 + b)*26 + c] = round(8*math.log2(rank))
    # Four-letter windows, including start and end. Store a single bit
    # of evidence per window. No list of example typos is required.
    windows = bytearray((27**4 + 7)//8)
    known = set((ENGINE/"recognized.txt").read_text().splitlines())
    known.update(line.split("\t")[0] for line in (ENGINE/"model.tsv").read_text().splitlines())
    vocab = set(ranked[:300000]) | known
    known.update((ENGINE/"terms.txt").read_text().lower().split())
    # Preserve independent evidence of short spellings absent from the
    # tap vocabulary. Never add these to the replacement candidates.
    extra = sorted(w for w in set(ranked[:50000])-known if re.fullmatch("[a-z]{4,5}", w))
    for word in vocab:
        if not re.fullmatch("[a-z]{2,}", word):
            continue
        code = 0
        digits = (ord(ch)-96 for ch in word)
        for i, digit in enumerate(chain(digits, (0,))):
            code = (code % 27**3)*27 + digit
            if i >= 2:
                windows[code//8] |= 1 << (code%8)
    return {"short": b64encode(short).decode(), "windows": b64encode(windows).decode(), "extra": extra}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path, default=ENGINE/"context.txt")
    args = parser.parse_args()
    model = json.loads((ENGINE/"context.txt").read_text())
    model["spelling"] = compile_spelling(args.source)
    args.output.write_text(json.dumps(model, separators=(",", ":"))+"\n")
