"""Words omitted by frequency cutoffs and nearby common-word controls."""
import sys
from contrast import swipe

groups = {
    "compact": [
        "a rail", "my rank", "some folk", "a clip", "the fold", "new logo", "a memo", "a quiz",
        "a typo", "a taco", "the edit", "a perk", "the mask", "your desk", "my font", "a fork",
        "a bulb", "the silk", "that jazz", "his sled", "the mint", "a link", "a sketch", "the zoom",
        "the stem", "a grip", "a worm", "new tiles", "the sink", "a knot", "the lawn", "a badge",
    ],
    "everyday": [
        "a tank", "a tail", "a film", "the hill", "the car", "a fact", "he also", "the most",
        "my wife", "a good time", "my career", "the crew", "the news", "a high", "a list", "i need",
        "my name", "see you", "i think", "a cup", "he came", "the gold", "a gift", "i am",
        "my team", "this week", "the best", "a home", "she said", "you know", "are we", "thank you",
    ],
    "messages": [
        "hi", "hey", "yeah ig", "what if", "idk", "lol", "it's ok", "pls", "i'm omw", "brb", "ikr",
        "tbf", "btw", "tmrw", "ngl", "iykyk", "fr", "lmk", "smh", "rn", "tbh", "lmao", "afk", "yep",
    ],
    "long": [
        "a subagent", "new subagents", "a paywall", "a worktree", "the clipboard", "the dictionary",
        "my headphones", "the passkey", "a reminder", "an article", "a playlist", "the algorithm",
        "a template", "my backpack", "a keyboard", "my computer", "the message", "a recording",
        "the invoice", "the caption", "a critique", "a position", "the meeting", "a conference",
    ],
}

for i,(group,prompts) in enumerate(groups.items()):
    for j,prompt in enumerate(prompts):
        prefix,_,target = prompt.lower().rpartition(" ")
        for k in range(50):
            seed = (17850913 if "--check" in sys.argv else 2148700) + i*10000+j*101+k
            duration,xy = swipe(target,seed)
            n = len(xy.split())//2
            times = " ".join(str(t*duration/(n-1)) for t in range(n))
            print(target,prefix,duration,xy,times,"gesture",group,sep="\t")
