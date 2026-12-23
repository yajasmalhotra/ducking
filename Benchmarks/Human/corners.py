"""Preselect long words, partial journeys and near-miss controls."""
import argparse
from random import Random
from search import offset
from sequence import gesture

groups = {
    "specific": (
        "a keyword", "another keyword", "the keyboard", "a keyboard", "my battery", "the battery",
        "the developer", "a developer", "my settings", "the shortcut", "that sounds", "in general",
        "a subagent", "several subagents", "their proposals", "my password",
    ),
    "neighbors": (
        "the letter", "a keeper", "the lesser", "your letters", "a meteor", "the words",
        "the worker", "a barrier", "their letters", "some keyboards", "the bar", "a bartender",
        "a keyboardist", "that sounded", "the promotion", "a proposal",
    ),
    "extended": (
        "my formatter", "more cybersecurity", "they hyperlinked", "try timestamping",
        "a geophysicist", "two electromagnets", "we grandfathered", "the lightship",
        "some heartbreakers", "they desynchronized", "two soulmates", "felt underwhelmed",
        "his keyboardist", "wrote prolifically", "the electroscope", "the electrotherapy",
    ),
    "familiar": (
        "my grandfather", "the format", "a hyperlink", "the keyboard", "a cemetery", "a feature",
        "a private", "several groups", "the government", "my family", "our security", "the doctor",
        "a conversation", "the connection", "a proposal", "my university",
    ),
    "short": (
        "yeah ig", "what if", "say hi", "honestly idk", "she has", "we had", "please add", "meet at",
        "some art", "where is", "i am", "as soon as", "go to", "my son", "very soon", "for me",
    ),
}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=662951)
    args = parser.parse_args()
    for i, (group, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases):
            prefix, _, word = phrase.rpartition(" ")
            for k in range(64):
                rng = Random(args.seed+i*10000+j*100+k)
                mode = ("fast", "pause", "start", "end")[k % 4]
                motion = gesture(word, rng, mode == "pause") if k % 4 < 2 else offset(word, rng, mode)
                print(word, prefix, *motion, "gesture", group, mode, sep="\t")
