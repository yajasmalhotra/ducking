"""Try the first swipe after confirming a name, then try a similar word."""
import argparse
from random import Random
from pathlib import Path

from sequence import gesture

# Invented near-neighbors. Includes doubled letters that have no unique
# path, terminal differences, extra turns, and near-touching key centers.
pairs = [
    ("mesage", "message"), ("finnaly", "finally"), ("beter", "better"),
    ("comit", "commit"), ("biling", "billing"), ("trafic", "traffic"),
    ("carrer", "career"), ("planer", "planner"), ("welcomer", "welcome"),
    ("thunderly", "thunder"), ("calendy", "calendar"), ("proyect", "project"),
    ("messago", "message"), ("mornink", "morning"), ("conversate", "conversation"),
    ("bordly", "board"), ("tocken", "token"), ("cloudia", "cloudy"),
    ("phooto", "photo"), ("daylite", "daylight"), ("packit", "packet"),
    ("screenerly", "screen"), ("passkitten", "passkey"), ("sandbot", "sandbox"),
    ("nightsky", "night"), ("tikkit", "ticket"), ("dropdeck", "drop"),
    ("healin", "healing"), ("boookmark", "bookmark"), ("decidr", "decide"),
    ("swiftiee", "swift"), ("bootloaderz", "bootloader"),
]


def trials(seed):
    for j, (name, other) in enumerate(pairs):
        for k in range(32):
            for i, (word, kind) in enumerate([(name, "correct"), (name, "name"), (other, "familiar")]):
                rng = Random(seed + j * 10000 + k * 10 + i)
                yield word, "", *gesture(word, rng, k % 2 == 0), "gesture", kind


def recorded(path, seed):
    # Stress test with a confirmed but wrong name sharing both endpoints.
    # The inserted middle sounds come from a separate everyday word.
    rng = Random(seed)
    bank = [w for w in (Path("Engine") / "recognized.txt").read_text().splitlines()
            if w.isalpha() and w.isascii() and 5 <= len(w) <= 12][:3000]
    with path.open() as stream:
        for line in stream:
            row = line.rstrip("\n").split("\t")[:6]
            word = row[0]
            if len(row) == 4:
                # The public training export predates the timing columns.
                n = len(row[3].split())//2
                if n < 2:
                    continue
                row += [" ".join(f"{j*float(row[2])/(n-1):.6f}" for j in range(n)), "gesture"]
            if row[5] != "gesture" or not word.isalpha() or not 5 <= len(word) <= 13:
                continue
            left = rng.randrange(1,len(word)-2)
            width = rng.randint(1, min(len(word)-1-left,5))
            name = word[:left]+rng.choice(bank)[1:1+rng.randint(1,5)]+word[left+width:]
            if word == name or len(name) < 5 or len(set(name)) < 4:
                continue
            yield name, "", "0", "0 0", "0", "gesture", "correct"
            yield *row, "distractor"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=651242)
    parser.add_argument("--recorded", type=Path)
    args = parser.parse_args()
    for row in recorded(args.recorded,args.seed) if args.recorded else trials(args.seed):
        print(*row, sep="\t")
