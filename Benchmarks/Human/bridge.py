"""Fixed-intent trials. Generate both swipes before decoding either one."""
import sys
from contrast import swipe

pairs = [
    "we are ready", "we ate dinner", "they are coming", "they ate breakfast",
    "we are here", "we ate lunch", "you are right", "you ate pizza",
    "i ate something", "she ate pasta", "how are you", "what are they",
    "they are home", "they ate rice", "we are hungry", "we ate together",
]
controls = [
    "you are home", "they are coming", "what are they", "we are here",
    "we ate something", "they ate dinner", "i have some", "going to get",
    "i will go", "i will call", "they will come", "how did you",
    "you did well", "did you get", "we can do", "you can see",
    "take the bus", "end of the", "part of my", "turn off the",
    "you got this", "and then she", "talk to me", "we met there",
    "we should meet", "it went well", "i got home", "we need food",
    "the food was", "some good news", "the new one", "how was your",
    "she was out", "you know what", "all the time", "let me know",
    "i love you", "are you sure", "i think so", "long time ago",
    "my best friend", "a lot more", "when you get", "i can see",
    "i will see", "i saw her", "we met yesterday", "first time here",
    "on the way", "there are some", "a good idea", "how much time",
    "you see it", "we all have", "we had fun", "they were here",
    "come in here", "did he say", "we would like", "this is good",
    "can we go", "could you please", "please call me", "why do you",
]

if "--first" in sys.argv:
    subjects = ["how are", "where are", "they are", "we are", "you are", "what are",
                "i ate", "just ate", "already ate", "he ate", "they ate", "we ate"]
    for i, phrase in enumerate(subjects):
        left, target = phrase.split()
        for j in range(100):
            duration, points = swipe(target, 900832 + 137*i + j)
            n = len(points.split()) // 2
            times = " ".join(str(k*duration/(n-1)) for k in range(n))
            print(target, left, duration, points, times, "short", sep="\t")
else:
    cases, start, step, count = ((controls, 927000, 120, 50) if "--controls" in sys.argv
                                 else (pairs, 1271921, 1000, 100))
    for i, phrase in enumerate(cases):
        left, middle, right = phrase.split()
        for j in range(count):
            seed = start + step*i + 2*j
            print(left, middle, right, *swipe(middle, seed), *swipe(right, seed+1), sep="\t")
