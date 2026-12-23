"""Predetermined messages with off-center starts, early lifts and late releases."""
import argparse
from random import Random

from sequence import gesture

groups = {
    "ordinary": (
        "how about", "might also", "work with", "see you later", "stay safe", "keep going",
        "the people", "i played", "you were", "this weekend", "in general", "to apply",
        "of course", "a meeting", "the report", "this afternoon",
    ),
    "contrast": (
        "our country", "our county", "the plane", "a plan", "the pilot", "the plot",
        "the course", "the curse", "a message", "a massage", "we started", "the stars",
        "a carrier", "my career", "an office", "an officer",
    ),
    "long": (
        "my university", "our community", "the apartment", "a journalist", "full coverage",
        "a photographer", "my appointment", "better communication", "a collection",
        "the restaurant", "the invitation", "two organizations", "her permission",
        "the competition", "they considered", "the construction",
    ),
    "technical": (
        "a subagent", "two subagents", "a worktree", "the terminal", "context compaction",
        "a subscription", "the developer", "the compiler", "this deployment", "parallel agents",
        "the algorithm", "the repository", "a screenshot", "the notification",
        "the keyboard", "your password",
    ),
    "current": (
        "pure copium", "some brainrot", "the clankers", "more ragebait", "stop doomscrolling",
        "my situationship", "more workslop", "a vibecoder", "try vibecoding", "mostly agentic",
        "our groupchat", "a timebox", "the fandom", "a roguelike", "the swifties", "the sidequest",
    ),
    "short": (
        "say hi", "yeah ig", "what if", "honestly idk", "we are", "at home", "as soon as",
        "i had", "she has", "are you", "no way", "look at", "come in", "go to", "for me", "can we",
    ),
    "vocabulary": (
        "a rickroll", "i rickrolled", "stop rickrolling", "another memecoin",
        "two memecoins", "a promposal", "their promposals", "a superfood",
        "more superfoods", "some shishito", "a neckbeard", "the neckbeards",
        "some shapewear", "try letterboxing", "another crashout", "a glowup",
    ),
    "familiar": (
        "the proposal", "some proposals", "our teacher", "i rolled", "the letter",
        "a sweater", "i proposed", "the ship", "a notebook", "my beard", "the neighbors",
        "our food", "some seafood", "my shape", "the roller", "a mirror",
    ),
}


def offset(word, rng, which):
    duration, coords, times = gesture(word, rng, rng.choice([False, True]))
    xy = list(map(float, coords.split()))
    dx = rng.choice([-1, 1]) * rng.uniform(.35, .90)
    dy = rng.uniform(-.44, .44)
    n = len(xy)//2
    for i in range(n):
        t = i/(n-1)
        fraction = (1-t if which == "start" else t)**4
        for j, delta, high in [(0, dx, 10), (1, dy, 3)]:
            k = i*2+j
            xy[k] = max(0, min(high, xy[k]+fraction*delta))
    return duration, " ".join(f"{v:.5f}" for v in xy), times


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=610427)
    args = parser.parse_args()
    for i, (group, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases):
            prefix, _, target = phrase.rpartition(" ")
            for k in range(48):
                rng = Random(args.seed+i*10000+j*100+k)
                end = "start" if k % 2 else "end"
                print(target, prefix, *offset(target, rng, end), "gesture", group, end, sep="\t")
