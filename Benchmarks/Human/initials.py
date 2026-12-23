"""Keep the cue and intent fixed before generating each imperfect swipe."""
import argparse
from pathlib import Path
import re
from contrast import swipe

# Each cue is also replayed with an ordinary word, then a nearby gesture.
# The nearby control is adversarial and may make an unnatural phrase.
cases = [
    ("generative", "ai", "models", "so"),
    ("responsible", "ai", "for", "all"),
    ("train an", "llm", "agent", "in"),
    ("local", "llm", "news", "ok"),
    ("hosted", "llm", "by", "on"),
    ("open an", "api", "account", "ask"),
    ("rest", "api", "of", "ago"),
    ("public", "api", "school", "all"),
    ("the codex", "cli", "app", "can"),
    ("install the", "sdk", "update", "set"),
    ("an", "mcp", "hour", "map"),
    ("configure", "mcp", "this", "now"),
    ("merge the", "pr", "changes", "or"),
    ("review my", "pr", "code", "per"),
    ("open a", "pr", "file", "person"),
    ("new", "gpu", "phone", "hi"),
    ("dedicated", "gpu", "to", "go"),
    ("on the", "cpu", "way", "you"),
    ("redesign the", "ui", "page", "hi"),
    ("improve the", "ux", "app", "us"),
    ("a", "qr", "lot", "we"),
    ("scan the", "qr", "room", "are"),
    ("copy the", "url", "link", "you"),
    ("paste the", "url", "text", "irl"),
    ("as a", "pdf", "friend", "off"),
    ("export to", "pdf", "my", "of"),
    ("a", "vpn", "bit", "can"),
    ("connect to", "vpn", "the", "can"),
    ("write a", "sql", "book", "all"),
    ("run the", "sql", "tests", "ask"),
    ("valid", "json", "for", "join"),
    ("parse the", "json", "file", "soon"),
    ("your", "ide", "name", "ice"),
    ("open your", "ide", "eyes", "idea"),
    ("on", "ios", "my", "is"),
    ("for", "ios", "the", "its"),
    ("the", "api", "first", "app"),
    ("local", "ai", "time", "do"),
    ("a new", "ui", "job", "up"),
    ("using", "ai", "the", "at"),
]


# Phrases for dictionary additions and ordinary words with nearby spellings.
current = [
    ("try", "worldschooling", "learning"),
    ("my", "runcation", "vacation"),
    ("stop", "chatfishing", "chatting"),
    ("about", "dogfishing", "fishing"),
    ("outside", "dusking", "during"),
    ("the", "slopper", "supper"),
    ("a", "slopper", "slipper"),
    ("try", "sideloading", "loading"),
    ("a", "quantized", "quantity"),
    ("some", "bragawatts", "watts"),
    ("try", "choremancing", "dancing"),
    ("the", "searchless", "search"),
    ("more", "sycophantic", "support"),
    ("install", "vllm", "vpn"),
    ("watch", "duanju", "dune"),
    ("his", "labubus", "labels"),
]


def recorded(path):
    source = (Path(__file__).resolve().parents[2]/"Engine/Predictor.swift").read_text()
    cues = set()
    for name in ("acronymCues", "weakCues"):
        table = source.split("static let "+name+":")[1].split("\n    ]")[0]
        cues.update(re.findall(r'"([a-z ]+)":\[', table))
    for line in path.open():
        row = line.rstrip("\n").split("\t")
        if row[5] == "gesture" and row[1] and (row[1] in cues or row[1].split()[-1] in cues):
            print(line, end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--personal", action="store_true")
    parser.add_argument("--recorded", type=Path)
    parser.add_argument("--current", action="store_true")
    args = parser.parse_args()
    if args.recorded:
        return recorded(args.recorded)
    if args.current:
        for i, (cue, term, control) in enumerate(current):
            for j, word in enumerate((term, control)):
                for trial in range(40):
                    duration, xy = swipe(word, 1203557 + 1000*i + j*100 + trial)
                    n = len(xy.split())//2
                    ts = " ".join(str(duration*k/(n-1)) for k in range(n))
                    print(word, cue, duration, xy, ts, "ordinary" if j else "recent", sep="\t")
        return
    for i, (cue, term, everyday, nearby) in enumerate(cases):
        prefix = "testing my" if args.personal else cue
        if args.personal:
            for _ in range(4):
                print("learn", i, prefix+" "+term, sep="\t")
        for j, (kind, word) in enumerate([("term", term), ("everyday", everyday),
                                         ("nearby", nearby), ("uncued", term)]):
            for trial in range(50):
                seed = (725912 if args.check else 301938) + 1000*i + (j % 3)*100 + trial
                duration, xy = swipe(word, seed)
                n = len(xy.split())//2
                ts = " ".join(str(duration*k/(n-1)) for k in range(n))
                print(word, "" if kind == "uncued" else prefix, duration, xy, ts, kind, sep="\t")


if __name__ == "__main__":
    main()
