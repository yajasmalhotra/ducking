"""Learn soft word classes from preceding words and calibrate close swipe decisions."""
import argparse
import base64
import json
from pathlib import Path

import numpy as np

from context import sentences
from selection import calibrate


def classes(inputs, path):
    # Factor adjacent-word counts into two probability distributions over
    # hidden classes. Words that occur after similar cues can share data.
    vocab = {w: i for i, w in enumerate(inputs)}
    ids = [[vocab.get(w, 0) for w in row] for row in sentences(path)]
    n = len(vocab)
    pairs = [a*n+b for row in ids for a, b in zip(row, row[1:]) if a and b]
    keys, counts = np.unique(pairs, return_counts=True)
    i, j = keys // n, keys % n
    rng = np.random.default_rng(83051)
    k = 16
    a, b = rng.gamma(1, 1, (2, n, k))
    for _ in range(45):
        # Posterior responsibility for each observed pair. A modest prior
        # prevents a singleton from ruling out a plausible word entirely.
        weights = a[i]*b[j]
        weights *= (counts / weights.sum(axis=1))[:, None]

        def update(index):
            return np.stack([np.bincount(index, w, minlength=n) for w in weights.T], axis=1)+.085

        a, b = update(i), update(j)
        a /= a.sum(axis=1, keepdims=True)
        b /= b.sum(axis=0, keepdims=True)
    # Store P(class | previous) and P(class | candidate) on a square-root
    # scale. The lift relative to chance divides out the class prior.
    mass = weights.sum(axis=0)+n*.085
    prior = mass/mass.sum()
    b *= mass
    b /= b.sum(axis=1, keepdims=True)
    rows = np.rint(255*np.sqrt(np.stack([a, b]))).astype('uint8')
    return dict(data=base64.b64encode(rows.tobytes()).decode(), prior=prior.tolist())


def tables(inputs, model):
    keys = {w: i for i, w in enumerate(inputs)}
    left, right = (np.frombuffer(base64.b64decode(model['data']), dtype='uint8').reshape(2, len(inputs), -1)/255)**2
    left /= np.array(model['prior'])

    def cue(prev, word):
        i, j = keys.get(prev), keys.get(word)
        if not i or not j:
            return 0.
        return float(np.log(np.clip(left[i]@right[j], .04, 25)))

    return cue


def examples(path, cue):
    pending = []
    with path.open() as rows:
        for line in rows:
            fields = line.rstrip("\n").split("\t")
            if fields[0] == 'fluent':
                _, first, word, values = fields
                x = np.fromstring(values, sep=',')/1000
                assert len(x) == 77
                pending.append((first, word, x))
            elif len(fields) == 5:
                kind, target, context, first, rest = fields
                if pending and kind == 'gesture':
                    prev = context.split()[-1]
                    a = cue(prev, first)
                    opts = []
                    for lead, w, x in pending:
                        if lead != first or w not in rest.split(','):
                            continue
                        b = cue(prev, w)
                        opts.append((w, np.r_[x, a, b, b-a]))
                    if opts:
                        yield target, context, first, opts
                pending.clear()


def fit(paths, cue):
    rows = []
    for path in paths:
        for target, _, first, readings in examples(path, cue):
            for word, x in readings:
                if target in (first, word):
                    rows.append((x, int(target == word)))
    print(len(rows), "comparisons,", sum(y for _, y in rows), "alternative targets")
    return calibrate(rows, units=16)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sentences", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    model = json.loads(Path("Engine/context.txt").read_text())
    result = classes(model["inputs"], args.sentences)
    result["decision"] = fit(args.logs, tables(model["inputs"], result))
    model["fluency"] = result
    args.destination.write_text(json.dumps(model, separators=(",", ":")) + "\n")
