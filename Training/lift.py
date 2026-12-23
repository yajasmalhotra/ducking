"""Fit the short swipe endpoint model. Use public training rows only."""
import argparse
import pathlib
import random
import re
import sys

import train


def prompts(sentences):
    # Sample actual short sequences with their preceding context. Synthetic
    # traces use the offline motor generator in Traces.swift.
    samples = []
    for sentence in re.split("[^a-z' ]+", sentences.read_text().lower().replace("’", "'")):
        tokens = re.findall("[a-z]+(?:'[a-z]+)?", sentence)
        for i, word in enumerate(tokens):
            if 2 <= len(word) <= 7 and len(set(word.replace("'", ""))) >= 2:
                samples.append(word + "\t" + " ".join(tokens[max(0, i-2):i]))
    rng = random.Random(536)
    data = rng.sample(samples, 24000)
    data += train.conversational()
    data += [w for w in train.vocabulary() if len(w) <= 7][:8000]
    rng.shuffle(data)
    return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompts", type=pathlib.Path, help="generate prompts from Tatoeba CC0")
    parser.add_argument("sources", type=pathlib.Path, nargs="*", help="binary feature rows")
    args = parser.parse_args()
    if args.prompts:
        print("\n".join(prompts(args.prompts)))
        sys.exit()
    if not args.sources:
        parser.error("supply the outputs from the feature extractor")
    data = b"".join(source.read_bytes() for source in args.sources)
    for row in train.train(data, dimensions=(64, 20)):
        print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
