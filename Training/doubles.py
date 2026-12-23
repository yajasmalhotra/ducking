"""Distill repeated-key spelling choices from CC0 text and the frozen word embeddings."""
import argparse
import base64
from collections import Counter
import json
from pathlib import Path

import numpy as np

from context import sentences

# Supplemental conversational constructions. The two spellings in each row
# visit identical keys. Leave plausible continuations on both sides unlabeled.
PAIRS = {
    ("to", "too"): (
        "get see start send make eat meet buy book bring stay finish let play watch help do try learn pay sleep use change keep leave find run call talk work take give ask come visit read think add reply catch tell drive check pick show know stop go chat put hold say",
        "big small late early hard easy hot cold little much many expensive fast slow soon long short loud far high low good bad large close tired busy heavy tight light bright dark sweet salty strong weak old young sick nice boring weird distracting complicated difficult often excited quick deep dry warm serious quickly slowly loudly quietly easily closely heavily quiet scared pretty lazy nervous soft funny kind happy"),
    ("feel", "fell"): (
        "better worse fine well safe sick bad lucky free sad happy great good tired right weird comfortable sorry guilty scared proud lonely awful anxious excited nervous stupid terrible welcome ready angry like confident relieved ill amazing",
        "asleep apart down through behind over backwards forward into off onto out flat ill short open under victim hard"),
    ("meet", "met"): (
        "up tomorrow soon tonight today requirements daily weekly monthly regularly later",
        "yesterday previously last before recently once earlier"),
    ("good", "god"): (
        "morning afternoon evening night day job idea ideas point news luck reason work question time thing times stuff enough choice",
        "knows bless forbid willing almighty save"),
    ("of", "off"): (
        "these those them mine course things people times others which what whom doing having being going getting",
        "topic campus screen duty limits guard balance track site road work line season tomorrow today"),
}


def features(model):
    # The two language tasks capture complementary information about
    # grammatical role. Reuse the already quantized embeddings for both.
    tables = []
    for layer in (model, model["bridge"]):
        matrix = layer["embedding"]
        data = np.frombuffer(base64.b64decode(matrix["data"]), dtype=np.int8)
        values = data.astype(float).reshape(len(layer["inputs"]), -1)*matrix["scale"]
        tables.append(dict(zip(layer["inputs"][2:], values[2:])))
    return tables


def fit(counts, tables):
    words = sorted(set(counts[0]) | set(counts[1]) | set(tables[0]))
    zero = np.zeros(24)
    x = np.array([np.concatenate([t.get(w, zero) for t in tables]) for w in words])
    x = np.column_stack((np.ones(len(words)), x))
    n = np.array([[group[w] for group in counts] for w in words], dtype=float)
    # Limit the leverage of a few very common function words. Balance the
    # classes so that the usual first choice doesn't win a second time.
    weight = np.log1p(n)
    weight *= weight.sum(axis=0).min()/weight.sum(axis=0)
    mass = weight.sum(axis=1)
    beta = np.zeros(x.shape[1])
    ridge = np.eye(len(beta))*1.5
    for _ in range(10):
        p = 1/(1+np.exp(-(x @ beta)))
        grad = x.T @ (mass*p-weight[:,1])+ridge @ beta
        hess = x.T @ ((mass*p*(1-p))[:,None]*x)+ridge
        beta -= np.linalg.solve(hess, grad)
    # A word-specific residual preserves idioms. Export only votes with a
    # clear margin so the keyboard needs one dictionary lookup per word.
    residual = np.log1p(n[:,1]) - np.log1p(n[:,0])
    # The single-letter spelling can be orders of magnitude more frequent.
    # Cap the frequency adjustment to avoid overrating rare forms.
    residual += np.clip(0.25*np.log(n[:,0].sum()/n[:,1].sum()), -0.55, 0.55)
    odds = np.clip(x @ beta, -1.25, 1.25) + residual
    return {w: int(np.sign(v)) for w, v in zip(words, odds) if abs(v) >= 2.9}


def train(rows, model):
    tables = features(model)
    next_words, before = {}, {}
    for row in rows:
        for word, right in zip(row, row[1:]):
            next_words.setdefault(word, Counter())[right] += 1
            before.setdefault(right, Counter())[word] += 1
    result = {}
    for pair, examples in PAIRS.items():
        groups = []
        for word, extra in zip(pair, examples):
            counts = next_words[word].copy()
            counts.update({w: 16 for w in extra.split()})
            groups.append(counts)
        votes = fit(groups, tables)
        # Leave continuations seen repeatedly on both sides (such as
        # "many") to the full two-sided comparison.
        votes = {r: v for r, v in votes.items() if min(next_words[w][r] for w in pair) < 6}
        # Prepositions alone rarely resolve an "of/off" ambiguity. Leave
        # them to the existing two-sided model and particle rules.
        if pair == ("of", "off"):
            for word in "and of in on to from with by for at as into".split():
                votes.pop(word, None)
        # A strong existing construction can veto a suggestion. Store only
        # the disagreements that occur often enough to be meaningful.
        a, b = (before[w] for w in pair)
        # A noun can have many modifiers but still strongly select "of".
        share = 0.25 if pair == ("of", "off") else 0.6
        left = {w: 1 if b[w] > a[w] else -1 for w in sorted(a.keys() | b.keys())
                if max(a[w], b[w]) >= 5 and max(a[w], b[w]) >= share*sum(next_words[w].values())
                and max(a[w], b[w]) >= 6*(1+min(a[w], b[w]))}
        result[pair[0]] = {"other": pair[1], "scores": votes, "left": left}
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sentences", type=Path)
    parser.add_argument("context", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    model = json.loads(args.context.read_text())
    model["doubles"] = train(sentences(args.sentences), model)
    args.output.write_text(json.dumps(model, separators=(",", ":"))+"\n")
