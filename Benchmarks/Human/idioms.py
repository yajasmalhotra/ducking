"""Fixed swipe targets, including neighbors of newly recognized words."""
from random import Random
from search import offset
from sequence import gesture

groups = {
    "new": "a birthdayzilla|a bridezilla|a larper|office pingers|a pinger|try wildflowering|try turbodating|boy kibble",
    "nearby": "a birthday|my bride|a larger|my fingers|a singer|some wildflowers|a turbocharger|the bible",
    "specific": "parallel subagents|a subagent|vibe coding|the prediction|a keyboard|my clipboard|a notification|the conversation",
    "short": "say hi|yeah ig|what if|are you|for me|who is|come in|turn on",
}

for i, (group, phrases) in enumerate(groups.items()):
    for j, phrase in enumerate(phrases.split("|")):
        prefix, _, word = phrase.rpartition(" ")
        for k in range(64):
            rng = Random(594760+i*10000+j*100+k)
            mode = ("fast", "pause", "start", "end")[k % 4]
            path = gesture(word, rng, mode == "pause") if k % 4 < 2 else offset(word, rng, mode)
            print(word, prefix, *path, "gesture", group, mode, sep="\t")
