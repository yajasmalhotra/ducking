"""Preselect contrast pairs and recent vocabulary before generating any motion."""
import argparse
from random import Random

from sequence import gesture

groups = {
    "turns": (
        "count to three", "open the", "these days", "all there",
        "our county", "our country", "both counties", "different countries",
        "my social", "a career", "its stars", "it starts",
        "the trail", "the tail", "a trend", "they tend",
    ),
    "everyday": (
        "the office", "an officer", "my friend", "our friends", "a layer",
        "much later", "two hours", "our house", "a horse", "the ocean",
        "the river", "some rubber", "the district", "a district",
        "we cooked", "she cooks",
    ),
    "current": (
        "pure copium", "an isekai", "a roguelike", "some roguelikes",
        "a roguelite", "my timebox", "try timeboxing", "we timeboxed",
        "in femtech", "a swiftie", "other swifties", "a trekkie",
        "the beyhive", "the fandom", "a sidequest", "two sidequests",
    ),
    "controls": (
        "a copy", "i copied", "a rogue", "our likes", "a timer",
        "this time", "the times", "the toolbox", "a timeline", "a swift",
        "be quicker", "a trek", "the beehive", "the family", "a question", "a request",
    ),
    "specific": (
        "a subagent", "parallel subagents", "multiple worktrees", "context compaction",
        "one notification", "a screenshot", "my screenshots", "the keyboard",
        "the algorithm", "a recommendation", "a subscription", "she vibecodes",
        "a compiler", "the developer", "we deployed", "a deployment",
    ),
    "short": (
        "say hi", "yeah ig", "what if", "where is", "to be", "you do", "for me",
        "can we", "as soon as", "turn on", "go to", "she said", "with us",
        "on my", "i am", "press it",
    ),
}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=507249)
    args = parser.parse_args()
    for i, (name, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases):
            prefix, _, target = phrase.rpartition(" ")
            for k in range(48):
                rng = Random(args.seed+i*10000+j*100+k)
                print(target, prefix, *gesture(target, rng, k % 2 == 1), "gesture", name, sep="\t")
