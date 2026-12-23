"""Distill same-path spelling choices from CC0 text and the frozen word embeddings."""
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


def balanced_fit(x, n, penalty):
    weight = np.log1p(n)
    weight *= weight.sum(axis=0).min()/weight.sum(axis=0)
    mass = weight.sum(axis=1)
    beta = np.zeros(x.shape[1])
    ridge = np.eye(len(beta))*penalty
    for _ in range(10):
        p = 1/(1+np.exp(-(x @ beta)))
        grad = x.T @ (mass*p-weight[:,1])+ridge @ beta
        hess = x.T @ ((mass*p*(1-p))[:,None]*x)+ridge
        beta -= np.linalg.solve(hess, grad)
    return x @ beta


def fit(counts, tables):
    words = sorted(set(counts[0]) | set(counts[1]) | set(tables[0]))
    zero = np.zeros(24)
    x = np.array([np.concatenate([t.get(w, zero) for t in tables]) for w in words])
    x = np.column_stack((np.ones(len(words)), x))
    n = np.array([[group[w] for group in counts] for w in words], dtype=float)
    # Limit the leverage of a few very common function words. Balance the
    # classes so that the usual first choice doesn't win a second time.
    logits = balanced_fit(x, n, 1.5)
    # A word-specific residual preserves idioms. Export only votes with a
    # clear margin so the keyboard needs one dictionary lookup per word.
    residual = np.log1p(n[:,1]) - np.log1p(n[:,0])
    # The single-letter spelling can be orders of magnitude more frequent.
    # Cap the frequency adjustment to avoid overrating rare forms.
    residual += np.clip(0.25*np.log(n[:,0].sum()/n[:,1].sum()), -0.55, 0.55)
    odds = np.clip(logits, -1.25, 1.25) + residual
    return {w: int(np.sign(v)) for w, v in zip(words, odds) if abs(v) >= 2.9}


# The contraction and ordinary spelling have exactly the same path.
# Each tuple supplies preceding and following words for low-coverage
# conversational constructions. Public sentences supply both sides.
reporting = "think thought knew know guess suppose believe hope sure said say maybe apparently glad afraid wonder realize remember"
subjects = "he she it who that this app update keyboard button feature option tool"
actions = "send leave call make bring play stay try meet talk catch have get see find ask come go give start check use take look tell run grab plan move keep help work eat finish watch"
forms = {
    ("were", "we're"): (
        ("i you they we there these those people friends things kids both others all","they you we there those these"),
        (reporting,"ready alone happy fine sorry late here home leaving coming getting back together open busy closed")),
    ("its", "it's"): (
        ("under over lost keeps kept changed uses makes takes at with on of for in by from has during holds",
         "size owner end side color centre center value position shape life purpose place head name way own cost tail power number price"),
        (reporting+" if because unless but now","hot cold easy hard late great bad good fine raining working true false possible clear already been getting really time")),
    ("well", "we'll"): (
        ("doing went worked very too pretty really as so quite extremely surprisingly fairly amazingly unusually done feeling",
         "done made worth known earned said played deserved written received enough below above"),
        (reporting+" then tomorrow hopefully", actions+" need be")),
    ("ill", "i'll"): (
        ("fell feel felt feeling become became seriously very terminally mentally terribly extremely quite critically suddenly gravely still sick",
         "health effects effect person patient people patients child advised fitting"),
        (reporting, actions+" need be")),
    ("lets", "let's"): (
        (subjects, "him her you them us me people everyone users players"),
        ("okay ok hey alright so please anyway now", actions+" not do build")),
}


def grammatical_roles(rows, before, following, tables):
    # Learn what can follow an auxiliary without needing the contraction
    # itself in the corpus. Use one set of contexts for supervision and
    # disjoint contexts plus the frozen embeddings as predictors.
    words = sorted(w for w, group in before.items()
                   if w.isalpha() and len(w) >= 2 and w in following and sum(group.values()) >= 4)
    def counts(context, reverse=False):
        groups = following if reverse else before
        cues = context.split()
        return np.array([sum(groups[w][c] for c in cues) for w in words], dtype=float)

    # Requiring an explicit subject avoids labeling inverted questions
    # (e.g. "will you" or "were those") as verbs or predicates.
    modal, copula = Counter(), Counter()
    for row in rows:
        for subject, aux, word in zip(row, row[1:], row[2:]):
            if subject not in {"he","she","it","we","they","i","you","who","that","this"}:
                continue
            if aux in {"will","would","wouldn't","could","couldn't","should","won't","might","must","shall"}:
                modal[word] += 1
            if aux in {"is","was","are","were","am","isn't","wasn't","aren't"}:
                copula[word] += 1
    verbs = counts("he'll she'll you'll they'll i'd you'd we'd they'd") + [modal[w] for w in words]
    predicates = counts("i'm you're they're he's she's that's") + [copula[w] for w in words]
    nouns = counts("his their our your my this every each")
    # Avoid using rare or ambiguous training labels at full weight.
    def features(table):
        zero = np.zeros(24)
        return np.array([table.get(w, zero) for w in words])
    columns = [np.ones(len(words))]
    for position in (0,-1):
        boundary = Counter(row[position] for row in rows)
        columns.append(np.log1p([boundary[w] for w in words]))
    for context in ("the", "a an", "that these those", "and or but", "to",
                    "can can't don't didn't doesn't", "you we i they", "he she it",
                    "be been being", "very too so quite really",
                    "in on by at of for from", "have had has", "not just"):
        columns.append(np.log1p(counts(context)))
    for context in ("is are was were been have has", "it you me him her us them",
                    "the an a this that", "of", "to"):
        columns.append(np.log1p(counts(context, True)))
    for suffix in ("ed","ly","ing","ous","al","ic","able","s","tion","ment","ity","er","en"):
        columns.append([w.endswith(suffix) for w in words])
    x = np.column_stack(columns + [features(table) for table in tables])
    def classify(positive, negative):
        n = np.column_stack((negative, positive))
        return balanced_fit(x, n, 2) + np.log1p(positive) - np.log1p(negative)

    base = classify(verbs, predicates+nouns)
    complement = classify(predicates, nouns)
    # Words that freely introduce subjects or attach to noun phrases
    # don't distinguish an initial question from a statement.
    closed = set(("the only those this that these each both most which all more some any our his their her your its my "
                  "what who why how where when there here whose you she they him them then also because and but "
                  "such much for with one two tom mary someone anyone everyone something everything nothing").split())
    determiner = counts("the this that our his her your a an my their")
    infinitive = counts("to can can't don't didn't doesn't")
    # Common modal adverbs can also start a future construction.
    future = counts("will would won't")
    result = {"verbs":[], "predicates":[], "subjects":[], "clauses":[]}
    for i,w in enumerate(words):
        if w in closed or len(w) < 3:
            continue
        if (base[i] >= 2.2 or (base[i] >= 1.25 and infinitive[i] >= 5)
                or (w.endswith("ly") and future[i] >= 3)):
            result["verbs"].append(w)
        if complement[i] >= 2.6 and (predicates[i] or w.endswith(("ed","ing","ly"))):
            result["predicates"].append(w)
        if complement[i] <= -2.1 and determiner[i] >= 3 and not w.endswith("s"):
            result["subjects"].append(w)
    # Use clause introductions only for an offer, never for automatic
    # insertion. "If" permits both "if its ..." and "if it's ...".
    clauses = counts("i'm he's she's we're you're they're", True)
    result["clauses"] = [w for w,n in zip(words, clauses) if n >= 4]
    return result


def apostrophes(before, following, opening, tables):
    # Learn from both embedding tables, as for repeated keys. The words
    # after pronoun + auxiliary constructions provide additional examples
    # of verbs, predicates and possessive noun phrases.
    parallels = {
        "its": ["our", "their", "his", "my"],
        "it's": ["that's", "he's", "she's"],
        "we're": ["they're", "you're", "i'm"],
        "i'll": ["we'll", "will"],
        "we'll": ["i'll", "will"],
    }
    result = {}
    for pair, examples in forms.items():
        def votes(side):
            counts = before if side == 0 else following
            groups = []
            for word, extra in zip(pair, examples):
                group = counts.get(word, Counter()).copy()
                if side == 1:
                    for related in parallels.get(word, []):
                        for term, count in following.get(related, {}).items():
                            if count >= 3:
                                group[term] += min(9, count//2)
                group.update({w: 18 for w in extra[side].split()})
                groups.append(group)
            votes = fit(groups, tables)
            return {w: y for w,y in votes.items()
                    if w.isalpha() and min(g[w] for g in groups) < 4}
        # An initial "were" is often a question. An internal "were" is
        # commonly followed by the same predicates as "we're". Learn
        # additional opening-only cues from declarative constructions.
        plain, contracted = pair
        start = {}
        for term, count in opening[contracted].items():
            if count >= 3 and not opening[plain][term]:
                start[term] = 1
        if plain == "were":
            for role in ("i'm", "they're", "you're", "he's", "she's", "we're"):
                for term in opening[role]:
                    if len(term) > 4 and term.endswith("ing") and not term.endswith("thing"):
                        start[term] = 1
        left, right = votes(0), votes(1)
        # A verb like "remember" can take both a clause and a noun
        # phrase. Require independent evidence for an automatic swap.
        if plain == "its":
            for w, vote in list(left.items()):
                counts = following.get(w, Counter())
                objects = sum(counts[t] for t in ("my","your","our","his","their"))
                clauses = sum(counts[t] for t in ("it's","he's","she's","we're","they're","i'm"))
                if vote > 0 and (counts["its"] or clauses < 2 or clauses < objects):
                    del left[w]
        # "Its only ..." may introduce a noun. "Were a ..." may start
        # a question. Don't decide from these words alone.
        ambiguous = {"its":"only still very quite too most more",
                     "were":"a an the both"}.get(plain,"")
        for w in ambiguous.split():
            right.pop(w, None)
            start.pop(w, None)
        result[plain] = {"other":contracted, "left":left, "scores":right,
                         "opening":{w:v for w,v in start.items() if w not in right}}
    return result



def train(rows, model):
    tables = features(model)
    next_words, before = {}, {}
    opening = {word: Counter() for word in [w for pair in forms for w in pair] +
               ["i'm", "they're", "you're", "he's", "she's"]}
    for row in rows:
        if row[0] in opening:
            opening[row[0]][row[1]] += 1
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
    result.update(apostrophes(before,next_words,opening,tables))
    model["roles"] = grammatical_roles(rows, before, next_words, tables)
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
