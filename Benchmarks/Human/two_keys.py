"""Replay two-key words with drift, a small bow and opposite contexts."""
import argparse
from math import cos, sin
from contrast import keys, swipe


def emit(word, cue, duration, xy):
    n = len(xy.split())//2
    times = " ".join(str(i*duration/(n-1)) for i in range(n))
    print(word, cue, duration, xy, times, "gesture", sep="\t")


def arc(word, angle):
    (x,y),(u,v) = [keys[c] for c in word]
    x += .32*cos(angle)
    y += .32*sin(angle)
    u += .45*sin(angle*1.71)
    v += .45*cos(angle*1.71)
    path = []
    for i in range(11):
        t = i/10
        bend = 4*t*(1-t)
        path.extend((x+(u-x)*t+bend*.22*cos(angle), y+(v-y)*t+bend*.34*sin(angle)))
    return .18, " ".join(map(str,path))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arcs",action="store_true")
    parser.add_argument("--check",action="store_true")
    parser.add_argument("--reverse",action="store_true")
    parser.add_argument("--convert",action="store_true",
                        help="read four-column short.py gestures on stdin")
    args = parser.parse_args()
    if args.convert:
        import sys
        for row in sys.stdin:
            word, cue, duration, xy = row.rstrip().split("\t")
            emit(word, cue, float(duration), xy)
        sys.exit(0)
    if args.arcs:
        for w in "hi go no it is up us if in on to do me we he be my so by at ok oh of as am or an ya yo ig".split():
            for i in range(50):
                emit(w,"",*arc(w,i*2.4+(.83 if args.check else 0)))
    else:
        dev = [
            ("i am","have an"), ("who am","got an"), ("guess if","yeah ig"),
            ("only if","whatever ig"), ("some of","what if"), ("check if","leave it"),
            ("where is","tell us"), ("it is","let us"), ("logged in","turned on"),
            ("put it in","try it on"), ("go to","hey yo"), ("where to","like yo"),
            ("told me","can we"), ("say hi","well oh"), ("yeah ik","sounds ok"),
        ]
        check = [
            ("here i am","want an"), ("how am","take an"), ("wonder if","sure ig"),
            ("even if","fine ig"), ("one of","see if"), ("ask if","send it"),
            ("this is","call us"), ("what is","help us"), ("come in","come on"),
            ("let me in","switch it on"), ("need to","bro yo"), ("want to","said yo"),
            ("call me","should we"), ("tell her hi","like oh"), ("lol ik","is that ok"),
        ]
        # Repeat the same motor perturbations on each target. Reverse
        # contexts in a separate run to measure reliance on the cue.
        for i,pair in enumerate(check if args.check else dev):
            for k,phrase in enumerate(pair):
                prefix, word = phrase.rsplit(" ",1)
                if args.reverse: prefix = pair[1-k].rsplit(" ",1)[0]
                for j in range(100):
                    seed = (8105973 if args.check else 5317904)+i*200+j
                    emit(word,prefix,*swipe(word,seed))
