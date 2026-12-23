"""Fixed intended word pairs for testing an interior pass versus a deliberate visit."""
import sys
from contrast import swipe

# Each item uses one prefix for both readings.
pairs = [
    ("all","the","three"), ("","the","three"), ("","the","there"),
    ("","the","these"), ("","is","its"), ("","at","art"),
    ("","we","were"), ("","for","four"), ("","for","floor"),
    ("","or","our"), ("","on","own"), ("","to","two"),
    ("","by","buy"), ("","by","boy"), ("","he","here"),
    ("","let","left"), ("","one","once"), ("","word","world"),
    ("","see","she"), ("","had","hand"), ("","man","main"),
    ("","had","head"), ("","car","career"), ("","sit","suit"),
    ("","back","black"), ("","last","least"), ("","lot","lost"),
    ("","say","stay"), ("","her","hear"), ("","day","daddy"),
    ("","run","ruin"), ("","three","there"), ("","tree","three"),
    ("","pay","play"), ("","good","gold"), ("","send","spend"),
    ("","look","lock"), ("","week","weak"), ("","need","needed"),
    ("","case","cause"), ("","may","many"), ("","set","seat"),
]
for i, (prefix, a, b) in enumerate(pairs):
    for j, target in enumerate([a,b]):
        for k in range(100):
            seed = (81317253 if "--check" in sys.argv else 74735880) + i*1000+j*200+k
            duration, xy = swipe(target, seed)
            count = len(xy.split()) // 2
            times = " ".join(str(t*duration/(count-1)) for t in range(count))
            print(target, prefix, duration, xy, times, "gesture", a+"/"+b, "long" if j else "short", sep="\t")
