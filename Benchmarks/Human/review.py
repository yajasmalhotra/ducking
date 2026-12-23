"""Hold neighboring words fixed when testing an uncertain earlier swipe."""
import argparse
from pathlib import Path


def windows(capture, simulated=None):
    rows = [row.split("\t") for row in capture.read_text().splitlines()]
    prompts = simulated.read_text().splitlines() if simulated else None
    if prompts is not None:
        assert len(rows) == len(prompts)
    for i, (target, prefix, choices) in enumerate(rows):
        if "," not in choices:
            continue
        if prompts is not None:
            f = prompts[i].split("\t")
            assert f[:2] == [target, prefix]
            following = f[6].split()
        else:
            # Keep adjacent rows only when the prompt prefix verifies
            # their order. A boundary or missing word breaks the chain.
            tail = (prefix.split()+[target])[-2:]
            following = []
            for word, before, _ in rows[i+1:i+3]:
                if tail != before.split():
                    break
                following.append(word)
                tail = [tail[-1], word]
        if following:
            yield target, prefix, choices, " ".join(following)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("--simulated", type=Path)
    args = parser.parse_args()
    for row in windows(args.capture, args.simulated):
        print(*row, sep="\t")
