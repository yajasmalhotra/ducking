"""Learn to recover a masked word from two preceding and three following words."""
import argparse
import json
from pathlib import Path
import random

import numpy as np

from context import sentences, train

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("corpus", type=Path)
parser.add_argument("destination", type=Path)
parser.add_argument("split", choices=["train", "dev", "test"])
args = parser.parse_args()
model = json.loads(Path("Engine/context.txt").read_text())
inputs = {w:i for i,w in enumerate(model["inputs"])}
outputs = {w:i for i,w in enumerate(model["outputs"])}
# Separate by sentence before generating any overlapping windows.
rows = sorted(set(tuple(words) for words in sentences(args.corpus) if len(words) >= 4))
random.Random(923494).shuffle(rows)
part = len(rows)//10
if args.split != "train":
    start = 0 if args.split == "dev" else part
    with args.destination.open("w") as f:
        for row in rows[start:start+part]:
            for i in range(len(row)-3):
                if row[i] in outputs and len(row[i]) > 1:
                    print(row[i], " ".join(row[max(0,i-2):i]), " ".join(row[i+1:i+4]), sep="\t", file=f)
else:
    examples = []
    rng = random.Random(741)
    for row in rows[2*part:]:
        encoded = [1,1]+[inputs.get(w,0) for w in row]
        for i in range(len(row)-2):
            right = encoded[i+3:i+6]
            if len(right)==3 and rng.random() < .18:
                right[-1] = 0
            examples.append(encoded[i:i+2]+right+[0]*(3-len(right))+[outputs.get(row[i],0)])
    window = train(model["inputs"],model["outputs"],np.array(examples,dtype=np.int32))
    # Reuse vocabulary IDs and priors already loaded by the keyboard.
    for key in ("inputs","outputs","prior"):
        del window[key]
    model["window"] = window
    args.destination.write_text(json.dumps(model,separators=(",",":"))+"\n")
