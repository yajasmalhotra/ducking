"""Train a short-stroke classifier from public training gestures and simulated paths."""
import argparse
import base64
from collections import Counter
import json
import math
from pathlib import Path
import random
import re

import numpy as np

from direct import CENTERS
from timing import motion
from train import ROOT


def spelling(word):
    return re.sub(r"(.)\1+", r"\1", word.replace("'", ""))


def features(xy):
    points = np.fromstring(xy, sep=" ").reshape(-1, 2)
    if len(points) < 6:
        return None
    # Apply the one-point movement filter before measuring speed.
    kept = [points[0]]
    for p in points[1:-1]:
        q = kept[-1]
        if math.hypot(44*(p[0]-q[0]), 56*(p[1]-q[1])) >= 1:
            kept.append(p)
    kept.append(points[-1])
    n = len(kept)
    if n < 6:
        return None
    x, y = np.array(kept).T
    arc = np.r_[0, np.cumsum(np.hypot(np.diff(x), np.diff(y)))]
    if arc[-1] < .25:
        return None
    # Sample at equal distances and equal event intervals. Endpoint
    # displacements and the extra length of the turns provide scale.
    a = np.linspace(0, arc[-1], 24)
    t = np.linspace(0, n-1, 12)
    ax, ay = np.interp(a, arc, x), np.interp(a, arc, y)
    tx, ty = np.interp(t, np.arange(n), x), np.interp(t, np.arange(n), y)
    length = np.hypot(np.diff(ax), np.diff(ay)).sum()
    if length > 15:
        return None
    return [*ax, *ay, *tx, *ty, *np.diff(tx), *np.diff(ty), length, length-math.hypot(x[-1]-x[0], y[-1]-y[0])]


def training(source):
    gestures = []
    counts = Counter()
    for line in source.open():
        w, _, _, xy = line.rstrip().split("\t")
        x = features(xy)
        if x is not None:
            gestures.append((spelling(w), x))
            counts[w] += 1
    engine = ROOT / "Engine"
    ranked = [w for w in (engine/"recognized.txt").read_text().splitlines() if not w.startswith("#")]
    code = (engine/"Predictor.swift").read_text()
    slang = code.split("static let shorthand:", 1)[1].split('"""')[1].split()
    everyday = code.split('static let everyday = Set("""', 1)[1].split('"""')[0].split()
    # Include names and common alternatives with similar gestures so
    # they need not compete solely through the pooled rejection class.
    names = """alex amy anna anne ben beth bob chris dan dave david emma eva finn george
        grace harry jack james jane jay jen jill jim joe john josh june kate kim laura leo
        liam liz lucy luke maria mark mary matt max maya mia mike nate nick nina noah olivia
        omar pat paul priya rob rose ryan sam sara sarah sean simon steve tom tony will zoe""".split()
    valid = set(ranked[:1400]+everyday+slang+names)
    vocab = {}
    for word in ranked[:210]+[w for w,n in counts.most_common(230) if n >= 12]+names+ranked[210:660]+slang+everyday:
        path = spelling(word)
        if word in valid and path.isalpha() and 2 <= len(path) <= 5:
            if word in everyday+slang and len(path) > 3 and word not in ranked[:660]:
                continue
            vocab.setdefault(path, word)
    print("Paths",len(vocab),"Public rows",len(gestures),flush=True)
    # Include other words in a pooled rejection class. Balance frequent
    # gestures against short messages absent from the public corpus.
    rng = random.Random(134762)
    generated = []
    for i,path in enumerate(vocab):
        generated.extend([path]*(340 if i < 75 else 160 if i < 360 else 98))
    negatives = [spelling(w) for w in ranked[:5000]+slang+everyday if w.isalpha() and 2 <= len(spelling(w)) <= 7]
    generated.extend(rng.choices(negatives,k=36000))
    rng.shuffle(generated)
    for w in generated:
        if not all(c in CENTERS for c in w):
            continue
        _, xy = motion(w,rng)
        x = features(xy)
        if x is not None:
            gestures.append((w,x))
    labels = {w:i+1 for i,w in enumerate(vocab)}
    x = np.array([row for _,row in gestures], dtype=np.float32)
    y = np.array([labels.get(w,0) for w,_ in gestures])
    print("Training examples",len(y),"other",sum(y==0),flush=True)
    return ["?"]+list(vocab.values()),x,y


def pack(matrix):
    # One scale per output neuron, especially useful for the first
    # layer after folding in the feature normalization.
    scale = np.maximum(1e-8,np.abs(matrix).max(axis=0)/127)
    data = np.rint(matrix/scale).astype(np.int8).T.tobytes()
    return dict(scales=scale.tolist(), data=base64.b64encode(data).decode())


def train(words,x,y):
    rng = np.random.default_rng(472)
    mean, scale = x.mean(axis=0), x.std(axis=0)
    inputs = (x-mean)/scale
    dims = (x.shape[1],96,96,len(words))
    params = []
    for n,m in zip(dims,dims[1:]):
        params.extend([rng.normal(0,math.sqrt(2/n),(n,m)).astype(np.float32),np.zeros(m,np.float32)])
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]
    step = 0
    for epoch in range(36):
        order = rng.permutation(len(x))
        loss = 0
        for start in range(0,len(order),512):
            step += 1
            ids = order[start:start+512]
            h = [inputs[ids]]
            for i in range(0,4,2):
                h.append(np.maximum(0,h[-1]@params[i]+params[i+1]))
            logits = h[-1]@params[4]+params[5]
            prob = np.exp(logits-logits.max(axis=1,keepdims=True))
            prob /= prob.sum(axis=1,keepdims=True)
            index = np.arange(len(ids)),y[ids]
            loss -= np.log(np.maximum(1e-20,prob[index])).sum()
            prob[index] -= 1
            delta = prob/len(ids)
            grads = []
            for i in (2,1,0):
                grads[0:0] = [h[i].T@delta,delta.sum(axis=0)]
                if i:
                    delta = (delta@params[i*2].T)*(h[i]>0)
            rate = .003 if epoch < 25 else .0008 if epoch < 33 else .00025
            for j,(p,g) in enumerate(zip(params,grads)):
                m[j] = .9*m[j]+.1*g
                v[j] = .999*v[j]+.001*g*g
                p -= rate*((m[j]/(1-.9**step))/(np.sqrt(v[j]/(1-.999**step))+1e-8)+.001*p)
        if epoch % 5 == 0:
            print(epoch,float(loss)/len(x),flush=True)
    params[0] /= scale[:,None]
    params[1] -= mean@params[0]
    return dict(words=words,layers=[dict(bias=params[i+1].tolist(),**pack(params[i])) for i in (0,2,4)])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("training",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    network = train(*training(args.training))
    args.output.write_text(json.dumps(network,separators=(",",":"))+"\n")
