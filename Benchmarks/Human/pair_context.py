"""Two-letter swipes after plausible competing prompts and unfamiliar prefixes."""
import argparse
from random import Random

from sequence import gesture
from contrast import swipe

groups = {
    "opening": "what if|what is|what do|can we|i am|why do|she is|it is|he is|where is|who is|are we|is it|so am|that is|as an",
    "later": "know what it|see what is|only if|check if|as if|even if|one of|out of|piece of|think of|the rest of|join us|for an|in an|let me|let us",
    "nearby": "turn on|turn in|log in|log on|put on|put in|go in|go on|come in|come on|hold on|check in|count on|sign in|hang on|get in",
    "chat": "yeah ig|ok ig|honestly ig|yeah ik|hey yo|say hi|bro fr|busy rn|yeah ok|okay if|not if|now or|oh no|hey hi|go to|well it",
    "fresh": "does it|should we|will he|here is|when do|one by|there is|forget it|instead of|kind of|to be|going to|see if|it as|best of|give me",
}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed",type=int,default=672019)
    parser.add_argument("--fresh",action="store_true")
    args = parser.parse_args()
    for i,(group,prompts) in enumerate(groups.items()):
        if (group == "fresh") != args.fresh:
            continue
        for j,prompt in enumerate(prompts.split("|")):
            prefix,_,word = prompt.rpartition(" ")
            for k in range(60):
                seed = args.seed+i*10000+j*100+k
                if k < 30:
                    duration, xy = swipe(word,seed)
                    n = len(xy.split())//2
                    times = " ".join(f"{duration*m/(n-1):.5f}" for m in range(n))
                else:
                    duration, xy, times = gesture(word,Random(seed),k%2 == 1)
                print(word,prefix,duration,xy,times,"gesture",group,sep="\t")
