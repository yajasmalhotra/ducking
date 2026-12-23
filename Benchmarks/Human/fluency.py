"""Exercise short everyday words, similar endings and chat vocabulary in context."""
import argparse
from random import Random

from search import offset
from sequence import gesture

groups = {
    "everyday": (
        "it is", "about us", "i am", "for an", "live in", "keep on", "meet at", "it was",
        "as if", "part of", "only if", "out of", "the rest of", "because of", "how are", "take it",
        "we all had", "who has", "it starts", "five stars", "come in", "turn on", "let me", "to my",
    ),
    "conversation": (
        "honestly ig", "yeah ig", "okay ig", "so idk", "really idk", "yeah ik", "go rn", "hey yo",
        "i mean", "say hi", "no way", "doing ok", "that was", "are you", "for real", "just lmk",
        "feel like", "can you", "said no", "say yes", "but fr", "doing rn", "join us", "what if",
    ),
    "long": (
        "commercial airport", "another endeavor", "another endeavour", "the answer", "look inside",
        "a specialist", "my manager", "a subagent", "several subagents", "the atmosphere",
        "seems unlikely", "almost finished", "the summary", "really helpful", "the conversation",
        "their contribution", "open settings", "your notification", "that keyboard", "the invitation",
        "video generation", "recent developments", "private browsing", "handle context",
    ),
    "specific": (
        "our worktree", "the worktrees", "vibe coding", "tool calling", "the tokenizer", "went viral",
        "total brainrot", "the livestream", "my groupchat", "more doomscrolling", "some ragebait",
        "a situationship", "my substack", "a podcast", "the zeitgeist", "their newsletter",
        "the algorithm", "context compaction", "new benchmarks", "a hyperlink", "try debugging",
        "the database", "the updates", "a repository",
    ),
}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=39218)
    args = parser.parse_args()
    for i, (group, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases):
            prefix, _, word = phrase.rpartition(" ")
            for k in range(64):
                rng = Random(args.seed+i*10000+j*100+k)
                mode = ("fast", "pause", "start", "end")[k % 4]
                path = gesture(word, rng, mode == "pause") if k % 4 < 2 else offset(word, rng, mode)
                print(word, prefix, *path, "gesture", group, mode, sep="\t")
