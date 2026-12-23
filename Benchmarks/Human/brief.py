"""Compare neighboring short words under the same motor conditions."""
import argparse
from random import Random

from contrast import swipe
from sequence import gesture

# Select both intended phrases before sampling motion. Vary the tense,
# preceding words, message register and positions of the ambiguous keys.
GROUPS = {
    "tense": (
        ("he has", "he had"), ("she has", "she had"),
        ("this has", "this had"), ("who has", "who had"),
        ("it has", "it had"), ("that has", "that had"),
        ("my friend has", "my friend had"), ("nobody has", "nobody had"),
    ),
    "context": (
        ("as soon as", "can you add"), ("come as", "please add"),
        ("see you soon", "our son"), ("sometime soon", "my son"),
        ("thank you for", "all four"), ("looking for", "about four"),
        ("meet at", "modern art"), ("look at", "the art"),
    ),
    "change": (
        ("i had", "she has"), ("they had", "he has"),
        ("we had", "everyone has"), ("you had", "it has"),
        ("already had", "still has"), ("have you had", "anyone has"),
        ("we all had", "she also has"), ("they both had", "it also has"),
    ),
    "neighbors": (
        ("going to", "the top"), ("salt and", "ask anna"),
        ("are you sure", "i saw sue"), ("go for", "a fire"),
        ("my car", "our cat"), ("i can", "the cab"),
        ("here is", "for us"), ("that was", "the way"),
    ),
    "protected": (
        ("yeah ig", "what if"), ("honestly idk", "actually idc"),
        ("okay ik", "say hi"), ("i am", "as an"),
        ("turn on", "log in"), ("let me", "with us"),
        ("we can", "i am"), ("that is", "piece of"),
    ),
    "longer": (
        ("a subagent", "the subject"), ("our country", "the county"),
        ("electronic keyboard", "a keyword"), ("the stars", "it starts"),
        ("this morning", "a warning"), ("my friend", "my friends"),
        ("a reminder", "the remainder"), ("our office", "an officer"),
    ),
}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=831649)
    args = parser.parse_args()
    for i, (group, pairs) in enumerate(GROUPS.items()):
        for j, phrases in enumerate(pairs):
            for phrase in phrases:
                prefix, _, word = phrase.rpartition(" ")
                for k in range(48):
                    seed = args.seed + 10000*i + 100*j + k
                    if k < 24:
                        duration, xy = swipe(word, seed)
                        n = len(xy.split())//2
                        times = " ".join(f"{duration*t/(n-1):.6f}" for t in range(n))
                    else:
                        duration, xy, times = gesture(word, Random(seed), k % 2 == 1)
                    print(word, prefix, duration, xy, times, "gesture", group, sep="\t")
