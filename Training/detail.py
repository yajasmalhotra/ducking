"""Build the memory-mapped extension to the long-swipe vocabulary."""
import argparse
from collections import defaultdict
import hashlib
import math
from pathlib import Path
import re
import struct

from lexicon import ENGINE, SOURCE

URL = SOURCE.replace("_100000.", "_1000000.")
CENTERS = {c: ((10-len(row))/2+i+.5, j+.5)
           for j, row in enumerate(["qwertyuiop","asdfghjkl","zxcvbnm"])
           for i, c in enumerate(row)}


def landmarks(points):
    # Approximate the x position on a gently rounded path at four of
    # the 24 fixed-distance sample points used by the decoder.
    path = [points[0]]
    for a, b, c in zip(points, points[1:], points[2:]):
        path.append(tuple(y+.095*(x+z-2*y) for x,y,z in zip(a,b,c)))
    path.append(points[-1])
    length = [0.]
    for a,b in zip(path,path[1:]):
        length.append(length[-1]+math.dist(a,b))
    j = 1
    for i in (5,9,14,18):
        t = length[-1]*i/23
        while length[j] <= t:
            j += 1
        phase = (t-length[j-1])/(length[j]-length[j-1])
        yield round(16*(path[j-1][0]+phase*(path[j][0]-path[j-1][0])))


def entries(source):
    raw = source.read_bytes()
    if hashlib.sha256(raw).hexdigest() != "b206f6daf6c60aa163800d6cd92b9ca0d0c891e4500c8e6a3e30df5a079bcb19":
        raise ValueError("Expected the pinned word list from " + URL)
    known = set()
    for file in ("recognized.txt","terms.txt","lexicon.txt","model.tsv"):
        known.update((ENGINE/file).read_text().lower().split())
    for rank,word in enumerate(raw.decode().splitlines()[:300000]):
        if word in known or not re.fullmatch("[a-z]{6,14}", word) or len(set(word)) < 4:
            continue
        points = [CENTERS[c] for c in word]
        span = sum(math.dist(a,b) for a,b in zip(points,points[1:]))
        if span < 8:
            continue
        # First and last keys are implied by the bucket. Twelve 5-bit
        # letters and the 4-bit length fit in a single little-endian word.
        code = len(word) << 60
        for i,c in enumerate(word[1:-1]):
            code |= (ord(c)-97) << (5*i)
        record = struct.pack("<Q8B",code,min(255,round(span*2)),
                             round(2*min(points)[0]),round(2*max(points)[0]),
                             rank//1200,*landmarks(points))
        yield word,record


def write(source, output):
    buckets = defaultdict(list)
    for word,record in entries(source):
        buckets[(ord(word[0])-97)*26+ord(word[-1])-97].append(record)
    offsets = [0]
    for i in range(26*26):
        offsets.append(offsets[-1]+len(buckets[i]))
    with output.open("wb") as index:
        index.write(b"DSW1")
        index.write(struct.pack("<677I",*offsets))
        for i in range(26*26):
            index.writelines(buckets[i])
    print(offsets[-1],"additional long words")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help=URL)
    parser.add_argument("--output", type=Path, default=ENGINE/"detail.bin")
    args = parser.parse_args()
    write(args.source, args.output)
