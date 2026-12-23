"""Filter the ranked Google Books vocabulary down to a swipe-only supplement."""
import argparse
import hashlib
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ENGINE = ROOT / "Engine"
SOURCE = ("https://raw.githubusercontent.com/david47k/top-english-wordlists/"
          "b7585f32cee8e140001054ad5b0bbf373245c360/top_english_words_lower_100000.txt")


def write(source, output):
    raw = source.read_bytes()
    if hashlib.sha256(raw).hexdigest() != "92a1379beb9399073a2b19b1d7b22bf90384f63baa9e4dde921fc540e70106c7":
        raise ValueError("Expected the pinned data from " + SOURCE)
    words = raw.decode().splitlines()
    known = set((ENGINE / "recognized.txt").read_text().splitlines())
    known.update((ENGINE / "terms.txt").read_text().lower().split())
    known.update(line.split("\t")[0] for line in (ENGINE / "model.tsv").read_text().splitlines())
    # The small list carries a frequency rank. Only add a short entry
    # when also supported by the existing dictionary.
    general = [w for w in words[:5000] if re.fullmatch("[a-z]{2,18}", w) and w in known]
    extra = [w for w in words[:75000] if re.fullmatch("[a-z]{6,18}", w) and w not in known]
    output.write_text(
        "# Filtered from david47k/top-english-wordlists (Google Books, English 20120701)\n"
        "# https://github.com/david47k/top-english-wordlists | https://books.google.com/ngrams\n"
        "# CC BY 3.0 | https://creativecommons.org/licenses/by/3.0/\n"
        + " ".join(general) + "\n" + "\n".join(extra) + "\n")
    print(len(general), "general ranks and", len(extra), "supplemental entries")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help=SOURCE)
    write(parser.parse_args().source, ENGINE / "lexicon.txt")
