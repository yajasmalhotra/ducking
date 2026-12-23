"""Use balanced tap histories and evaluate new swipes with no feedback."""
import argparse
from contrast import swipe

# Both endings have the same global count. In the second group the last
# prefix word is identical, so only the full three-word sequence separates them.
pairs = {
    "pair": [
        ("sure ig","check if"), ("yeah ig","wonder if"), ("say hi","hope he"),
        ("an app","my apt"), ("i am","take an"), ("sign in","turn on"),
        ("only if","out of"), ("send it","this is"), ("pick up","call us"),
        ("think so","please do"), ("right now","no way"), ("all good","order food"),
        ("almost home","i hope"), ("the bill","a ball"), ("your name","my game"),
        ("we are","already ate"), ("see you","let me"), ("sounds good","dog food"),
        ("getting late","the lake"), ("go to","me too"), ("can meet","we met"),
        ("i feel","he fell"), ("head out","check our"), ("too bad","large bag"),
    ],
    "triple": [
        ("tastes like food","looks like gold"), ("try it on","put it in"),
        ("i was in","she was on"), ("call me if","tell me ig"), ("text me rn","ask me to"),
        ("i can do","we can go"), ("will you meet","have you met"),
        ("he got an","she got in"), ("call him up","tell him no"),
        ("can we meet","when we met"), ("come back home","bring back hope"),
        ("read the list","count the cost"), ("take the shot","pick the slot"),
        ("pay the bill","throw the ball"), ("look at it","yell at us"),
        ("add a note","cast a vote"), ("pack my bag","hurt my back"),
        ("save the date","check the rate"), ("text my mom","ask my mum"),
        ("find the bug","take the bus"), ("read a book","take a look"),
        ("write the test","send the text"), ("call the team","use the term"),
        ("open the file","turn the dial"),
    ],
}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    parser.add_argument("--single",action="store_true",help="teach just the first ending for each cue")
    parser.add_argument("--seed-offset",type=int,default=0)
    parser.add_argument("--repeats",type=int,default=5)
    args = parser.parse_args()
    if args.single:
        # With no history for the rival, both endings need to make sense
        # in the same context. Verify interference in both directions.
        tests = [
            ("what","if","is"), ("how","is","it"), ("here","in","is"),
            ("it","is","has"), ("they","are","ate"), ("they","got","get"),
            ("send","it","in"), ("take","it","us"), ("that","was","has"),
            ("my","mom","mum"), ("the","bus","bug"), ("a","bit","big"),
            ("the","date","rate"), ("the","form","farm"), ("the","cost","cast"),
            ("the","bill","ball"), ("the","team","term"), ("the","plan","pain"),
            ("my","list","last"), ("the","shot","slot"), ("the","site","side"),
            ("check","in","on"), ("the","word","work"), ("the","test","text"),
            ("the","book","look"), ("yeah","ig","if"), ("sure","ig","it"),
            ("put it","in","on"), ("do you","feel","feed"), ("can we","go","do"),
            ("it was","good","food"), ("we should","get","go"),
        ]
        pairs = {"single":[(p+" "+a,p+" "+b) for p,x,y in tests for a,b in ((x,y),(y,x))]}
    for g,(kind,entries) in enumerate(pairs.items()):
        for i,pair in enumerate(entries):
            key = kind+str(i)
            for _ in range(args.repeats):
                for phrase in pair[:1] if args.single else pair:
                    print("learn",key,phrase,sep="\t")
            cues = [p.rsplit(" ",1)[0] for p in pair]
            for j,phrase in enumerate(pair):
                target = phrase.split()[-1]
                for n in range(32):
                    seed = args.seed_offset+(8790430 if args.single else 0)+(370912 if args.check else 791430)+g*100000+i*1024+j*256+n
                    duration,xy = swipe(target,seed)
                    count = len(xy.split())//2
                    times = " ".join(str(t*duration/(count-1)) for t in range(count))
                    for label,at in (("usual",j),("changed",1-j)):
                        if args.single and at: continue
                        print(target,cues[at],duration,xy,times,kind+"-"+label,sep="\t")
