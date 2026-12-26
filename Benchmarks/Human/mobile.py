"""Generate target-blind Typing37k queries or score paired Swift runs."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("data", type=Path)
parser.add_argument("runs", nargs="*", type=Path)
parser.add_argument("--selected", action="store_true",
                    help="Measure manual spelling offers on a selected word after Space abstains")
parser.add_argument("--audit-highlights", action="store_true",
                    help="Group unapplied highlights by edit type and count the cost of accepting them")
parser.add_argument("--two-keys", action="store_true", help="Also report two-letter input metrics")
parser.add_argument("--five-only", action="store_true", help="With --contextual, replay just five-letter inputs")
mode = parser.add_mutually_exclusive_group()
mode.add_argument("--practice", action="store_true", help="Score scripted repeated selections from Space.swift --practice")
mode.add_argument("--contextual", action="store_true", help="Replay 6–14 letter lowercase words after a typed word in Space.swift")
mode.add_argument("--openings", action="store_true", help="Score title-cased first words through Space.swift --sentence")
mode.add_argument("--prefixes", action="store_true", help="Score completions of correctly typed alphabetic words")
mode.add_argument("--suggestions", action="store_true", help="Score two alternatives beside the quoted input")
args = parser.parse_args()
if args.five_only and not args.contextual:
    parser.error("--five-only requires --contextual")
if args.selected and (not args.runs or not (args.contextual or args.openings) or args.audit_highlights):
    parser.error("--selected needs --contextual or --openings and selected-word replay output")
word_lengths = range(5, 6) if args.five_only else range(6, 15)
if args.audit_highlights and (not args.runs or not (args.contextual or args.openings)):
    parser.error("--audit-highlights needs --contextual or --openings and a --record-highlight replay")
digest = hashlib.sha256(args.data.read_bytes()).hexdigest()
if digest != "3dd30c30eaf9871ce14506013645f71768211ee4d59393e2534b99a946077c3b":
    raise ValueError("Expected the pinned Typing37k-clean JSONL")

queries = defaultdict(Counter)
with args.data.open() as source:
    for row in map(json.loads, source):
        if row["status"] == "removed":
            continue
        # Split on the prompt so related messages stay on the same side.
        split = "dev" if row["sentence_id"] % 5 == 0 else "test"
        left = "_"
        for typed, target, alternatives in zip(row["typed_words"], row["gold_words"],
                                               row["gold_alts"], strict=True):
            gold = frozenset(w.lower() for w in [target] + alternatives)
            if args.openings:
                if typed.isascii() and typed.isalpha() and typed.istitle() and len(typed) >= 2:
                    queries[typed.lower(), left][split, gold] += row["count"]
                break
            if args.contextual or args.practice:
                if left != "_" and typed.isascii() and typed.isalpha() and typed.islower() and len(typed) in word_lengths:
                    queries[typed, left][split, gold] += row["count"]
            elif args.prefixes:
                if typed.isalpha() and typed.lower() in gold:
                    completion = frozenset([typed.lower()])
                    for end in range(1, len(typed)):
                        queries[typed[:end], left][split, completion] += row["count"]
            else:
                queries[typed, left][split, gold] += row["count"]
            left = typed

if not args.runs:
    for raw, previous in queries:
        print("mobile", "_", raw, previous, sep="\t")
    raise SystemExit

if args.practice:
    # Score distinct queries only. A word may have different intended
    # meanings in the same context. Keep those out of the clear cases.
    expected = None
    for file in args.runs:
        counts = Counter()
        picks = {}
        with file.open() as source:
            for line in source:
                tag, blank, raw, previous, pick, highlight, answer, preview, reversible = line.rstrip().split("\t")
                key = raw, previous
                assert tag == "mobile" and blank == "_" and reversible == "true"
                assert key in queries and key not in picks
                picks[key] = pick
                golds = [gold for _, gold in queries[key]]
                if all(raw in gold for gold in golds):
                    label = "valid input"
                elif all(raw not in gold and pick in gold for gold in golds):
                    label = "correct pick"
                else:
                    label = "other or ambiguous"
                counts[label, "total"] += 1
                if answer != raw:
                    counts[label, "picked" if answer == pick else "different"] += 1
        if expected is None:
            expected = picks
        assert expected == picks
        for label in ["correct pick", "valid input", "other or ambiguous"]:
            print(file.name, label, counts[label, "total"], "picked", counts[label, "picked"],
                  "different", counts[label, "different"])
    raise SystemExit

if args.selected:
    for file in args.runs:
        counts = Counter()
        with file.open() as source:
            for line, key in zip(source, queries, strict=True):
                tag, blank, raw, previous, highlight, answer, offered, reversible = line.rstrip().split("\t")
                assert tag == "mobile" and blank == "_" and (raw, previous) == key and reversible == "true"
                choices = [] if offered == "_" else offered.lower().split("|")
                assert len(choices) <= 2 and raw.lower() not in choices
                if answer.lower() != raw.lower():
                    assert not choices
                    continue
                for (_, gold), count in queries[key].items():
                    if raw.lower() in gold:
                        counts["valid"] += count
                        counts["valid with offer"] += count * bool(choices)
                        continue
                    counts["untouched typos"] += count
                    if choices:
                        counts["shown"] += count
                        counts["correct first"] += count * (choices[0] in gold)
                        counts["correct available"] += count * bool(gold.intersection(choices))
                    if highlight.lower() in gold:
                        counts["correct highlight before Space"] += count
                        counts["available on selection"] += count * bool(gold.intersection(choices))
                        counts["first on selection"] += count * bool(choices and choices[0] in gold)
        print(file.name, dict(counts))
    raise SystemExit

runs = []
highlights = []
for file in args.runs:
    answers = {}
    highlighted = {}
    with file.open() as source:
        for line, key in zip(source, queries, strict=True):
            fields = line.rstrip().split("\t")
            if args.openings or args.contextual:
                if len(fields) == 8:
                    highlighted[key] = (fields.pop(4).lower(), fields[-2].lower())
                tag, blank, raw, previous, answer, preview, reversible = fields
                assert reversible == "true"
            else:
                tag, blank, raw, previous, answer, ns = fields
            assert tag == "mobile" and blank == "_" and (raw, previous) == key
            answers[key] = answer.lower()
    runs.append(answers)
    assert not highlighted or len(highlighted) == len(queries)
    highlights.append(highlighted)


# Compare each untouched spelling with the preview actually shown.
# A completion can be welcome in the bar yet harmful on Space.
def change_type(raw, highlight):
    if highlight.startswith(raw):
        return "completion"
    if highlight.replace("'", "") == raw:
        return "apostrophe"
    if len(raw) == len(highlight):
        changes = [i for i, (a, b) in enumerate(zip(raw, highlight)) if a != b]
        if len(changes) == 1:
            return "substitute"
        if len(changes) == 2:
            i, j = changes
            if i + 1 == j and raw[i:j+1][::-1] == highlight[i:j+1]:
                return "swap"
    if abs(len(raw) - len(highlight)) == 1:
        long, short = sorted((raw, highlight), key=len, reverse=True)
        if any(long[:i] + long[i+1:] == short for i in range(len(long))):
            return "insert" if len(raw) < len(highlight) else "delete"
    return "other"


def audit_highlights(run, highlights):
    decisions = defaultdict(Counter)
    for key, observations in queries.items():
        raw = key[0].lower()
        shown = highlights[key][0]
        if run[key] != raw or shown in ("_", raw):
            continue
        group = change_type(raw, shown)
        for (_, gold), count in observations.items():
            if raw in gold:
                result = "valid alternative" if shown in gold else "spoil"
            else:
                result = "fix" if shown in gold else "wrong"
            decisions[group][result] += count
    return decisions

if args.audit_highlights:
    for i, run in enumerate(runs):
        if not highlights[i]:
            parser.error("--audit-highlights requires --record-highlight for each replay")
        for edit, stats in sorted(audit_highlights(run, highlights[i]).items()):
            print("unapplied", i, edit, dict(stats))

totals = defaultdict(Counter)
for key, observations in queries.items():
    typed = key[0].lower()
    original = runs[0][key]
    for (split, gold), count in observations.items():
        for i, run in enumerate(runs):
            answer = run[key]
            sections = [split, "all"]
            if args.two_keys and len(typed) == 2 and typed.isascii() and typed.isalpha():
                sections.append("two-keys")
            for section in sections:
                c = totals[section, i]
                c["words"] += count
                if args.suggestions or args.prefixes:
                    if typed not in gold:
                        if args.suggestions:
                            c["typos"] += count
                        found = not gold.isdisjoint(answer.split("|"))
                        was_found = not gold.isdisjoint(original.split("|"))
                        c["first"] += count * (answer.split("|")[0] in gold)
                        c["either"] += count * found
                        c["lost"] += count * (was_found and not found)
                    continue
                # Counterfactual for unresolved single substitutions. Count
                # the downside on valid inputs as well as existing typos.
                if highlights[i] and answer == typed:
                    shown = highlights[i][key][0]
                    if (shown != "_" and len(shown) == len(typed)
                            and sum(a != b for a, b in zip(typed, shown)) == 1):
                        c["substitution would fix"] += count * (typed not in gold and shown in gold)
                        c["substitution would spoil valid"] += count * (typed in gold and shown not in gold)
                        c["substitution would misfix"] += count * (typed not in gold and shown not in gold)
                if typed in gold:
                    c["false"] += count * (answer not in gold)
                    c["new false"] += count * (answer not in gold and original in gold)
                else:
                    c["typos"] += count
                    c["fixed"] += count * (answer in gold)
                    if args.audit_highlights and original == typed and highlights[0][key][0] in gold:
                        c["baseline missed"] += count
                        c["misses recovered"] += count * (answer in gold)
                        c["misses changed incorrectly"] += count * (answer not in gold and answer != typed)
                    if highlights[i]:
                        shown, center = highlights[i][key]
                        c["right center"] += count * (center in gold)
                        c["right center left literal"] += count * (center in gold and answer == typed)
                        c["right center wrong edit"] += count * (center in gold and answer not in gold and answer != typed)
                        c["right highlight"] += count * (shown in gold)
                        c["right highlight left literal"] += count * (shown in gold and answer == typed)
                        c["right highlight wrong edit"] += count * (shown in gold and answer not in gold and answer != typed)
                    c["lost fixes"] += count * (original in gold and answer not in gold)
                    c["misfix"] += count * (answer not in gold and answer != typed)
                    c["new misfix"] += count * (answer not in gold and answer not in (typed, original))
for key, stats in sorted(totals.items()):
    print(*key, dict(stats))
if args.prefixes:
    assert totals["all", 0]["words"] == 4459062
elif args.five_only:
    assert (len(queries), totals["all", 0]["words"], totals["all", 0]["typos"]) == (5871, 127970, 3346)
elif args.contextual:
    assert (len(queries), totals["all", 0]["words"], totals["all", 0]["typos"]) == (18607, 273538, 12899)
elif args.openings:
    assert (totals["all", 0]["words"], totals["all", 0]["typos"]) == (143425, 4352)
else:
    assert (totals["all", 0]["words"], totals["all", 0]["typos"]) == (1505530, 39643)
