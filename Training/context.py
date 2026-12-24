"""Train the offline word-context scorer with NumPy on CC0 English sentences."""
import argparse
import base64
from collections import Counter
import json
import pathlib
import re

import numpy as np

EMBED, HIDDEN = 24, 48


def sentences(path):
    tokens = []
    for line in path.read_text().splitlines():
        for phrase in re.split(r"[^a-z' ]+", line.lower().replace("’", "'")):
            row = re.findall("[a-z]+(?:'[a-z]+)?", phrase)
            if len(row) > 1:
                tokens.append(row)
    return tokens


def examples(path):
    tokens = sentences(path)
    frequency = Counter(word for row in tokens for word in row)
    # The unknown output pools the remaining vocabulary. At inference we
    # only need a candidate's odds relative to this pooled class.
    words = [w for w, count in frequency.most_common(4096) if count >= 12]
    outputs = ["?"] + words[:512]
    inputs = ["?", "^"] + words
    encode = {word: i for i, word in enumerate(inputs)}
    labels = {word: i for i, word in enumerate(outputs)}
    records = [(encode.get(row[i-2], 0) if i > 1 else 1,
                encode.get(row[i-1], 0), labels.get(row[i], 0))
               for row in tokens for i in range(1, len(row))]
    return inputs, outputs, np.array(records, dtype=np.int32)


def bridge_examples(path):
    # Learn the middle word with both neighbors. Mask the right neighbor
    # on part of the data to also score the word at the initial lift.
    rows = sentences(path)
    common = Counter(w for row in rows for w in row).most_common(2048)
    words = [w for w, _ in common]
    # Everyday constructions underrepresented in the public sentences.
    # Include overlapping subjects so "we" alone doesn't imply a meal.
    patterns = [
        ("you we they", "are", "here there ready still getting leaving coming doing going working late back home hungry right online"),
        ("how why where when what who", "are", "you we they these those people things"),
        ("i he she we you they just already recently", "ate",
         "breakfast lunch dinner food pizza pasta rice chicken soup bread eggs sushi cake tacos something nothing everything too together out"),
        ("some more much enough any the", "food", "for was is to in at here on"),
        ("a very so pretty really", "good", "morning night day job luck time idea point news"),
        ("i we you they", "will", "be get see go make take need call let try do"),
        ("it went very really pretty", "well", "today enough with for this and so"),
        ("can should could will to", "meet", "up at tomorrow today again soon later"),
        ("i he she we they first", "met", "at her him yesterday last before in there"),
        ("take turn drop get put switch", "off", "the my your his her our work"),
        ("part one lot out end all rest", "of", "the my your his her our this these"),
    ]
    extra = [(a, target, b) for left, target, right in patterns
             for a in left.split() for b in right.split()]
    inputs = list(dict.fromkeys(["?", "^"] + words + [w for row in extra for w in row]))
    outputs = list(dict.fromkeys(["?"] + words[:192] + [w for _, w, _ in extra]))
    encode = {w: i for i, w in enumerate(inputs)}
    labels = {w: i for i, w in enumerate(outputs)}
    triples = [(a, w, b) for row in rows for a, w, b in zip(["^"] + row, row, row[1:])]
    triples.extend(extra * 12)
    rng = np.random.default_rng(71)
    records = [(encode.get(a, 0), 1 if mask else encode.get(b, 0), labels.get(w, 0))
               for (a, w, b), mask in zip(triples, rng.random(len(triples)) < 0.4)]
    return inputs, outputs, np.array(records, dtype=np.int32)


def train(inputs, outputs, data):
    rng = np.random.default_rng(25)
    rng.shuffle(data)
    split = int(len(data)*0.95)
    data, check = data[:split], data[split:]
    counts = np.bincount(data[:, -1], minlength=len(outputs)) + 1
    prior = np.log(counts / counts.sum()).astype(np.float32)
    def matrix(n, m):
        return rng.normal(0, 0.14, size=(n, m)).astype(np.float32)

    embedding = matrix(len(inputs), EMBED)
    slots = data.shape[1]-1
    weights = matrix(slots*EMBED, HIDDEN)
    bias = np.zeros(HIDDEN, dtype=np.float32)
    head = matrix(HIDDEN, len(outputs))
    intercept = prior.copy()
    params = [embedding, weights, bias, head, intercept]
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]

    def forward(indices):
        x = embedding[indices].reshape(-1, slots*EMBED)
        hidden = np.maximum(0, x @ weights + bias)
        logits = hidden @ head + intercept
        probs = np.exp(logits - logits.max(axis=1, keepdims=True))
        return x, hidden, probs / probs.sum(axis=1, keepdims=True)

    best, step = np.inf, 0
    print(len(inputs), "inputs,", len(outputs), "outputs,", len(data), "examples")
    for epoch in range(11):
        rng.shuffle(data)
        for i in range(0, len(data), 1024):
            batch = data[i:i+1024]
            indices = batch[:, :-1].copy()
            indices[rng.random(indices.shape) < 0.06] = 0
            x, hidden, delta = forward(indices)
            delta[np.arange(len(batch)), batch[:, -1]] -= 1
            delta /= len(batch)
            back = (delta @ head.T)*(hidden > 0)
            grad = np.zeros_like(embedding)
            np.add.at(grad, indices.reshape(-1), (back @ weights.T).reshape(-1, EMBED))
            gradients = [grad, x.T @ back, back.sum(axis=0), hidden.T @ delta, delta.sum(axis=0)]
            step += 1
            for j, (p, g) in enumerate(zip(params, gradients)):
                m[j] = 0.9*m[j] + 0.1*g
                v[j] = 0.999*v[j] + 0.001*g*g
                rate = 0.008 if epoch < 8 else 0.002
                p -= rate*(m[j]/(1-0.9**step))/(np.sqrt(v[j]/(1-0.999**step))+1e-8)
        _, _, prob = forward(check[:, :-1])
        loss = -np.log(prob[np.arange(len(check)), check[:, -1]]).mean()
        print(f"epoch {epoch+1} validation loss {loss:.5f}", flush=True)
        if loss < best:
            best = loss
            saved = [p.copy() for p in params]
    embedding, weights, bias, head, intercept = saved

    def quantize(x):
        scale = float(np.abs(x).max())/127
        packed = np.rint(x/scale).astype(np.int8)
        return {"scale": scale, "data": base64.b64encode(packed.tobytes()).decode()}

    # Fold the reference class and log unigram odds into the final layer.
    offsets = intercept-prior
    return dict(inputs=inputs, outputs=outputs, prior=prior.tolist(), embedding=quantize(embedding),
                weights=quantize(weights.T), bias=bias.tolist(),
                head=quantize((head-head[:, :1]).T), offsets=(offsets-offsets[0]).tolist())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sentences", type=pathlib.Path)
    parser.add_argument("output", type=pathlib.Path)
    args = parser.parse_args()
    model = train(*examples(args.sentences))
    model["bridge"] = train(*bridge_examples(args.sentences))
    args.output.write_text(json.dumps(model, separators=(",", ":")) + "\n")
