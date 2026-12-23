"""Synthesize out-of-context controls to protect informal words and everyday nouns."""
from random import Random
from pathlib import Path
from search import offset
from sequence import gesture

if __name__ == "__main__":
    rng = Random(930740)
    terms = [w for w in Path("Engine/terms.txt").read_text().lower().split()
             if w.isalpha() and w.isascii() and len(set(w)) >= 2]
    terms += [w for w in terms if len(w) < 5]*3
    words = [w for w in Path("Engine/recognized.txt").read_text().splitlines()
             if w.isalpha() and w.isascii() and 2 <= len(set(w)) <= 9][:9000]
    # Casual terms and nouns can occur after many different words. Negative
    # controls teach the scorer to leave them alone in an unfamiliar phrase.
    for i in range(16000):
        target = rng.choice(terms if i % 3 == 0 else words)
        prefix = rng.choice("a an the the my our your his her new for some that this".split()
                            if i % 3 else "yeah so honestly well but i really just um and okay".split())
        mode = rng.randrange(4)
        path = gesture(target,rng,mode == 0) if mode < 2 else offset(target,rng,"start" if mode==2 else "end")
        print(target,prefix,*path,"gesture",sep="\t")
