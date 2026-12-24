"""Compile independent short-word ranks and observed spelling patterns."""
import argparse
from base64 import b64encode
import hashlib
from itertools import chain
import json
import math
from pathlib import Path
import re
import tarfile

from lexicon import ENGINE, SOURCE


SCOWL = "https://deb.debian.org/debian/pool/main/s/scowl/scowl_2020.12.07.orig.tar.gz"


def neighboring_forms(archive, ranked):
    """Only keep collisions with the direct tap scorer, never new predictions."""
    if hashlib.sha256(archive.read_bytes()).hexdigest() != "5587667caa20c4891390c2d42dbb4d5c4c3f41bee77af1457ece3ba23fb859cc":
        raise ValueError("Expected the pinned archive from " + SCOWL)
    books = set(ranked)
    spoken = [w for w in (ENGINE/"recognized.txt").read_text().splitlines() if not w.startswith("#")]
    direct = {row.split("\t")[0] for row in (ENGINE/"model.tsv").read_text().splitlines()
              if row.count("\t") == 1}
    known = direct.union(spoken, (ENGINE/"terms.txt").read_text().lower().split(),
                         (ENGINE/"lexicon.txt").read_text().split())
    # A frequent conversational or printed word still wins against
    # an obscure spelling. Require two sources for the broadest tier.
    targets = direct.difference(spoken[:2048], ranked[:2048])
    centers = {c: (x + (10-len(row))/2, y) for y, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm"))
               for x, c in enumerate(row)}
    nearby = {c: [k for k, (u, v) in centers.items() if c != k and (x-u)**2 + (y-v)**2 < 1.44]
              for c, (x, y) in centers.items()}
    result = set()
    with tarfile.open(archive, "r:gz") as source:
        for member in source:
            match = re.fullmatch(r"scowl-2020[.]12[.]07/final/(?:english|american|british|canadian|australian)-words[.]([0-9]+)", member.name)
            if not match or not member.isfile() or int(match[1]) > 80:
                continue
            for word in source.extractfile(member).read().decode("latin1").splitlines():
                if word in known or not re.fullmatch("[a-z]{6,14}", word):
                    continue
                if int(match[1]) > 70 and word not in books:
                    continue
                for i, c in enumerate(word):
                    for letter in nearby[c]:
                        other = word[:i]+letter+word[i+1:]
                        if other in targets:
                            result.add(word + " " + other)
        notice = source.extractfile("scowl-2020.12.07/Copyright").read().decode("ascii")
    return {"neighboringForms": sorted(result), "scowlNotice": notice}


def compile_spelling(source, archive):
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
    return {"short": b64encode(short).decode(), "windows": b64encode(windows).decode(), "extra": extra,
            **neighboring_forms(archive, ranked)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--scowl", type=Path, required=True, help=SCOWL)
    parser.add_argument("--output", type=Path, default=ENGINE/"context.txt")
    args = parser.parse_args()
    model = json.loads((ENGINE/"context.txt").read_text())
    model["spelling"] = compile_spelling(args.source, args.scowl)
    args.output.write_text(json.dumps(model, separators=(",", ":"))+"\n")
