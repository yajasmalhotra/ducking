"""Check new spellings alongside familiar words that share letters or turns."""
from random import Random
from sequence import gesture

groups = {
    "added": "skibidi|a ragefarmer|ragefarming|doomspending|my fandom|their fandoms|a deinfluencer|deinfluencers|vibecode|she vibecodes|i screenshotted|my moots|a baddie|girlypop|a coder|vibe coding",
    "familiar": "a farmer|aura farming|spending|a random|my family|a fan|my mood|he moves|my code|we coded|the vibe|my screenshot|some screenshots|her brother|their stories|my friends",
    "short": "say hi|yeah ig|what if|can we|turn on|log in|just as|go to|for me|tell us|on my|here it|that is|i am|one of|please do",
    "specific": "a subagent|parallel subagents|our worktrees|agentic workflows|a notification|my subscription|a prediction|my clipboard|the microphone|a screenshot|a conversation|my application|a developer|the algorithm|a suggestion|a keyboard",
    "verbs": "they compiled|she founded|they influenced|we livestreamed|i slipped|he streamed|they transformed|you tokenized|i vibecoded|they yapped|i clocked|he ghosted|we preordered|i ragebaited|he cooked|we clipped",
    "nouns": "some clips|many clocks|these ghosts|several livestreams|two preorders|three prompts|many screenshots|those cooks|the compiler|a founder|an influencer|my streamer|the tokenizer|a transformer|the coder|a vibecoder",
    "controls": "some chopped|some cooked|some clipped|some preordered|more cooked|a coded|he never|some tokenized|sooner|my computer|some shared|they never|your sweater|a reminder|another layer|my brother",
}

for i, (name, phrases) in enumerate(groups.items()):
    for j, phrase in enumerate(phrases.split("|")):
        prefix, _, target = phrase.rpartition(" ")
        for k in range(48):
            rng = Random(642807+i*10000+j*100+k)
            print(target, prefix, *gesture(target,rng,k%2 == 1), "gesture", name, sep="\t")
