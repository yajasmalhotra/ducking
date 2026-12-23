"""Calibrate when to accept a short-word classifier's alternate reading."""
import argparse
import json
import math
from pathlib import Path
import random
import re

import numpy as np

from recognition import spelling
from timing import motion
from train import ROOT


def simulate(sentences):
    rng = random.Random(402771)
    source = (ROOT/"Engine"/"Predictor.swift").read_text()
    slang = source.split("static let shorthand:", 1)[1].split('"""')[1].split()
    everyday = source.split('static let everyday = Set("""', 1)[1].split('"""')[0].split()
    ranked = [w for w in (ROOT/"Engine"/"recognized.txt").read_text().splitlines()
              if not w.startswith("#") and w.isalpha() and 2 <= len(spelling(w)) <= 6]
    # Include uncommon short words and spelling neighbors as well as the
    # short function words that dominate ordinary sentences.
    pool = [(w,"") for w in ranked[:3200]*5+ranked[:300]*17+(slang+everyday)*16]
    rows = []
    for sentence in re.split("[^a-z' ]+",sentences.read_text().lower().replace("’","'")):
        words = re.findall("[a-z]+(?:'[a-z]+)?",sentence)
        for i,w in enumerate(words):
            if 2 <= len(spelling(w)) <= 6:
                rows.append((w," ".join(words[max(0,i-2):i])))
    pool += rng.sample(rows,16000)
    rng.shuffle(pool)
    for word,prefix in pool:
        path = spelling(word)
        if not 2 <= len(path) <= 6 or not path.isalpha():
            continue
        duration, text = motion(path,rng)
        xy = list(map(float,text.split()))
        n = len(xy)//2
        if n < 6:
            continue
        # Vary the extent and direction of overshoot around a turn and
        # let the thumb release early or keep moving toward a neighbor.
        if rng.random() < .55:
            dx, dy = rng.gauss(0,.52),rng.gauss(0,.36)
            stretch = rng.gauss(.03,.14)
            for i in range(n):
                t = i/(n-1)
                for j,delta,limit in [(0,dx,10),(1,dy,3)]:
                    pos = xy[i*2+j]
                    direct = (1-t)*xy[j]+t*xy[-2+j]
                    xy[i*2+j] = min(limit,max(0,pos+t*t*delta+stretch*(pos-direct)))
        times = " ".join(str(i*duration/(n-1)) for i in range(n))
        print(word,prefix,duration," ".join(f"{v:.5f}" for v in xy),times,"gesture",sep="\t")


def extend(a,b,x,labels):
    return x+[int(a in labels),len(a),len(b),int(a[0]==b[0]),int(a[-1]==b[-1]),
              x[6]-x[17],x[7]-x[18],x[8]-x[19]]


def comparisons(source,labels):
    data = []
    current = None
    for line in source.open():
        fields = line.rstrip().split("\t")
        if fields[0] == "vote":
            _,a,b,features = fields
            x = [int(n)/1000 for n in features.split(",")]
            current = (a,b,extend(a,b,x,labels))
        elif current is not None:
            a,b,x = current
            current = None
            if fields[1] in (a,b) and fields[3] == a:
                data.append((x,int(fields[1]==b)))
    return data


def calibrate(data,units=12):
    x = np.array([row for row,_ in data])
    y = np.array([label for _,label in data])
    mean,scale = x.mean(axis=0),np.maximum(x.std(axis=0),.01)
    x = (x-mean)/scale
    rng = np.random.default_rng(74421)
    w = rng.normal(0,.15,(x.shape[1],units))
    b = np.zeros(units)
    head = rng.normal(0,.15,units)
    bias = np.zeros(1)
    params = [w,b,head,bias]
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]
    step = 0
    for epoch in range(45):
        order = rng.permutation(len(x))
        for i in range(0,len(order),128):
            step += 1
            ids = order[i:i+128]
            h = np.maximum(0,x[ids]@w+b)
            dz = (1/(1+np.exp(-(h@head+bias)))-y[ids])/len(ids)
            dh = dz[:,None]*head*(h>0)
            grads = [x[ids].T@dh,dh.sum(axis=0),h.T@dz,dz.sum(keepdims=True)]
            for j,(p,g) in enumerate(zip(params,grads)):
                g += .002*p
                m[j] = .9*m[j]+.1*g
                v[j] = .999*v[j]+.001*g*g
                rate = .007 if epoch < 33 else .001
                p -= rate*(m[j]/(1-.9**step))/(np.sqrt(v[j]/(1-.999**step))+1e-8)
    w /= scale[:,None]
    b -= mean@w
    return dict(weights=np.column_stack((w.T,b,head)).tolist(),bias=float(bias[0]))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulate",type=Path,help="generate independent swipes with Tatoeba prefixes")
    parser.add_argument("--model",type=Path)
    parser.add_argument("--install",type=Path,help="add recognition weights to an existing context resource")
    parser.add_argument("logs",type=Path,nargs="*")
    args = parser.parse_args()
    if args.simulate:
        simulate(args.simulate)
    elif args.model:
        model = json.loads(args.model.read_text())
        if args.logs:
            labels = set(model["words"])
            rows = [row for path in args.logs for row in comparisons(path,labels)]
            model["selection"] = calibrate(rows)
        if args.install:
            context = json.loads(args.install.read_text())
            context["stroke"] = model
            args.install.write_text(json.dumps(context,separators=(",",":"))+"\n")
        else:
            print(json.dumps(model,separators=(",",":")))
    else:
        parser.error("provide sentences for simulation or a model and disagreement logs")
