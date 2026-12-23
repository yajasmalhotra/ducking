"""Extract anonymous word, prefix, elapsed seconds and normalized key positions."""
import json
import math
import re
import string
import sys

def token(text):
    word = text.lower().replace("’", "'").strip(string.punctuation + "“”‘…—–")
    return word if re.fullmatch("[a-z]+(?:'[a-z]+)*", word) else ""

def prefix(item):
    words = item["sentence"].split()
    i = item["word_idx"]
    if item["potentially_invalid_sentence"] or not 0 <= i < len(words) or words[i] != item["word"]:
        return ""
    result = []
    for raw in reversed(words[max(0, i-2):i]):
        if raw[-1] in ".!?,:;":
            break
        word = token(raw)
        if not word:
            break
        result.insert(0, word)
    return " ".join(result)

intent = "--intent" in sys.argv
total = kept = 0
for line in sys.stdin.buffer:
    total += 1
    item = json.loads(line)
    target = token(item["word"])
    data = item["data"]
    if not data or (len(target.replace("'", "")) < 2 and not (intent and target in ("a", "i"))):
        continue
    elapsed = (data[-1]["t"] - data[0]["t"]) / 1000
    points = [v for pt in data for v in (pt["x"]*10, pt["y"]*3)]
    if not all(map(math.isfinite, points)):
        continue
    row = (target, prefix(item), elapsed, " ".join("%.5f" % v for v in points))
    if intent:
        times = " ".join("%.5f" % ((pt["t"]-data[0]["t"])/1000) for pt in data)
        print(*row, times, "single" if len(target) == 1 else "gesture", sep="\t")
    else:
        print(*row, sep="\t")
    kept += 1
print(f"Included {kept} of {total} gestures", file=sys.stderr)
