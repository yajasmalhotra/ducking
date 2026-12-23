"""Reproduce the embedded swipe geometry model on macOS. Requires NumPy and Xcode."""
import os
import pathlib
import random
import re
import subprocess
import sys
import tempfile

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]


def simulate():
    # Withhold the benchmark vocabulary, even when it occurs in ordinary text.
    exclude = set(re.findall(r"[a-z']+", " ".join(
        path.read_text() for path in (ROOT / "Benchmarks").glob("*.swift")).lower()))
    words = [w for w in (ROOT / "Engine/recognized.txt").read_text().splitlines()
             if w.isalpha() and 3 <= len(w) <= 12 and w not in exclude][:10500]
    words = words + words[:5500] * 2 + words[:1100] * 3
    random.Random(27).shuffle(words)
    with tempfile.TemporaryDirectory() as tmp:
        binary = pathlib.Path(tmp) / "traces"
        subprocess.run(["swiftc", "-O", "-D", "DUCKING_TRAINING",
                        *sorted((ROOT / "Engine").glob("*.swift")), "Training/Traces.swift",
                        "-o", binary], check=True, cwd=ROOT,
                       env={**os.environ, "MACOSX_DEPLOYMENT_TARGET": "26.0"})
        return subprocess.check_output([binary], cwd=ROOT, input=("\n".join(words) + "\n").encode())


def train(data):
    # One positive and three hard negatives from the real candidate search.
    raw = np.frombuffer(data, dtype=np.float32).reshape(-1, 4, 20).astype(np.float64)
    rng = np.random.default_rng(97)
    mean = raw.mean(axis=(0, 1))
    scale = raw.std(axis=(0, 1))
    inputs = (raw - mean) / scale
    weights = rng.normal(0, 0.23, size=(20, 12))
    bias = np.zeros(12)
    output = rng.normal(0, 0.23, size=12)
    params = [weights, bias, output]
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]
    step = 0
    for epoch in range(60):
        order = rng.permutation(len(inputs))
        for start in range(0, len(order), 256):
            step += 1
            batch = inputs[order[start:start+256]].reshape(-1, 20)
            hidden = np.maximum(0, batch @ weights + bias)
            logits = (hidden @ output).reshape(-1, 4)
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
    print(f"Trained on {len(raw)} gestures with 3 alternatives each", file=sys.stderr)
    return np.column_stack((weights.T, bias, output))


if __name__ == "__main__":
    data = pathlib.Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else simulate()
    for row in train(data):
        print("        [" + ",".join(f"{n:.7g}" for n in row) + "],")
