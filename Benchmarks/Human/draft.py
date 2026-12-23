"""Try a corrected name again, then probe similar familiar words."""
import argparse
from collections import defaultdict
from pathlib import Path
from random import Random

from contrast import swipe
from sequence import gesture

# Include unrelated product-like names, clipped compounds and close spellings.
groups = [
    ("reveelo", "reveal", "really"), ("ducktape", "duct", "duck"),
    ("storbloom", "store", "storm"), ("bytebake", "byte", "bake"),
    ("taskforge", "task", "taskforce"), ("patchpilot", "patch", "pocket"),
    ("orbitlane", "orbit", "online"), ("voxloom", "volume", "zoom"),
    ("papertrailers", "paper", "trailers"), ("grovemind", "government", "grove"),
    ("sprintdock", "sprint", "spring"), ("quillframe", "quiet", "frame"),
    ("devgarden", "developer", "garden"), ("shipyarder", "shipyard", "shipped"),
    ("branchly", "branch", "branches"), ("mergely", "merely", "merge"),
    ("morninly", "morning", "money"), ("turnly", "turn", "turns"),
    ("swipely", "swipe", "swipes"), ("calendro", "calendar", "calendars"),
    ("notebox", "notebook", "notes"), ("pipeliney", "pipeline", "pipelines"),
    ("deployly", "deploy", "deployed"), ("clippycat", "clipboard", "clips"),
    ("minivault", "minimum", "minimal"), ("cloudsy", "clouds", "cloudy"),
    ("threadkit", "thread", "threads"), ("pixelmill", "pixel", "pixels"),
    ("forestly", "forest", "firstly"), ("floravo", "flora", "flower"),
    ("vibeloop", "vibe", "vibes"), ("promptpad", "prompt", "prompts"),
]


def generate(seed):
    for i, (name, near, other) in enumerate(groups):
        for j in range(12):
            for k, (word, kind) in enumerate([(name, "correct"), (name, "repeat"), (name, "repeat"),
                                               (near, "similar"), (other, "similar"),
                                               ("hi", "short"), ("in", "short"), ("on", "short")]):
                n = seed + i*10000 + j*100 + k
                if (k+j) % 2:
                    duration, xy, times = gesture(word, Random(n), (j+k) % 4 == 1)
                else:
                    duration, xy = swipe(word, n)
                    count = len(xy.split())//2
                    times = " ".join(f"{m*duration/(count-1):.6f}" for m in range(count))
                yield word, "", duration, xy, times, "gesture", kind


def recorded(path):
    # One example per spelling. Later attempts may be by different people.
    rows = defaultdict(list)
    with open(path) as stream:
        for line in stream:
            row = line.rstrip("\n").split("\t")[:6]
            if len(row) != 6:
                raise ValueError("Expected six columns including timestamps and gesture type")
            word = row[0]
            if row[5] == "gesture" and word.isalpha() and 5 <= len(word) <= 24:
                rows[word].append(row)
    for group in rows.values():
        if len(group) < 2:
            continue
        yield *group[0], "correct"
        for row in group[1:]:
            yield *row, "repeat"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=875193)
    parser.add_argument("--recorded", type=Path)
    args = parser.parse_args()
    for row in recorded(args.recorded) if args.recorded else generate(args.seed):
        print(*row, sep="\t")
