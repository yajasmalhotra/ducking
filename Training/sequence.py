"""Learn a key sequence from swipe transcripts without per-key timestamps."""
import argparse
import base64
import json
from pathlib import Path
import random
import re

import numpy as np
import torch
from torch import nn

from direct import CENTERS
from timing import motion

STEPS = 32
KEYS = np.array([CENTERS[k] for k in sorted(CENTERS)])
TIME = np.linspace(0, 1, STEPS)


def samples(xy):
    points = np.fromstring(xy, sep=" ").reshape(-1, 2)
    if len(points) < 6:
        return
    # As in the iOS extension, ignore motion below one display point.
    filtered = [points[0]]
    for p in points[1:-1]:
        if abs(p[0]-filtered[-1][0])*44 >= 1 or np.hypot(*((p-filtered[-1]) * [44, 56])) >= 1:
            filtered.append(p)
    filtered.append(points[-1])
    if len(filtered) < 6:
        return
    points = np.array(filtered)
    distance = np.r_[0, np.linalg.norm(np.diff(points, axis=0), axis=1).cumsum()]
    if not .45 < distance[-1] < 68:
        return
    t = .6*np.linspace(0, 1, len(points)) + .4*distance/distance[-1]
    curve = np.stack([np.interp(TIME, t, col) for col in points.T], axis=1)
    return curve, [len(points), distance[-1]]


def features(batch):
    xy = np.array([row[0] for row in batch])
    stats = np.array([row[1] for row in batch])
    data = [np.maximum(0, 1.65-np.linalg.norm(xy[:, :, None]-KEYS, axis=-1)),
            (xy-[5, 1.5])/[4, 1.5],
            np.broadcast_to(np.stack([TIME, TIME == 0, TIME == 1], axis=-1), (*xy.shape[:2], 3)),
            np.broadcast_to(np.log1p(stats[:, None, :])/[4, 3], (*xy.shape[:2], 2))]
    for step in [-1, 1, -3, 3, -6, 6]:
        delta = xy[:, np.clip(np.arange(STEPS)+step, 0, STEPS-1)]-xy
        data.extend([delta, np.linalg.norm(delta, axis=-1, keepdims=True)])
    return np.concatenate(data, axis=-1).astype(np.float32)


def paths(source, size):
    rng = random.Random(73220)
    words = []
    for line in source.open():
        raw, _, _, xy = line.rstrip().split("\t")
        word = re.sub(r"(.)\1+", r"\1", raw.replace("'", ""))
        if word.isascii() and word.isalpha() and 2 <= len(word) <= 16:
            yield word, xy
            words.append(word)
    for word in rng.sample(words, size):
        yield word, motion(word, rng)[1]


def export(model, filename):
    layers = []
    for layer in model:
        if isinstance(layer, nn.Linear):
            w = layer.weight.detach().numpy()
            scale = np.maximum(np.max(abs(w), axis=1), 1e-7)/127
            data = np.rint(w/scale[:, None]).astype(np.int8)
            layers.append(dict(scales=scale.tolist(), bias=layer.bias.tolist(),
                               data=base64.b64encode(data).decode("ascii")))
    filename.write_text(json.dumps(layers, separators=(",", ":")))


class Neighbors(nn.Module):
    """Collect the past, current and future states in the same order as Swift."""
    def __init__(self, step):
        super().__init__()
        self.step = step

    def forward(self, x):
        d = self.step
        return torch.cat((torch.cat((x[:, :d]*0, x[:, :-d]), 1), x,
                          torch.cat((x[:, d:], x[:, :d]*0), 1)), 2)


def train(args):
    torch.set_num_threads(3)
    torch.manual_seed(7831)
    labels, lengths, batches, batch = [], [], [], []
    for word, xy in paths(args.source, 12000):
        row = samples(xy)
        if row is None:
            continue
        batch.append(row)
        if len(batch) == 256:
            batches.append(features(batch))
            batch = []
        lengths.append(len(word))
        labels.append([ord(c)-96 for c in word] + [0]*(16-len(word)))
    if batch:
        batches.append(features(batch))
    x = torch.from_numpy(np.concatenate(batches))
    del batches
    y, n = torch.tensor(labels), torch.tensor(lengths)
    print("inputs", x.shape, flush=True)
    model = nn.Sequential(nn.Linear(x.shape[-1], 64), nn.ReLU(), nn.Linear(64, 48), nn.ReLU(), nn.Linear(48, 27))
    if args.temporal:
        # Two small temporal convolutions share evidence across nine frames.
        # Express them as dense layers over three neighbors for vDSP.
        model = nn.Sequential(nn.Linear(x.shape[-1], 64), nn.ReLU(),
                              Neighbors(1), nn.Linear(192, 64), nn.ReLU(),
                              Neighbors(3), nn.Linear(192, 48), nn.ReLU(),
                              nn.Linear(48, 27))
    criterion = nn.CTCLoss()
    optimizer = torch.optim.AdamW(model.parameters(), lr=.004)
    for epoch in range(22):
        if epoch in (13, 18):
            optimizer.param_groups[0]["lr"] *= .35
        total = 0
        for idx in torch.randperm(len(x)).split(256):
            logits = model(x[idx]).log_softmax(-1).transpose(0, 1)
            loss = criterion(logits, y[idx], torch.full((len(idx),), STEPS), n[idx])
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()
            total += loss.item()*len(idx)
        export(model, args.output)
        print(epoch+1, total/len(x), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--temporal",action="store_true")
    train(parser.parse_args())
