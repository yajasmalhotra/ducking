"""Replay paired word endings with two independently seeded gesture generators."""
from random import Random

from contrast import swipe
from sequence import gesture

groups = {
    "forms": "a developer|she developed|a designer|they designed|a founder|he founded|my followers|she followed|she watches|i watched|a trainer|he trained|he updates|i updated|a reader|they read|a player|we played|a builder|they built|a winner|we won|a worker|she worked|a teacher|he teaches|the manager|she managed|a listener|i listened|an engineer|we engineered",
    "controls": "a shared|some shared|some shares|more cooked|i never|these|private|two friends|my friend|a range|many roles|a director|my brother|those ideas|the idea|a driver",
}

if __name__ == "__main__":
    for i, (group, phrases) in enumerate(groups.items()):
        for j, phrase in enumerate(phrases.split("|")):
            prefix, _, word = phrase.rpartition(" ")
            for k in range(48):
                seed = 418612+i*10000+j*100+k
                if k < 24:
                    duration, xy = swipe(word,seed)
                    n = len(xy.split())//2
                    times = " ".join(f"{duration*m/(n-1):.5f}" for m in range(n))
                else:
                    duration, xy, times = gesture(word,Random(seed),k%2 == 1)
                print(word,prefix,duration,xy,times,"gesture",group,sep="\t")
