"""Reproduce the embedded swipe geometry model on macOS. Requires NumPy and Xcode."""
import argparse
import os
import pathlib
import random
import re
import subprocess
import sys
import tempfile

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]


def shape(joint):
    return (48, 16) if joint else (34, 12)


def vocabulary():
    # Withhold benchmark vocabulary from the generated examples.
    exclude = set(re.findall(r"[a-z']+", " ".join(
        path.read_text() for path in (ROOT / "Benchmarks").glob("*.swift")).lower()))
    words = [w for w in (ROOT / "Engine/recognized.txt").read_text().splitlines()
             if w.isalpha() and 3 <= len(w) <= 12 and w not in exclude][:10500]
    words = words + words[:5500] * 2 + words[:1100] * 3
    random.Random(27).shuffle(words)
    return words


def conversational():
    # Balance common short gestures against formal prose. Use the whole
    # texting list and conversation vocabulary, without replaying test paths.
    engine = ROOT / "Engine"
    source = (engine / "Predictor.swift").read_text()
    slang = source.split('static let shorthand:', 1)[1].split('"""')[1].split()
    everyday = source.split('static let everyday = Set("""', 1)[1].split('"""')[0].split()
    ranked = [w for w in (engine / "recognized.txt").read_text().splitlines() if not w.startswith("#")]
    pool = [w for w in ranked[:300] if len(w) == 2] * 60
    pool += [w for w in slang + everyday if len(w) == 2] * 40
    pool += [w for w in slang + everyday if 3 <= len(w) <= 6] * 9
    pool += [w for w in ranked[:1000] if 3 <= len(w) <= 5] * 5
    random.Random(456).shuffle(pool)
    return pool


def simulate(public=None, joint=False):
    row_bytes = 4 * shape(joint)[0] * np.dtype(np.float32).itemsize
    words = vocabulary()
    with tempfile.TemporaryDirectory() as tmp:
        binary = pathlib.Path(tmp) / "traces"
        subprocess.run(["swiftc", "-O", "-D", "DUCKING_TRAIN_JOINT" if joint else "DUCKING_TRAINING",
                        *sorted((ROOT / "Engine").glob("*.swift")), "Training/Traces.swift",
                        "-o", binary], check=True, cwd=ROOT,
                       env={**os.environ, "MACOSX_DEPLOYMENT_TARGET": "26.0"})
        data = subprocess.check_output([binary], cwd=ROOT, input=("\n".join(words) + "\n").encode())
        print(f"Generated examples {len(data)//row_bytes}", file=sys.stderr)
        if joint:
            messages = subprocess.check_output([binary], cwd=ROOT, input=("\n".join(conversational()) + "\n").encode())
            print(f"Conversation examples {len(messages)//row_bytes}", file=sys.stderr)
            data += messages
        if public:
            with public.open("rb") as traces:
                real = subprocess.check_output([binary], cwd=ROOT, stdin=traces)
            print(f"Public examples {len(real)//row_bytes}", file=sys.stderr)
            data += real
        return data


def train(data, joint=False, dimensions=None, choices=4):
    features, units = dimensions or shape(joint)
    # Each training group starts with its correct choice.
    raw = np.frombuffer(data, dtype=np.float32).reshape(-1, choices, features).astype(np.float64)
    rng = np.random.default_rng(97)
    mean = raw.mean(axis=(0, 1))
    scale = raw.std(axis=(0, 1))
    scale[scale == 0] = 1
    inputs = (raw - mean) / scale
    weights = rng.normal(0, 0.23, size=(features, units))
    bias = np.zeros(units)
    output = rng.normal(0, 0.23, size=units)
    params = [weights, bias, output]
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]
    step = 0
    for epoch in range(60):
        order = rng.permutation(len(inputs))
        for start in range(0, len(order), 256):
            step += 1
            batch = inputs[order[start:start+256]].reshape(-1, features)
            hidden = np.maximum(0, batch @ weights + bias)
            logits = (hidden @ output).reshape(-1, choices)
            prob = np.exp(logits - logits.max(axis=1, keepdims=True))
            prob /= prob.sum(axis=1, keepdims=True)
            prob[:, 0] -= 1
            delta = prob.ravel() / len(prob)
            back = delta[:, None] * output * (hidden > 0)
            gradients = [batch.T @ back, back.sum(axis=0), hidden.T @ delta]
            for j, (p, grad) in enumerate(zip(params, gradients)):
                grad += 0.0002 * p
                m[j] = 0.9 * m[j] + 0.1 * grad
                v[j] = 0.999 * v[j] + 0.001 * grad**2
                rate = 0.005 if epoch < 45 else 0.001
                p -= rate * (m[j] / (1-0.9**step)) / (np.sqrt(v[j] / (1-0.999**step)) + 1e-8)
    # Fold normalization into the first layer. Store one neuron per row.
    weights /= scale[:, None]
    bias -= mean @ weights
    print(f"Trained on {len(raw)} groups of {choices} candidates", file=sys.stderr)
    return np.column_stack((weights.T, bias, output))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("cache", nargs="?", type=pathlib.Path, help="reuse a saved feature matrix")
    source.add_argument("--public", type=pathlib.Path, help="prepared training split TSV")
    parser.add_argument("--save", type=pathlib.Path, help="save a feature matrix outside the repo")
    parser.add_argument("--joint", action="store_true", help="learn the joint language and trajectory model")
    args = parser.parse_args()
    data = args.cache.read_bytes() if args.cache else simulate(args.public, args.joint)
    if args.save:
        args.save.write_bytes(data)
    for row in train(data, args.joint):
        print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
