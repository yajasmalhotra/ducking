# Public QWERTY replay

Run from the Ducking repository root on macOS with Xcode. The [public FUTO swipe-1 dataset](https://huggingface.co/datasets/futo-org/swipe.futo.org) is [MIT licensed](../../Training/FUTO-LICENSE.txt). The commands below keep raw data and feature matrices outside the checkout. The keyboard never downloads them.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
d=$(mktemp -d)
root=https://huggingface.co/datasets/futo-org/swipe.futo.org/resolve/d71bf5fd7f45b3e7c2ed2d76a21b0dbd3b4ba566
swiftc -O Engine/*.swift Benchmarks/Human/Replay.swift -o "$d/replay"
for split in dev test; do
    curl -fsSL "$root/$split.jsonl" -o "$d/$split.jsonl" || exit 1
    python3 Benchmarks/Human/prepare.py < "$d/$split.jsonl" > "$d/$split.tsv" || exit 1
done
"$d/replay" --errors < "$d/dev.tsv"
"$d/replay" < "$d/test.tsv"
```

Use dev to diagnose mistakes. Reserve test for evaluating a frozen model. To compare earlier code, extract its Engine folder with `git archive 9e14821 Engine | tar -x -C "$d"` and compile the current replay file against `"$d"/Engine/*.swift`. Run that binary from inside `"$d"` to use its vocabulary. Add `--no-context` to withhold the prompt prefix. Compile with `-D DUCKING_SKIP_NEURAL` to disable the network.

The converter keeps lowercased English words with at least two letters, including internal apostrophes. It strips surrounding punctuation, discards empty or nonfinite paths, and maps normalized QWERTY positions into ten columns and three rows. It discards IDs and absolute timestamps. It uses no quality score or target distance cutoff. At most two preceding prompt words are supplied when the index agrees and the sentence is unflagged. No following text enters the decoder.

Each row starts with a fresh word boundary and no personal history. The test scores exact spelling ignoring case, includes unknown words and counts Balanced rejections as misses. Known means the tap dictionary recognizes the target, even if the swipe filter excludes it. This measures gesture acceptance and decoding on prompted prose. It cannot measure tap confusion, errors carried forward between swipes, iOS event delivery, or conversational accuracy. The separate phrase replay covers some of those cases.

## Regenerate the weights

Use the same shell, Python 3 with NumPy and the same dataset revision. Sample five 48 MiB ranges across the **training** file. Discard the first and last record of every block so partial lines cannot reach the converter.

```sh
for start in 0 1000000000 2000000000 3000000000 4000000000; do
    curl -fsSL --range "$start-$((start+50331647))" --max-filesize 50331648 \
        "$root/train.jsonl" -o "$d/train-$start" || exit 1
    test "$(wc -c < "$d/train-$start")" -eq 50331648 || exit 1
done
for f in "$d"/train-*; do sed '1d;$d' "$f"; done | \
    python3 Benchmarks/Human/prepare.py > "$d/train.tsv"
VECLIB_MAXIMUM_THREADS=1 python3 Training/train.py --public "$d/train.tsv" > "$d/weights"
```

The trainer mixes simulated and public gestures. Only the simulated targets exclude benchmark tokens. Common words can occur across public splits. For each retained example the network ranks the intended shape against three high-scoring rivals. It sees no word IDs, context, user data or device identifiers. Copy the twelve rows into `GestureRanker.weights` and rerun both suites after changes. Scores depend on which candidates the decoder admits. Confirm calibration on the development set before evaluating the held-out split.
