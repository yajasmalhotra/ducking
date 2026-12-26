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

Use dev to diagnose mistakes. Reserve test for evaluating a frozen model. To compare earlier code, extract its Engine folder with `git archive 9e14821 Engine | tar -x -C "$d"` and compile the current replay file against `"$d"/Engine/*.swift`. Run that binary from inside `"$d"` to use its vocabulary. Add `--no-context` to withhold the prompt prefix. Compile with `-D DUCKING_SKIP_NEURAL` to disable neural scoring. Use `-D DUCKING_SKIP_JOINT` to isolate the contribution of the joint ranker. Use `-D DUCKING_SKIP_LANGUAGE` for just the word-context network or `-D DUCKING_SKIP_LEXICON` for the extra ranks and vocabulary.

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

## Joint gesture and word ranking

Use the same prepared training data as above and the vocabulary and word model from the checkout. The language features include the word's frequency, spoken rank, preceding-word pair count, conversational hints, context lift and word prior. Eight additional measurements cover repeat count, approximate time spent on a repeated letter, ordered landmark errors, motion near each endpoint and excess path length. They supplement the original 34 geometry features.

```sh
VECLIB_MAXIMUM_THREADS=1 python3 Training/train.py --joint --public "$d/train.tsv" > "$d/joint"
```

The 16 output rows go into `JointRanker.weights`. Build 16 used 38,151 volunteer examples, 20,712 generated general examples and 7,324 generated conversation examples. Each included three competing spellings. The extra conversation set covers short words and informal terms from the dictionary. Its words may also occur in the benchmarks. It does not contain the test gestures or the evaluation prompts. No local user history is involved.

To compare synthetic near misses with different thumb biases, sample rates, rounding, drift and lift errors, run the following after compiling Replay.swift. These are development checks. Each group uses 40 simulated gestures per phrase with the prefix supplied. Treat spelling differences such as “yall” and “y'all” as misses.

```sh
for group in close messages specific; do
    python3 Benchmarks/Human/contrast.py "$group" | "$d/replay" --errors
done
```

## Tap and swipe intent

Use the downloaded public split files and the shell setup above. The optional `--intent` mode keeps elapsed sample times and one-letter “a” and “I” prompts. The replay applies the same one-point movement filter as the iOS keyboard at a 44 × 56 point key pitch. It always keeps the first and final events. Earlier gesture benchmarks use all supplied samples, so compare only within this replay. No source identifiers or absolute timestamps are exported.

```sh
mkdir -p "$d/baseline"
git archive 5fb7b52 Engine | tar -x -C "$d/baseline"
swiftc -O -D LEGACY_MOTION "$d"/baseline/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/old"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/new"
for split in dev test; do
    python3 Benchmarks/Human/prepare.py --intent < "$d/$split.jsonl" > "$d/$split-motion.tsv"
done
for split in dev check; do
    python3 Benchmarks/Human/intent.py "$split" > "$d/$split-simulated.tsv"
done
for set in dev-simulated check-simulated dev-motion test-motion; do
    for decoder in old new; do
        echo "$set $decoder"
        "$d/$decoder" < "$d/$set.tsv"
    done
done
```

Use `--rows` on the binary for individual decisions. For each deliberate swipe the target must be the first prediction, including rejected gestures in the denominator. For taps the metric only checks that no swipe fired. A one-letter prompt is an imperfect proxy for tapping. The recorded corpus has no two-thumb overlap labels. The simulated overlap case supplies the rollover flag to the recognizer. The separate thumb-order tests in Tests/main.swift cover event sequencing.

The synthetic generator draws 100 paths for each of 20 short words, plus 1,000 taps in each of six stress conditions. Slips concentrate motion in the final three samples. Releases spread it over the final 8–60 ms. Other controls simulate steady drift, rocking back onto a key, overlapping thumbs and sliding within an unfinished typed word. These are deliberately difficult movements and do not estimate the frequency of mistakes in everyday typing.

The `turn` set adds 100 trials each of ten short words. It contracts the entire gesture around the midpoint of the first and last samples by a random factor from 0.70 to 1.0. The `phrase` set adds 40 trials each of twelve short phrases, supplying the prefix. These are targeted challenges. They include words used in the implementation and should not be interpreted as general-language performance.

To compare Build 22 against Build 21 and isolate the decision to start a swipe, use the same generated files and the current Intent.swift runner. Build 21 has the movement tracker, so omit `LEGACY_MOTION`. Both versions use the same model resources on disk.

```sh
mkdir -p "$d/v21"
git archive db2c7a3 Engine | tar -x -C "$d/v21"
swiftc -O "$d"/v21/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/v21-replay"
cp Engine/Personal.swift "$d/v21/Engine/Personal.swift"
swiftc -O "$d"/v21/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/motion"
for decoder in v21-replay motion new; do
    "$d/$decoder" < "$d/check-simulated.tsv"
done
```

### Independent iOS text field

Use a disposable copy of a configured 440 × 956 point iPhone simulator in portrait with the software keyboard visible and Ducking selected. Install the app and extension first. Keep Balanced sensitivity and clear any personal learning on the test copy. The test opens a separate SwiftUI app with its own bundle ID and no access to Ducking’s model. It uses real key coordinates and timed drags. Check that the test ran without skips.

```sh
xcodebuild test -project Tests/Host/KeyboardHost.xcodeproj -scheme KeyboardUITests \
    -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO
```

## Two-letter swipes

Compile the short replay from the repository root. Both words in each pair get the same 100 motor seeds for each prefix, including unlikely combinations. This separates changes in how the decoder handles movement from differences in which swipes it saw. Development and check use different seeds and different nonempty prefixes. The typing history, where used, stays fixed across all rows. A rejected gesture is a miss.

```sh
swiftc -O Engine/*.swift Benchmarks/Human/Short.swift -o "$d/short"
for split in dev check; do
    python3 Benchmarks/Human/short.py "$split" > "$d/$split-short.tsv"
    "$d/short" < "$d/$split-short.tsv" > "$d/$split-fresh"
    "$d/short" "yeah ig" "what if" "sure ig" "even if" "works ig" "i wonder if" \
        < "$d/$split-short.tsv" > "$d/$split-habits"
    for profile in fresh habits; do
        awk -F '\t' '{split($3,g," "); n++; first+=($1==g[1]); top+=($1==g[1] || $1==g[2] || $1==g[3])}
            END {print FILENAME,n,first,top}' "$d/$split-$profile"
    done
done
```

Each output row contains the intended word, prefix and actual suggestions. An underscore marks no suggestions. Compare Build 19 by compiling the same runner with the Engine from commit `2c41342` and running it from that checkout. These are generated challenges, separate from the recorded FUTO gestures.

### Train the direct swipe model

Use the prepared public training rows and the CC0 `english.txt` from the word-context instructions. The synthetic training generator uses its own movement and noise model, including shared bias, different release times, bowing, acceleration and braking. Its vocabulary overlaps the evaluation words. It uses neither evaluation gestures nor personal history. Use the same public subset and order to reproduce the weights.

```sh
export VECLIB_MAXIMUM_THREADS=1
swiftc -O -D DUCKING_TRAIN_DIRECT Engine/*.swift Training/Traces.swift -o "$d/direct"
awk -F '\t' 'length($1)<=5' "$d/train.tsv" | "$d/direct" > "$d/public-direct.bin"
python3 Training/direct.py --prompts "$d/english.txt" | "$d/direct" > "$d/generated-direct.bin"
python3 Training/direct.py "$d/public-direct.bin" "$d/generated-direct.bin" > "$d/direct.weights"
```

The extractor runs the existing rankers, then keeps close contests with a two-letter option in the first three and the target among the first four. Build 20 used 4,933 recorded and 13,726 generated examples. Each has one intended word and three competing readings. Paste the twelve rows into `DirectRanker.weights`. Each row has 26 inputs, a bias and an output weight. Use `-D DUCKING_SKIP_DIRECT` to disable just this neural pass. The separate boundary rule still runs.

## Endpoint ranking

Use `train.tsv` from the public training instructions and the CC0 `english.txt` prepared below. Use the checkout's word lists and earlier models. The feature extractor ranks the candidates with the endpoint model disabled. It includes close calls where the correct spelling is in the first four, before personal preferences or repeated-letter adjustments. Each group has one target and three competing candidates. The training target is never passed into the predictor.

```sh
export VECLIB_MAXIMUM_THREADS=1
swiftc -O -D DUCKING_TRAIN_LIFT Engine/*.swift Training/Traces.swift -o "$d/lift"
python3 Training/lift.py --prompts "$d/english.txt" > "$d/prompts.tsv"
"$d/lift" < "$d/train.tsv" > "$d/public.bin"
"$d/lift" < "$d/prompts.tsv" > "$d/generated.bin"
python3 Training/lift.py "$d/public.bin" "$d/generated.bin" > "$d/lift.weights"
```

Build 19 used 19,765 public training gestures and 20,322 synthetic ones. The synthetic prompts mix CC0 sentences with general and texting vocabulary. Copy the 20 rows into `LiftRanker.weights`. The 64 inputs include the existing 48 joint features, the candidate's score gap, presence of preceding context, sample count and shorthand membership. At each endpoint the model sees average distance, closest approach, fraction of samples within 0.48 key widths, perpendicular offset, travel along the segment and segment length. All measurements use the same six time offsets per endpoint at training and inference. Fit and evaluate on the same checkout because the generated targets depend on the vocabulary and benchmark exclusions. Use `-D DUCKING_SKIP_LIFT` for a replay without the endpoint network. This keeps the repeated-letter rules.

The extra `pairs` and `spelling` groups use the same contrast generator with different seeds. Each group has 40 prespecified targets with 40 variants apiece. Both are development checks, including prompts that influenced the contextual rules.

```sh
for group in pairs spelling; do
    python3 Benchmarks/Human/contrast.py "$group" | "$d/replay" --errors
done
```

## Replay a single correction

Run after preparing the TSVs above. The two binaries use their own dictionaries. Use the same line order for both because the perturbation depends on row number.

```sh
mkdir -p "$d/build16"
git archive 04e6c91 Engine | tar -x -C "$d/build16"
swiftc -O -D DUCKING_BASELINE "$d"/build16/Engine/*.swift Benchmarks/Human/Learn.swift -o "$d/before"
swiftc -O Engine/*.swift Benchmarks/Human/Learn.swift -o "$d/after"
for group in close messages specific; do
    python3 Benchmarks/Human/contrast.py "$group"
done > "$d/contrast.tsv"
(cd "$d/build16" && "$d/before" --consecutive < "$d/contrast.tsv" && "$d/before" < "$d/test.tsv")
"$d/after" --consecutive < "$d/contrast.tsv"
"$d/after" < "$d/test.tsv"
```

Learn.swift simulates choosing a different suggestion once, starting with empty memory for each case. It includes only accepted swipes where the target appears below the top choice and uses a different key sequence. The prompt prefix stands in for verified context. The near replay shifts points smoothly by up to 0.095 key widths and 0.085 rows. Controls check the original winner on a clean path, on a path with up to 0.21 key widths and 0.15 rows of drift, and on the original path with a different prefix. Only controls initially returning that winner count. For the synthetic sets, `--consecutive` also evaluates the next independently generated accepted swipe with the same target and prefix. These tests do not measure natural correction behavior or adaptation over weeks.

## Next-word replay

Use the TSVs prepared above. The first two fields are the target and its preceding prompt words. The model sees only the latter. The benchmark skips empty prefixes, times one prediction per distinct prefix, and scores the first three raw choices on every row, including repeated prefixes. It excludes capitalization, personal completions, emoji and multiword overrides. The small conversation and current vocabulary files are development checks that overlap handwritten phrases.

```sh
swiftc -O Engine/*.swift Benchmarks/Human/Next.swift -o "$d/next"
"$d/next" --show < Benchmarks/Human/Conversation.tsv
"$d/next" --show < Benchmarks/Human/Current.tsv
"$d/next" < "$d/test.tsv"
mkdir "$d/old"
git archive ce9c057 Engine | tar -x -C "$d/old"
swiftc -O -D DUCKING_BASELINE "$d"/old/Engine/*.swift Benchmarks/Human/Next.swift -o "$d/base"
(cd "$d/old" && "$d/base" < "$d/test.tsv")
```

## Repeated phrase replay

Use the English CC0 text prepared below. Keep the file order. This simulates someone tapping each recognizable word and pressing Space. It includes short sequences from within sentences. The first 14,000 fragments were used for development. The second run starts with an empty profile. The underlying language network trained on the same source, so use this comparison to measure the incremental effect of the local counts only.

```sh
python3 - "$d" <<'FRAGMENTS'
import re, sys
from pathlib import Path
d = Path(sys.argv[1])
text = (d / "english.txt").read_text()
samples = [s.strip() for s in re.split("[^a-z' ]+", text.lower().replace("’", "'")) if len(s.split()) > 1]
for name, rows in (("dev", samples[:14000]), ("eval", samples[14000:])):
    (d / ("habits-" + name)).write_text("\n".join(rows) + "\n")
FRAGMENTS
swiftc -O Engine/*.swift Benchmarks/Human/Habits.swift -o "$d/habits"
"$d/habits" < "$d/habits-dev"
"$d/habits" < "$d/habits-eval"
```

The replay scores the next word before learning it. Unknown words, tokens over 24 letters and contractions break the learned context. We compare raw word suggestions with the same three slots after promotion. A two-word alternative consumes a slot and is counted separately. Manual phrase completions, capitalization, error correction, emoji, and keyboard rendering are excluded. Timings cover the extra lookup at a word boundary. The one-time dictionary scan is timed separately.

## Learning from two-word repairs and contrasting swipes

Use the same Mac setup as above. The phrase replay enters the prefix with ordinary taps and submits two independent simulated swipes through Typing. For each of “we”, “they” and “you”, it accepts up to three matching meal corrections in 20 attempts, then attempts 16 “are” phrases. Afterward it measures 60 fresh meal and 60 control phrases per prefix. The next-word model can continue confirming the original reading. The two output groups report the case ID, prefix, target, continuation, role, repairs accepted so far, correct first swipe, correct entire phrase, and matching repair available. No repairs are accepted during measurement. Use both seeds because some users may never produce two distinguishable groups.

~~~sh
swiftc -O Engine/*.swift Shared/Typing.swift Benchmarks/Human/TurnPhrases.swift -o "$d/phrases"
swiftc -O Engine/*.swift Benchmarks/Human/Adaptation.swift -o "$d/adapt"
for split in dev check; do
    python3 Benchmarks/Human/adaptation.py --phrases --"$split" > "$d/$split-phrases.tsv"
    "$d/phrases" < "$d/$split-phrases.tsv" > "$d/$split-phrases.out"
    for mode in plain confirm; do
        python3 Benchmarks/Human/adaptation.py --"$split" --"$mode" > "$d/$split-$mode.tsv"
        "$d/adapt" < "$d/$split-$mode.tsv" > "$d/$split-$mode.out"
    done
done
~~~

The engine replay tests 38 pairs independently. It corrects at most three mistakes where the intended word is available, optionally confirms up to 16 correct controls, then freezes learning. Each output line contains group ID, prefix, target, role, lessons, unaided first guess and personalized guess. Use the last two columns to count gains and losses independently. These tests cover the decoder and balanced gesture gate without the full UI event path.

For the public interference check, prepend the same 20 generated “we ate” training attempts to every “are” gesture in the public test split, supplying “we” as context. Reserve the first 16 for confirmation. This is a stress test that mixes artificial corrections with different writers' strokes, so it cannot estimate adaptation for a single person.

~~~sh
head -20 "$d/dev-plain.tsv" > "$d/opposite.tsv"
awk -F '\t' 'BEGIN{OFS="\t"} $1=="are" {n++; print 0,"we","are",(n<=16?"confirm":"control"),$3,$4}' "$d/test.tsv" >> "$d/opposite.tsv"
"$d/adapt" < "$d/opposite.tsv" > "$d/opposite.out"
~~~

To compare Build 23, extract Engine and Shared from 8cdce24 into a temporary directory. Compile the same two drivers with that code and -D LEGACY_ADAPTATION. This flag skips feeding the older engine confirmations. Run from the directory holding its Engine resources.

## Context on either side of a swipe

The first set tests 12 short prompts with 100 fixed motions apiece. The next two sets supply a left neighbor and decode two consecutive generated gestures. The second gesture sees the first guess even when it was wrong. A recoverable phrase requires the offered first word and the decoded second word to both match. Other offers include cases in which the second word was itself misread. These are engine tests of available edits. They omit user acceptance, the host app and learned preferences.

```sh
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/intent"
swiftc -O Engine/*.swift Benchmarks/Human/Bridge.swift -o "$d/bridge"
python3 Benchmarks/Human/bridge.py --first | "$d/intent"
python3 Benchmarks/Human/bridge.py | "$d/bridge"
python3 Benchmarks/Human/bridge.py --controls | "$d/bridge"
```

For Build 22, extract the Engine directory from `fab758c` into a separate folder. Compile against that Engine with `-D LEGACY_BRIDGE` and run the binaries in the extracted directory so they load the matching vocabulary and model. Use `--rows` on either binary for individual decisions.

## Timing and specific vocabulary

Use the prepared public training rows, the CC0 English sentences below and the word lists and earlier networks from this checkout. Run the three feature exports in separate processes to reset the generators. The last one simulates gradual drift, different speeds between letters and curved corners. Training keeps the intended word and three alternatives for each qualifying stroke. The generator can pick the same words as the benchmark. The check split changes gestures, not vocabulary.

```sh
swiftc -O -D DUCKING_TRAIN_TIMING Engine/*.swift Training/Traces.swift -o "$d/timing"
"$d/timing" < "$d/train.tsv" > "$d/public.bin"
python3 Training/timing.py --prompts | "$d/timing" > "$d/generated.bin"
python3 Training/timing.py --curves "$d/english.txt" | "$d/timing" > "$d/curves.bin"
VECLIB_MAXIMUM_THREADS=1 python3 Training/timing.py "$d/public.bin" "$d/generated.bin" "$d/curves.bin" > "$d/timing.weights"
```

The 20 rows in TimingRanker contain 72 input coefficients, a bias and one output weight each. This training run used 26,362 public examples and 7,985 and 14,068 from the two generators. At inference, the keyboard compares the order and spacing of points against straight and rounded templates. Each comparison uses 28 samples and a band of five steps on either side. The keyboard uses no additional sensors or timers.

For a paired comparison, prepare the public motion files under “Tap and swipe intent” above. Build 24 must run from its own directory so it reads the older vocabulary. Use the same Swift runner for all three builds. Pass `--rows` to the executables to get individual predictions. The final column of each generated file identifies the group.

```sh
mkdir -p "$d/build24"
git archive e262a68 Engine | tar -x -C "$d/build24"
swiftc -O "$d"/build24/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/previous"
swiftc -O -D DUCKING_SKIP_TIMING Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/vocabulary"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/current"
python3 Benchmarks/Human/specificity.py > "$d/targets.tsv"
python3 Benchmarks/Human/specificity.py --check > "$d/check.tsv"
for set in targets check dev-motion test-motion; do
    echo "$set"
    (cd "$d/build24" && "$d/previous" < "$d/$set.tsv")
    "$d/vocabulary" < "$d/$set.tsv"
    "$d/current" < "$d/$set.tsv"
done
```

## Interior key visits

Use the same training partition and Python environment as above. The pair generator takes frequent spellings from the first 2,000 ranked entries, collapses repeated letters and compares paths with the same endpoints. Removing an interior key can also collapse a return, as in W → E → R → E. Public gestures and simulated gestures from Training/timing.py use the same feature extraction. The 48,825 training comparisons include repeated motions paired with different alternatives.

```sh
swiftc -O Engine/*.swift Training/Visits.swift -o "$d/visits"
python3 Training/visits.py --prompts "$d/train.tsv" | "$d/visits" > "$d/visits.bin"
VECLIB_MAXIMUM_THREADS=1 python3 Training/visits.py "$d/visits.bin" > "$d/visits.weights"
```

The model sees opposite signs of the same 72 features for the two candidates. The 20 rows of VisitRanker each contain 72 weights, a bias and an output coefficient. Only an interior visit can promote the longer path. The decoder also checks the existing ranking margin, word frequency and prefix. Exact paths, shorthand leaders and personal spellings are protected.

To reproduce from Build 26, use the motion files from “Tap and swipe intent” above. Build 25 uses the same text resources. The first generator uses 42 pairs, including blank and shared prefixes. The second uses ten pairs with individual cues. It emits each identical motion twice, first without a prefix and then with one. Use `--rows` for individual predictions. For development seeds, omit `--check`. The two splits share vocabulary. The synthetic training and evaluation generators model different motions.

```sh
mkdir -p "$d/build25"
git archive 388221a Engine | tar -x -C "$d/build25"
swiftc -O "$d"/build25/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/older"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/visiting"
python3 Benchmarks/Human/visits.py --check > "$d/visits.tsv"
python3 Benchmarks/Human/visit_context.py --check > "$d/cues.tsv"
for set in visits cues dev-motion test-motion; do
    echo "$set"
    "$d/older" < "$d/$set.tsv"
    "$d/visiting" < "$d/$set.tsv"
done
```

## Regenerate the word-context network and swipe vocabulary

Only the two text resources ship. Python and NumPy are needed for training. [Tatoeba's CC0 export](https://tatoeba.org/en/downloads) changes weekly. The December 19, 2026 archive had SHA-256 `a96e817d3cd8fbf6a33f22fff0ded29f91a0b43413335ba3d8c58eb43dd20775`. Extracting its 41,516 English rows gave SHA-256 `6eb97203d4df390ff3672b3d9f8e60e5f5260a2880b233126e4ed4cc664f64f0`. A different export or math library can change the weights. The committed resource is used for exact replay.

```sh
curl -fsSL https://downloads.tatoeba.org/exports/sentences_CC0.tar.bz2 -o "$d/tatoeba.tar.bz2"
tar -xOjf "$d/tatoeba.tar.bz2" | awk -F '\t' '$2=="eng" {print $3}' > "$d/english.txt"
shasum -a 256 "$d/tatoeba.tar.bz2" "$d/english.txt"
VECLIB_MAXIMUM_THREADS=1 python3 Training/context.py "$d/english.txt" Engine/context.txt
curl -fsSL https://raw.githubusercontent.com/david47k/top-english-wordlists/b7585f32cee8e140001054ad5b0bbf373245c360/top_english_words_lower_100000.txt -o "$d/ranked.txt"
python3 Training/lexicon.py "$d/ranked.txt"
```

The network uses two shared 24-dimensional word embeddings, 48 hidden units and 512 words plus an unknown output. The training script holds back 5% of token examples for checkpoint selection and stores signed 8-bit matrices. At inference the output represents a change from the word's usual odds relative to the unknown class. Its influence is capped and fades on long gestures. The training set for this model contains no FUTO prompts or keyboard history.

The second network in the same resource estimates the middle word from its neighbors. It has 2,061 input entries, 196 output classes including unknown, and the same hidden dimensions. Training masks the right neighbor on 40% of samples to estimate what the prefix alone predicted. The public sentences are supplemented with short generated constructions. The motion generator is separate, though some of the same phrases occur in training and replay. The first network's parameters are unchanged.

The vocabulary script checks the pinned file hash. It extracts frequency ranks for 4,908 existing entries and 27,548 supplemental spellings of 6–18 letters. Source credit goes to [david47k/top-english-wordlists](https://github.com/david47k/top-english-wordlists) and [Google Books English 20120701](https://books.google.com/ngrams) under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). The resulting word list is filtered, lowercased and separated into two groups.

## Short swipe recognition

The classifier reads a whole gesture independently of the endpoint search. Its 96 inputs include positions sampled by distance and by event order, changes in position, length and excess distance. Two hidden layers of 96 units predict 838 short paths plus an unknown class. Consecutive copies of a letter share a key. The classifier stores signed 8-bit weights with a scale per output neuron. The extension unpacks them once and uses Accelerate for inference. A separate 12-unit network looks at 36 features when the two readings disagree. It learns from examples where exactly one reading was right. The final decision also protects precise paths, personal vocabulary and contextual cues.

Run from the repository root with the shell setup, training TSV and English text above. Regenerating the word-context network replaces the resource, so run that step first. The second stage uses five different 48 MiB blocks of the training file. Only compile the logging flag into the offline trainer. Its input must consist of public or simulated traces.

```sh
export VECLIB_MAXIMUM_THREADS=1
python3 Training/recognition.py "$d/train.tsv" "$d/stroke.json"
python3 Training/selection.py --model "$d/stroke.json" --install Engine/context.txt
for start in 500000000 1500000000 2500000000 3500000000 4100000000; do
    curl -fsSL --range "$start-$((start+50331647))" --max-filesize 50331648 \
        "$root/train.jsonl" -o "$d/cal-$start" || exit 1
    test "$(wc -c < "$d/cal-$start")" -eq 50331648 || exit 1
    sed '1d;$d' "$d/cal-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/part-$start.tsv"
done
cat "$d"/part-*.tsv > "$d/calibration.tsv"
python3 Training/selection.py --simulate "$d/english.txt" > "$d/sim.tsv"
swiftc -O -D DUCKING_TRAIN_SELECTION Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/compare"
"$d/compare" --rows < "$d/calibration.tsv" > "$d/public.log"
"$d/compare" --rows < "$d/sim.tsv" > "$d/sim.log"
python3 Training/selection.py --model "$d/stroke.json" "$d/public.log" "$d/sim.log" --install Engine/context.txt
```

The first stage used 26,655 public and 141,000 simulated examples. The second stage used 1,271 public and 4,285 simulated disagreements. To measure the model independently of other changes, compile with `-D DUCKING_SKIP_RECOGNITION` or compare with Build 26 as below. Use the motion files generated above. For paired comparisons, add `--rows` to both binaries and compare by input order. The top-three count includes the first choice.

```sh
mkdir -p "$d/build26"
git archive d86c39e Engine | tar -x -C "$d/build26"
swiftc -O "$d"/build26/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/control"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/recognize"
python3 Benchmarks/Human/drift.py --check > "$d/drift.tsv"
for start in 650000000 1650000000 2650000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/extra-$start" || exit 1
    test "$(wc -c < "$d/extra-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/extra-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/val-$start.tsv"
done
cat "$d"/val-*.tsv > "$d/additional.tsv"
for set in drift dev-motion test-motion additional; do
    echo "$set"
    (cd "$d/build26" && "$d/control" --top-three < "$d/$set.tsv")
    "$d/recognize" --top-three < "$d/$set.tsv"
done
```

The additional rows come from unused byte ranges of the public training file. They were opened after the two decoders were frozen. Writers or prompts may overlap. The generated drift set uses 96 fixed prompts with 100 motions each. Half include a smooth extra displacement towards lift, with a random direction, magnitude of 0.40–1.12 key widths and vertical component scaled by 0.75. Omit `--check` for development seeds.

## Compact word recovery

Use the root directory and shell variables from the earlier steps. This stage needs the public training blocks in `calibration.tsv` and the simulated traces in `sim.tsv` from short swipe recognition. Regenerate the context resource and the short swipe classifier first if either has changed. A separate generator covers words on both sides of the four-letter frequency cutoff. The offline logger only writes candidate comparisons in the special training build. Feed it public and generated paths only.

```sh
export VECLIB_MAXIMUM_THREADS=1
python3 Training/coverage.py --simulate > "$d/compact.tsv"
swiftc -O -D DUCKING_TRAIN_RECOVERY Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/comparisons"
for set in calibration sim compact; do
    "$d/comparisons" --rows < "$d/$set.tsv" > "$d/recovery-$set.log"
done
python3 Training/coverage.py "$d/recovery-calibration.log" "$d/recovery-sim.log" \
    "$d/recovery-compact.log" --install Engine/context.txt
```

The same limited search keeps a single four- to six-letter candidate outside the normal shortlist. The trained selector compares geometry, key timing, context, frequency and the ordinary ranking margin. A 12-unit hidden layer scores 45 features. Training includes a comparison only when the intended word matches one of the two readings. The released model used 26,009 comparisons. The excluded word was correct in 2,302. The selector runs before the user's local learning. It is inactive in full vocabulary mode.

The benchmark below has 112 predetermined prompts with 50 attempts per prompt. Its groups include compact words near the frequency cutoff, everyday controls, texting shorthand and longer words. The check seed varies the motor noise while keeping the prompts. Use the motion files from the sections above for the regression comparison. The two 32 MiB ranges below were kept aside until the final decoders were frozen. These rows may share writers and prompts with other parts of the corpus.

```sh
mkdir -p "$d/build27"
git archive 24601b0 Engine | tar -x -C "$d/build27"
swiftc -O "$d"/build27/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/build27-replay"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/updated"
python3 Benchmarks/Human/compact.py --check > "$d/compact-check.tsv"
for start in 800000000 1800000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/unused-$start" || exit 1
    test "$(wc -c < "$d/unused-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/unused-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/unseen-$start.tsv"
done
cat "$d"/unseen-*.tsv > "$d/unseen.tsv"
for set in compact-check drift dev-motion test-motion unseen; do
    echo "$set"
    (cd "$d/build27" && "$d/build27-replay" --top-three < "$d/$set.tsv")
    "$d/updated" --top-three < "$d/$set.tsv"
done
```

## Short words and their longer neighbors

Build 29 compares candidates that start on the same key, such as “to” and “typo”. It uses 62 inputs, including the number and spacing of samples, approach to the final key, alignment with both words and evidence from the prefix. The hidden layer has 16 units. In normal use the extra comparison is limited to ambiguous swipes involving a two-letter first choice or a compact everyday term. It runs before personal corrections. The training build considers a wider range of competitors, including shorthand, to learn from difficult negatives.

Use the shell variables, Tatoeba English text and training files from short swipe recognition. `calibration.tsv` contains public training gestures and `sim.tsv` contains simulated swipes. The additional generator samples compact words, frequent alternatives and actual Tatoeba prefixes. The offline build logs the two candidates and their numeric features. Only use public or generated traces as input. Training counts a comparison only when one candidate was correct.

```sh
export VECLIB_MAXIMUM_THREADS=1
python3 Training/phrasing.py --simulate "$d/english.txt" > "$d/extra.tsv"
swiftc -O -D DUCKING_TRAIN_PHRASING Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/compare-phrases"
mkdir -p "$d/build28"
git archive 6449400 Engine | tar -x -C "$d/build28"
for set in calibration extra sim; do
    (cd "$d/build28" && "$d/compare-phrases" --rows < "$d/$set.tsv") > "$d/phrasing-$set.log"
done
python3 Training/phrasing.py "$d/phrasing-calibration.log" "$d/phrasing-extra.log" \
    "$d/phrasing-sim.log" --install Engine/context.txt
```

The shipped weights used Build 28 text resources and the expanded common-word list in the new code. Five missing dictionary entries were added after training. The fit had 123,064 comparisons, with 3,582 cases where the alternative was right.

For the comparison, use both versions’ own resources. The generated test includes 32 pairs of prompts with 50 attempts per prompt. Every path is scored once with a prefix and once without it. The check seed changes the motions while retaining the same prompts. Use `--rows` and group by the seventh TSV field to break out results for each condition.

```sh
swiftc -O "$d"/build28/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/build28-replay"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/build29-replay"
python3 Benchmarks/Human/phrasing.py --check > "$d/phrasing.tsv"
for start in 900000000 1900000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/new-$start" || exit 1
    test "$(wc -c < "$d/new-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/new-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/region-$start.tsv"
done
cat "$d"/region-*.tsv > "$d/regions.tsv"
for set in phrasing compact-check drift dev-motion test-motion regions; do
    echo "$set"
    (cd "$d/build28" && "$d/build28-replay" --top-three < "$d/$set.tsv")
    "$d/build29-replay" --top-three < "$d/$set.tsv"
done
```

To isolate the contribution of the phrase selector, keep the same Build 29 executable and expanded vocabulary. Remove only the selector weights in a temporary resource copy. Run this from the repository root with the same absolute scratch path in `$d`.

```sh
mkdir -p "$d/dictionary/Engine"
cp Engine/*.txt Engine/*.tsv "$d/dictionary/Engine/"
python3 - "$d/dictionary/Engine/context.txt" <<'WEIGHTS'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
model = json.loads(p.read_text())
del model["phrasing"]
p.write_text(json.dumps(model))
WEIGHTS
(cd "$d/dictionary" && "$d/build29-replay" --rows --top-three < "$d/phrasing.tsv")
```

## Extended vocabulary for long swipes

Ducking searches a separate, read-only index for distinctive paths. The 26 × 26 buckets encode first and last letters. A small header stores the bucket offsets. Each 16-byte record stores up to 12 interior letters, the length, span, horizontal bounds, frequency band and four positions along the rounded path. The decoder only expands the best geometric matches into text. A small network compares the ordinary reading with at most four candidates. The first reading stays available when a candidate replaces it. Words in this index never become automatic tap corrections.

The source is the [lowercase word list](https://github.com/david47k/top-english-wordlists) derived from Google Books, under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Filtering and packing are in `Training/detail.py`. For the shipping index, run the following in the checkout with the new terms. Use the same absolute scratch path, `$root` and `calibration.tsv` as in the short swipe recognition section above.

```sh
curl -fsSL https://raw.githubusercontent.com/david47k/top-english-wordlists/b7585f32cee8e140001054ad5b0bbf373245c360/top_english_words_lower_1000000.txt -o "$d/million.txt"
python3 Training/detail.py "$d/million.txt" --output "$d/detail.bin"
cmp Engine/detail.bin "$d/detail.bin"
```

Training used the previous text vocabulary before 56 entries were added to the main dictionary. Reproduce those inputs by combining the previous resources with the new trainer and instrumented Swift code. The extra words that moved into the main dictionary are excluded when regenerating the shipping index.

```sh
export VECLIB_MAXIMUM_THREADS=1
mkdir -p "$d/build29" "$d/detail-training"
git archive db3cecf Engine | tar -x -C "$d/build29"
cp -R "$d/build29/Engine" "$d/detail-training/"
cp -R Training "$d/detail-training/"
swiftc -O -D DUCKING_TRAIN_DETAIL Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/compare-detail"
(
    cd "$d/detail-training" || exit 1
    python3 Training/detail.py "$d/million.txt"
    python3 Training/expansion.py --simulate "$d/million.txt" > "$d/curved.tsv"
    for set in calibration curved; do
        "$d/compare-detail" --rows < "$d/$set.tsv" > "$d/detail-$set.log"
    done
    python3 Training/expansion.py --install Engine/context.txt "$d/detail-calibration.log" "$d/detail-curved.log"
)
```

The label is whether the proposed longer word matches the original prompt. The training run retained 124,584 pairwise comparisons where one of the two words was correct, including 3,108 wins for the new candidate. No prompt target enters the model at inference. The public replays use at most the preceding two prompt words. Test the checked-in weights and both vocabularies with the same motion files.

```sh
swiftc -O "$d"/build29/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/updated"
python3 Benchmarks/Human/detail.py > "$d/detail.tsv"
for start in 1200000000 3200000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/block-$start" || exit 1
    test "$(wc -c < "$d/block-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/block-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/block-$start.tsv"
done
cat "$d"/block-*.tsv > "$d/additional.tsv"
for set in detail dev-motion test-motion regions additional; do
    (cd "$d/build29" && "$d/previous" --rows --top-three < "$d/$set.tsv") > "$d/previous-$set"
    "$d/updated" --rows --top-three < "$d/$set.tsv" > "$d/updated-$set"
    tail -3 "$d/previous-$set"
    tail -3 "$d/updated-$set"
done
```

The generated set has 32 prompts in each group and 50 attempts per prompt. The seventh input field identifies the group. The words were fixed before the initial comparison. Five missed targets were subsequently added to the main vocabulary, so use the public checks to assess generalization. The test and additional samples were also inspected during development. Results on them are comparisons on recorded inputs, not a blind estimate of everyday typing.

To run with only the main vocabulary additions, copy the text resources to an empty directory, omitting `detail.bin`. This disables both the long-word index and its selector. Leave the shipped resource files intact.

```sh
subset=$(mktemp -d)
mkdir "$subset/Engine"
cp Engine/*.txt Engine/model.tsv "$subset/Engine/"
for set in detail additional; do
    (cd "$subset" && "$d/updated" --rows --top-three < "$d/$set.tsv") > "$d/terms-$set"
done
```

## Personalized swipe replay

Use the shell variables from the first section. The generator declares its intended phrases before adding drift and corner cutting. Each profile gets five examples per phrase. Each measured swipe starts with the same counts. The paired run puts the same gestures after familiar and conflicting cues. The single run teaches one ending and checks both alternatives under the same cue, then reverses the training direction.

```sh
mkdir -p "$d/build30"
git archive a54711b Engine | tar -x -C "$d/build30"
swiftc -O "$d"/build30/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/old"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/current"
python3 Benchmarks/Human/preference.py --seed-offset 5142000 > "$d/paired.tsv"
python3 Benchmarks/Human/preference.py --seed-offset 5142000 --single > "$d/single.tsv"
for set in paired single; do
    (cd "$d/build30" && "$d/old" < "$d/$set.tsv")
    "$d/current" < "$d/$set.tsv"
done
```

Omit the seed offset for development motions. Use `--check` on the generator for a second development set. The Swift programs accept `--rows` for per-swipe results and `--cold` for a control with no history. The replay directly calls the same counter used by the keyboard. It excludes the UI, persistence and startup.

### Training the phrase comparison model

Reuse the public training blocks in `calibration.tsv` and simulated gestures in `sim.tsv` from short swipe recognition. No personal history is required to train the network. The trainer samples at most one comparison per gesture and uses 50 motion, frequency, context and ranking features. The shipped fit used 67,531 comparisons with 5,242 correct alternatives. At runtime the model combines its output with a bounded preference from local counts.

```sh
swiftc -O -D DUCKING_TRAIN_PREFERENCE Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/compare-habits"
for set in calibration sim; do
    (cd "$d/build30" && "$d/compare-habits" --rows < "$d/$set.tsv") > "$d/habits-$set.log"
done
python3 Training/preference.py "$d/habits-calibration.log" "$d/habits-sim.log" --install Engine/context.txt
```

## Two-key context and motion

Build 32 compares two-letter alternatives after the ordinary swipe passes. Use the shell setup from the first section. The first set repeats the arc benchmark with shifted angles and includes Balanced activation. The next two sets use the same paths with the intended prefix and with the rival prefix. Reversed prompts deliberately include unlikely phrases. The last set converts the earlier two-letter check into timestamped input so it also exercises onset detection.

```sh
mkdir -p "$d/build31"
git archive 62d8e18 Engine | tar -x -C "$d/build31"
swiftc -O "$d"/build31/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/old-ends"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/new-ends"
python3 Benchmarks/Human/two_keys.py --check --arcs > "$d/arcs.tsv"
python3 Benchmarks/Human/two_keys.py --check > "$d/cues.tsv"
python3 Benchmarks/Human/two_keys.py --check --reverse > "$d/reverse.tsv"
python3 Benchmarks/Human/short.py check | python3 Benchmarks/Human/two_keys.py --convert > "$d/both.tsv"
for set in arcs cues reverse both; do
    (cd "$d/build31" && "$d/old-ends" --rows --top-three < "$d/$set.tsv") > "$d/old-$set.log"
    "$d/new-ends" --rows --top-three < "$d/$set.tsv" > "$d/new-$set.log"
    tail -2 "$d/old-$set.log"
    tail -2 "$d/new-$set.log"
done
```

Remove `--check` or use `short.py dev` for the development prompts. The two-key arc group in `benchmark.sh` measures the decoder alone. This timestamped version also counts rejected gestures as errors.

### Reproduce the two-key comparison model

Use the public training blocks in `calibration.tsv` from short swipe recognition and the CC0 English sentences used to train the word model. Only run the feature logger on public or synthetic data. It emits one comparison per nearby two-letter alternative. The training set contains 21,172 comparison rows before weighting, with 2,404 correct alternatives. Give the smaller recorded set five times the weight per row and train a 16-unit network. This step updates only the `diagonal` entry in the language resource.

```sh
export VECLIB_MAXIMUM_THREADS=1
awk -F '\t' 'length($1)==2' "$d/calibration.tsv" > "$d/recorded-ends.tsv"
python3 Training/diagonal.py --simulate "$d/english.txt" > "$d/generated-ends.tsv"
swiftc -O -D DUCKING_TRAIN_DIAGONAL Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/train-ends"
for set in recorded generated; do
    (cd "$d/build31" && "$d/train-ends" --rows < "$d/$set-ends.tsv") > "$d/$set-ends.log"
done
python3 Training/diagonal.py --recorded "$d/recorded-ends.log" --generated "$d/generated-ends.log" --install Engine/context.txt
```

## Swipe followed by taps

Run from the repository root with the public data and temporary directory above. The first two generators use predetermined phrases and the same simulated thumb motion as the neighboring-word benchmark. Repeat with `--check` for different paths on the same prompts.

```sh
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Mixed.swift -o "$d/mixed"
python3 Benchmarks/Human/mixed.py | "$d/mixed"
python3 Benchmarks/Human/mixed.py --controls | "$d/mixed"
python3 Benchmarks/Human/mixed.py --check | "$d/mixed"
python3 Benchmarks/Human/mixed.py --check --controls | "$d/mixed"
for split in dev test; do
    python3 Benchmarks/Human/prepare.py --intent < "$d/$split.jsonl" > "$d/$split-motion.tsv"
    python3 Benchmarks/Human/mixed.py --recorded "$d/$split-motion.tsv" | awk 'NR % 5 == 1' | "$d/mixed"
done
```

For recorded paths, infer a possible continuation only when the next row's cue matches the current target and available prefix. Sample every fifth qualifying pair. Only the first gesture comes from a human. The editor receives the prefix, swipe and exact taps for the continuation. The intended swipe spelling is reserved for scoring. Learning and auto-capitalization are disabled.

Use `--rows` on the Swift executable for the prefix, target, continuation, swipe result, offers before and after Space, and whether a shorter prefix triggered a preview. Rejected gestures count in the denominator and have no output row. The runner taps each matching offer after Space and checks the full text and Undo availability. Other offers count as errors even if they form a plausible phrase.

## Repeated letters and the next word

Use the CC0 English file and the two frozen networks from the word-context instructions. This optional command regenerates just the spelling comparisons. Build 34 used the December 19 export above.

```sh
VECLIB_MAXIMUM_THREADS=1 python3 Training/doubles.py "$d/english.txt" Engine/context.txt "$d/context-check.txt"
cmp Engine/context.txt "$d/context-check.txt"
```

For each pair, fit a regularized binary classifier over both networks’ input embeddings. Combine its output with observed continuation counts and conversational examples. Drop weak decisions and store only the winning directions. Frequently shared continuations still use the existing two-sided model. A separate left-word check protects phrases like “according to”. No FUTO gestures or private typing history enter this fit.

The simulation fixes both phrases in advance. In each pair the first two spellings collapse to identical keys. Generate the same first motion for both, then enter the last word through taps (Mixed) or a second generated motion (Bridge). The two runners handle gesture activation differently. Compare builds within each runner.

```sh
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Mixed.swift -o "$d/mixed"
swiftc -O Engine/*.swift Benchmarks/Human/Bridge.swift -o "$d/bridge"
for flags in "" "--check"; do
    python3 Benchmarks/Human/repeated_keys.py $flags | "$d/mixed"
    python3 Benchmarks/Human/repeated_keys.py $flags --both | "$d/bridge"
done
for source in dev-motion test-motion; do
    python3 Benchmarks/Human/mixed.py --recorded "$d/$source.tsv" |
        awk -F '\t' '$1 ~ /^(to|too|of|off|meet|met|feel|fell|good|god)$/' | "$d/mixed"
done
for source in regions unseen; do
    python3 Benchmarks/Human/mixed.py --recorded "$d/$source.tsv"
done | awk -F '\t' '$1 ~ /^(to|too|of|off|meet|met|feel|fell|good|god)$/' | "$d/mixed"
for flags in "" "--check"; do
    python3 Benchmarks/Human/mixed.py --controls $flags
done | awk -F '\t' '$2 == "go" && ($1 == "to" || $1 == "too")' | "$d/mixed"
```

Use the `--intent` files prepared above. For the Build 33 comparison extract `git archive 4dfdd44 Engine Shared | tar -x -C "$d/previous"` into an empty directory and compile the same runners against those files. Run both older binaries with that directory as the working directory to load its original resources. Each recorded comparison uses all qualifying adjacent pairs within that source. An optional `--rows` on the runner prints the actual predictions.

## Contextual initialisms

Use the temporary directory and motion files from “Tap and swipe intent” above. Python needs NumPy. The training set consists of simulated swipes for initialisms and their closest ordinary competitors. The Swift training flag reports the input features just before the learned comparison. The generator labels the comparison using the intended word. Training replaces only the initials network in the context file.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O -D DUCKING_TRAIN_INITIALS Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/train-initials"
python3 Training/initials.py --simulate > "$d/initials.tsv"
"$d/train-initials" --cold --rows < "$d/initials.tsv" > "$d/initials.log"
python3 Training/initials.py --log "$d/initials.log" --context Engine/context.txt --output "$d/check-initials.txt"
cmp Engine/context.txt "$d/check-initials.txt"

swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/initials"
python3 Benchmarks/Human/initials.py | "$d/initials" --cold
python3 Benchmarks/Human/initials.py --check > "$d/initials-check.tsv"
"$d/initials" --cold < "$d/initials-check.tsv"
python3 Benchmarks/Human/initials.py --personal --check | "$d/initials"
python3 Benchmarks/Human/initials.py --current | "$d/initials" --cold
for set in dev-motion test-motion; do
    python3 Benchmarks/Human/initials.py --recorded "$d/$set.tsv" | "$d/initials" --cold
done
```

For Build 34, extract `git archive 9dde93f Engine` into an empty directory. Compile the same Preference.swift against that Engine and run the binary from the extracted directory so it loads the original resources. Use identical inputs generated with Build 35 for both runs. Add `--rows` to the replay command to compare individual predictions. Scoring ignores case. The host UI test checks uppercase insertion separately.

The two seed sets vary motion for the same 40 prompts. The controls use everyday completions, words with similar paths and the identical initialism without a prefix. The personal run replaces the prefix with “testing my” and records four simulated uses per target before replay. The recorded subset keeps all public gesture rows whose prefix matches a cue, including broad cues. It measures unintended effects on ordinary typing.

## Short sweeps and release slips

Run in the repository root with the temporary directory, Python with NumPy and the public motion files from “Tap and swipe intent” above. The gesture model trains on synthetic data only. To regenerate the constants, compare the output with the bias and eight rows in `SwipeIntent` in Engine/Personal.swift.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O -D DUCKING_TRAIN_ACTIVATION Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/features"
python3 Training/activation.py --simulate | "$d/features" | python3 Training/activation.py > "$d/weights.swift"
```

For a paired replay, use the same touch stream with each build. Build 36 keeps Build 35's vocabulary and model resources. Both executables can run in the Build 36 checkout.

```sh
mkdir -p "$d/build35"
git archive d991267 Engine | tar -x -C "$d/build35"
swiftc -O "$d"/build35/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/prior"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/current"
python3 Benchmarks/Human/intent.py check > "$d/tap-check.tsv"
for seed in 665210 324842 871503; do
    python3 Benchmarks/Human/release.py --seed "$seed" > "$d/pairs-$seed.tsv"
    python3 Benchmarks/Human/release.py --seed "$seed" --still > "$d/still-$seed.tsv"
done
for input in "$d/tap-check.tsv" "$d"/pairs-*.tsv "$d"/still-*.tsv; do
    echo "$input"
    "$d/prior" --top-three < "$input"
    "$d/current" --top-three < "$input"
done
swiftc -O Engine/*.swift Benchmarks/Human/ActivationTiming.swift -o "$d/activation-time"
"$d/activation-time" < "$d/tap-check.tsv"
```

The paired generator chooses **we**, **as**, **ok**, **ik** or **hi** before simulating a full or undershot swipe. A second gesture has identical endpoints and duration but moves only at release. `--still` omits jitter during the hold, so the one-point movement filter removes those samples. It repeats the same positive strokes. Count the positives once per seed. The report uses 871503 for the final comparison. The other two seeds informed development.

For the recorded comparison, select the single-letter rows and gestures whose samples all stay within two key units of touch-down. Run the two executables above with `--rows` on each file. Use the full public dev and test motion inputs, plus the earlier regions and unseen samples where available.

```sh
for set in dev-motion test-motion regions unseen; do
    awk -F '\t' '{
        n=split($4,p," ")
        keep=1
        for (i=3;i<n;i+=2)
            if ((p[i]-p[1])^2+(p[i+1]-p[2])^2>=4) keep=0
        if (keep || $6=="single") print
    }' "$d/$set.tsv" > "$d/compact-$set.tsv"
    for bin in prior current; do
        "$d/$bin" --rows --top-three < "$d/compact-$set.tsv" > "$d/$bin-$set.log"
    done
done
```

## Near-edge taps and the following word

Use Python with NumPy, the English CC0 rows from the word-context section and the public motion inputs from the intent section. The recorded inputs supply text only. Each paired trial moves one simulated touch toward a plausible adjacent key. The editor receives the literal key and location. Scoring uses the intended text separately.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O Engine/*.swift Training/TapFeatures.swift -o "$d/tap-features"
python3 Training/tap_context.py --sentences "$d/english.txt" | "$d/tap-features" > "$d/tap.matrix"
python3 Training/tap_context.py --features "$d/tap.matrix" --output "$d/check-tap.txt"
cmp "$d/check-tap.txt" Engine/context.txt

mkdir -p "$d/build36"
git archive ec01dc4 Engine Shared | tar -x -C "$d/build36"
swiftc -O "$d"/build36/Engine/*.swift "$d"/build36/Shared/Typing.swift "$d"/build36/Shared/Transfer.swift Benchmarks/Human/TapPairs.swift -o "$d/tap-before"
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/TapPairs.swift -o "$d/tap-current"
python3 Benchmarks/Human/tap_pairs.py > "$d/tap-picked.tsv"
for split in dev test; do
    python3 Benchmarks/Human/mixed.py --recorded "$d/$split-motion.tsv" > "$d/mixed-$split.tsv"
    python3 Benchmarks/Human/tap_pairs.py --recorded "$d/mixed-$split.tsv" > "$d/tap-$split.tsv"
done
for split in picked dev test; do
    for build in before current; do
        "$d/tap-$build" < "$d/tap-$split.tsv"
        "$d/tap-$build" --center < "$d/tap-$split.tsv"
    done
done
```

Run both from the Build 37 root. Build 36 ignores the additional context field. Use `--rows` for literal text and suggestion labels. The last line reports timing and varies by run. “Early” scores the complete second word before Space. “Partial” counts any earlier phrase offer while entering that word. “After” scores the offer following Space. The replay accepts matching offers when the text is still literal and checks the resulting text and availability of Undo. A separate editor test performs Undo.

## Reading key sequences

Run from the repository root on macOS. Follow the public data steps above for the pinned revision, training TSV, motion inputs, English CC0 sentences and calibration TSV. Keep the block order identical. The recognizer uses only normalized movement and the intended keys. The second model sees the candidates, their motion scores and context. This training process never reads the user's keyboard history.

The first stage used Python 3.13, PyTorch 2.16.0 on CPU and NumPy 2.5.5. Install those packages only in a separate training environment. Set `torchpy` to that environment's Python. The other commands use the same NumPy environment as the earlier selectors. An existing checkout with the committed context file works for exact replay without PyTorch. Differences in math libraries, versions or threads can change the trained coefficients.

```sh
export PYTHONDONTWRITEBYTECODE=1 MACOSX_DEPLOYMENT_TARGET=26.0 VECLIB_MAXIMUM_THREADS=1
"$torchpy" Training/sequence.py "$d/train.tsv" "$d/layers.json"
python3 Training/sequence_motion.py "$d/english.txt" > "$d/varied.tsv"
python3 Training/selection.py --simulate "$d/english.txt" > "$d/sim.tsv"
python3 Training/phrasing.py --simulate "$d/english.txt" > "$d/extra.tsv"
swiftc -O -D DUCKING_TRAIN_SEQUENCE Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect"
```

Each frame contains 26 distances to keys, two coordinates, position in the stroke, start and end flags, sample count, length and six neighboring displacement vectors with their magnitudes. The model emits per-frame scores for 26 letters and a blank. Training uses connectionist temporal classification (CTC). Inference merges repeated keys and omits apostrophes before summing alignment probabilities. Those spelling distinctions still rely on language and user feedback.

The collector needs the first-stage weights while producing comparison rows. Use a temporary resource directory to keep the original model intact. Use absolute paths for `d` and run the logging executable on simulated or public input only.

```sh
mkdir -p "$d/seq/Engine"
cp Engine/*.txt Engine/*.tsv Engine/detail.bin "$d/seq/Engine/"
python3 - "$d" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
p = d / "seq/Engine/context.txt"
model = json.loads(p.read_text())
model["sequence"] = json.loads((d / "layers.json").read_text())
p.write_text(json.dumps(model, separators=(",", ":")) + "\n")
PY
for name in calibration varied sim extra; do
    (cd "$d/seq" && "$d/collect" --cold --rows < "$d/$name.tsv" > "$d/$name.seq")
done
python3 Training/sequence_choice.py Engine/context.txt "$d/layers.json" "$d/sequence-context.txt" \
    "$d/calibration.seq" "$d/varied.seq" "$d/sim.seq" "$d/extra.seq"
cmp Engine/context.txt "$d/sequence-context.txt"
```

Build both replays with the same harness. A three-column history command starts with “learn”. A six-column swipe for the word “learn” must be counted as a gesture. The `--cold` flag disables personal habits. The replay filters sub-point motion and uses Balanced activation. Personal choices are tested separately in `test.sh`.

```sh
mkdir -p "$d/build37"
git archive e95978b Engine | tar -x -C "$d/build37"
swiftc -O "$d"/build37/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/prior"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/current"
python3 Benchmarks/Human/sequence.py > "$d/quick.tsv"
python3 Benchmarks/Human/sequence.py --seed 1926084 > "$d/fresh.tsv"
python3 Benchmarks/Human/detail.py > "$d/extended.tsv"
python3 Benchmarks/Human/specificity.py --check > "$d/specific.tsv"
for start in 300000000 2300000000 1400000000 3400000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/sequence-$start" || exit 1
    test "$(wc -c < "$d/sequence-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/sequence-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/s-$start.tsv"
done
cat "$d/s-300000000.tsv" "$d/s-2300000000.tsv" > "$d/sample.tsv"
cat "$d/s-1400000000.tsv" "$d/s-3400000000.tsv" > "$d/unseen.tsv"
for set in dev-motion test-motion sample unseen quick fresh extended specific; do
    (cd "$d/build37" && "$d/prior" --cold --rows < "$d/$set.tsv" > "$d/old-$set.log")
    "$d/current" --cold --rows < "$d/$set.tsv" > "$d/new-$set.log"
    grep '^gesture correct' "$d/old-$set.log" "$d/new-$set.log"
done
```

The new motion generator fixes 64 phrases across four groups. Each target has 64 attempts per seed. Half add a short pause. Both seeds share prompts. Compare exact lowercase words, keeping rejected strokes as misses. Use the gesture rows for transcription accuracy. Single-letter prompts are separate activation controls. The second pair of public ranges was first used after the fragment check was added. The prior public samples and the first new pair informed development.

For timing, filter `dev-motion.tsv` to the first 4,000 rows with field six equal to `gesture`. Run the same two executables with `--cold` and no `--rows`, from their own resource directories, under `/usr/bin/time -l`. The activation counts for “hi” and “ig” use the same paths filtered by the first field and the `Intent.swift` harness with `--rows`.

## Fast sweeps and slipping taps

Build 39 adds an eight-unit classifier for fast contacts on Balanced. The training generator pairs endpoints and duration, varying speed, sampling, curvature and pauses. It never sees keyboard labels or the evaluation traces. Swift computes the same features as the extension after discarding sub-point movement. From the repo root, use an absolute temporary directory and Python with NumPy.

```sh
d=$(mktemp -d)
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1
swiftc -O -D DUCKING_TRAIN_FAST Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/features"
python3 Training/fast.py --simulate | "$d/features" | python3 Training/fast.py > "$d/weights.swift"
grep -A10 'private static let fastBias' Engine/Personal.swift | diff - "$d/weights.swift"
```

The evaluation generator chooses 16 two-letter words and their contexts before generating motion. Each of 200 attempts per word is paired with a tap that slips to the same endpoint in the same time. The extra `--still` run removes early jitter from the tap. Its positive examples are duplicates. Split each input by endpoint distance in key units to separate long slips. For example, use this before replaying the last seed.

```sh
mkdir -p "$d/base"
git archive 241c3a7 Engine | tar -x -C "$d/base"
swiftc -O "$d"/base/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/prior"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/current"
python3 Benchmarks/Human/fast.py --seed 805393 > "$d/last.tsv"
python3 Benchmarks/Human/fast.py --seed 805393 --still > "$d/still.tsv"
for set in last still; do
    awk -F '\t' -v d="$d/$set" '{
        n=split($4,p," ")
        dist=sqrt((p[1]-p[n-1])^2+(p[2]-p[n])^2)
        print > (d (dist < 1.8 ? "-near" : "-far") ".tsv")
    }' "$d/$set.tsv"
done
python3 Benchmarks/Human/sequence.py --seed 3098117 > "$d/mixed.tsv"
for set in last-near last-far still-near still-far mixed; do
    (cd "$d/base" && "$d/prior" --top-three < "$d/$set.tsv")
    "$d/current" --top-three < "$d/$set.tsv"
done
```

For development use the default fast seed and the two sequence seeds above. For the public comparison use `awk -F '\t' '$3 >= 0.040 && $3 <= 0.115'` on the dev-motion, test-motion, sample and unseen files from the previous section. Run both binaries on each filtered file. With `--rows`, compare target and guess in columns two and four for word gestures. Count accepted releases in column three as errors. For timing, compile both versions with `ActivationTiming.swift` in place of `Intent.swift` and feed each the entire last.tsv file without splitting.

## Keeping suggestions while typing

From the repository root, use the development and test motion files created above and an absolute path for `d`. Use the same harness for both engines and run each executable with its own resources. Sample every seventh eligible prompt starting with the first. This is a test of typed prefixes using the public prompts. No recorded tap coordinates are available for this comparison.

```sh
mkdir -p "$d/build39"
git archive 7461d4c Engine | tar -x -C "$d/build39"
swiftc -O "$d"/build39/Engine/*.swift Benchmarks/Human/Partial.swift -o "$d/old-prefix"
swiftc -O Engine/*.swift Benchmarks/Human/Partial.swift -o "$d/prefix"
cp Benchmarks/Human/Current.tsv "$d/current.tsv"
cp Benchmarks/Human/Conversation.tsv "$d/chat.tsv"
for split in dev test; do
    awk -F '\t' 'length($1)>1 && length($2)>0 && $6=="gesture" {print $1"\t"$2}' "$d/$split-motion.tsv" |
        awk 'NR%7==1' > "$d/$split-prefix.tsv"
    python3 Benchmarks/Human/partial_typos.py < "$d/$split-prefix.tsv" > "$d/typos-$split.tsv"
done
for set in current chat dev-prefix test-prefix typos-dev typos-test; do
    flag=""
    case "$set" in typos-*) flag="--typos" ;; esac
    (cd "$d/build39" && "$d/old-prefix" --rows $flag < "$d/$set.tsv" > "$d/old-$set.log")
    "$d/prefix" --rows $flag < "$d/$set.tsv" > "$d/new-$set.log"
    grep '^letters ' "$d/old-$set.log" "$d/new-$set.log"
done
```

The target is available to the evaluator only. For each nonempty proper prefix up to five letters, compare the first two alternatives after reserving space for the typed text. Keep acronyms case-sensitive when filtering the literal, then compare the alternatives in lowercase. `--typos` uses a single adjacent-key miss or transposition on words of four or more letters. This measures the strip before personal history, app-specific settings, and phrase edits. Repeated words, contexts and multiple prefixes of a word are correlated.

For the separate swipe test, run `python3 Benchmarks/Human/modern.py > "$d/modern.tsv"`. Compile the same two versions with `Intent.swift` instead of `Partial.swift`. Replay the file with `--rows --top-three` in each version's directory. Compare fields two and four on the gesture rows. Field seven of each input gives its group. Every group has 16 predetermined phrases and 48 attempts each, alternating fast and hesitant motion. Compare identical generated paths across builds.

## Ambiguous swipe endings

Use the FUTO training file and the pinned CC0 English sentences from the earlier sections. Set `d` to the absolute directory containing those files. Run from the repository root with Python 3 and NumPy. The training build collects candidate scores with the ending selector disabled. It emits no user data from the app. Targets enter only in the off-device label matching step.

```sh
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1
swiftc -O -D DUCKING_TRAIN_ENDINGS Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect"
python3 Training/endings.py "$d/english.txt" --simulate | "$d/collect" --cold --rows > "$d/sim-endings"
python3 Training/endings.py "$d/train.tsv" --recorded | "$d/collect" --cold --rows > "$d/recorded-endings"
python3 Training/endings.py "$d/english.txt" --fit "$d/sim-endings" "$d/recorded-endings" --out "$d/ending-model.txt"
cmp Engine/context.txt "$d/ending-model.txt"
```

Replay using the same public motion files and range samples as in [Reading key sequences](#reading-key-sequences). The paired simulator test fixes 32 phrases and 16 controls. Each has 24 attempts from `contrast.py` with early or late lift and 24 from `sequence.py` with alternating hesitation. The suffix examples overlap with earlier prompts and use new random seeds.

```sh
mkdir -p "$d/build40"
git archive b825c9f Engine | tar -x -C "$d/build40"
swiftc -O "$d"/build40/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/prior"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/current"
python3 Benchmarks/Human/modern.py > "$d/modern.tsv"
python3 Benchmarks/Human/endings.py > "$d/pairs.tsv"
for set in modern pairs dev-motion test-motion sample unseen; do
    (cd "$d/build40" && "$d/prior" --cold --rows < "$d/$set.tsv" > "$d/before-$set.log")
    "$d/current" --cold --rows < "$d/$set.tsv" > "$d/after-$set.log"
    grep '^gesture correct' "$d/before-$set.log" "$d/after-$set.log"
done
```

Compare fields two and four of matching gesture rows. Keep rejected swipes in the denominator. For speed, repeat the modern set three times per build under `/usr/bin/time -l` without `--rows`. Alternate the order. The elapsed times printed by the Swift harness cover decoding after gesture acceptance.

## Context for two-letter swipes

Use an absolute directory `d` containing the pinned CC0 English corpus `english.txt`. Use Python with NumPy and run from the project root. The training flag logs the existing motion score before any new comparison. Use only public or generated input. The model learns from two-letter words in public sentences plus simulated replies. The first word of a sentence can have its own row of counts. Keep an event only when it occurs at least eight times.

```sh
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1
swiftc -O -D DUCKING_TRAIN_CUE Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/pair-features"
python3 Training/pairs.py "$d/english.txt" --simulate |
    "$d/pair-features" --cold --rows |
    python3 Training/pairs.py "$d/english.txt" --fit "$d/pair-model.txt"
cmp Engine/context.txt "$d/pair-model.txt"
```

For evaluation, use the public motion sets in [Reading key sequences](#reading-key-sequences). Filter by the prompted word and the presence of earlier text. Keep all rejections. Sample both from the curved path generator in `contrast.py` and the fast and hesitant paths in `sequence.py`. Repeat each phrase 60 times per seed. The fresh set changes the prompts too.

```sh
mkdir -p "$d/build41"
git archive 882e0bb Engine | tar -x -C "$d/build41"
swiftc -O "$d"/build41/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/prior"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/current"
python3 Benchmarks/Human/pair_context.py > "$d/context.tsv"
python3 Benchmarks/Human/pair_context.py --seed 5340490 > "$d/repeat.tsv"
python3 Benchmarks/Human/pair_context.py --seed 858991 --fresh > "$d/fresh.tsv"
python3 Benchmarks/Human/modern.py > "$d/modern.tsv"
python3 Benchmarks/Human/two_keys.py --check > "$d/paired.tsv"
python3 Benchmarks/Human/two_keys.py --check --reverse > "$d/reverse.tsv"
python3 Benchmarks/Human/two_keys.py --check --arcs > "$d/arcs.tsv"
python3 Benchmarks/Human/short.py check | python3 Benchmarks/Human/two_keys.py --convert > "$d/check.tsv"
for set in dev-motion test-motion sample unseen; do
    awk -F '\t' 'length($1)==2 && $2!=""' "$d/$set.tsv" > "$d/pair-$set.tsv"
done
for set in context repeat fresh modern paired reverse arcs check pair-dev-motion pair-test-motion pair-sample pair-unseen; do
    (cd "$d/build41" && "$d/prior" --cold --rows < "$d/$set.tsv" > "$d/old-$set.log")
    "$d/current" --cold --rows < "$d/$set.tsv" > "$d/new-$set.log"
    grep '^gesture correct' "$d/old-$set.log" "$d/new-$set.log"
done
```

For the development versions of the paired and reverse sets remove `--check`. For the balanced development set substitute `short.py dev` for `short.py check`. Compare columns two and four of corresponding gesture rows for first choices and use field five for alternatives.

## Timing within a swipe

Build 43 uses up to 40 interior timestamps per contact. After the same one-point filter as the keyboard, the model measures progress at seven intervals and how the thumb accelerates and brakes. Only Balanced uses the score. Incomplete or non-increasing timestamps fall back to the earlier checks. The weights train on simulated motion. Use NumPy and an absolute temporary directory from the repository root.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
d=$(mktemp -d)
swiftc -O -D DUCKING_TRAIN_PHASE Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/features"
python3 Training/phase.py --simulate | "$d/features" | python3 Training/phase.py > "$d/weights.swift"
grep -A10 'private static let phaseBias' Engine/Personal.swift | diff - "$d/weights.swift"
```

Compile historical comparisons with the replay sources from the same revision as each engine. Build 42 predates the timestamp array. Both versions use the same language resources.

```sh
mkdir -p "$d/build42"
git archive 17ce951 Engine Benchmarks/Human | tar -x -C "$d/build42"
for name in Intent ActivationTiming; do
    swiftc -O "$d"/build42/Engine/*.swift "$d/build42/Benchmarks/Human/$name.swift" -o "$d/old-$name"
    swiftc -O Engine/*.swift "Benchmarks/Human/$name.swift" -o "$d/new-$name"
done
python3 Benchmarks/Human/fast.py --seed 729691 > "$d/fast.tsv"
python3 Benchmarks/Human/fast.py --seed 729691 --still > "$d/still.tsv"
python3 Benchmarks/Human/release.py --seed 133157 > "$d/pairs.tsv"
python3 Benchmarks/Human/fast.py --seed 805393 > "$d/last.tsv"
python3 Benchmarks/Human/modern.py > "$d/modern.tsv"
python3 Benchmarks/Human/pair_context.py > "$d/context.tsv"
python3 Benchmarks/Human/pair_context.py --seed 5340490 > "$d/repeat.tsv"
for version in old new; do
    for set in fast still pairs last modern context repeat; do
        "$d/$version-Intent" --rows --top-three < "$d/$set.tsv" > "$d/$version-$set.log"
        grep ' total ' "$d/$version-$set.log"
    done
    "$d/$version-ActivationTiming" < "$d/last.tsv"
done
```

Use the default fast seed and release seeds 665210 and 324842 to repeat development checks. The still variant reuses the intended gestures and drops motion before the slip. Count its negative cases separately. The timing harness uses unfiltered events for both engines. For the four public motion files in [Reading key sequences](#reading-key-sequences), use `awk -F '\t' '$3 >= 0.040 && $3 <= 0.270'` on each input and replay each filtered file with both Intent binaries. Check for changes in the accepted flag and top prediction on corresponding rows. Public traces informed the final thresholds and cannot serve as a blind test.

## Reading rounded turns

Use the public data, calibrated resource directory and Python environments in [Reading key sequences](#reading-key-sequences). Set `d` to the absolute directory with `train.tsv`, `calibration.tsv`, `varied.tsv`, `sim.tsv`, `extra.tsv` and the four public motion files. The original sequence model and its thresholds remain in the resource. The temporal model uses the same 32 frames and input channels. It combines neighboring hidden states one and then three frames apart. The two convolutions see a nine-frame window. Quantize the four weight matrices to signed bytes with one scale per output. The iOS code expands each once when loading.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/prior/Engine" "$d/turns/Engine"
git archive 26b8366 Engine | tar -x -C "$d/prior"
"$torchpy" Training/sequence.py --temporal "$d/train.tsv" "$d/temporal.json"
python3 Training/turns.py "$d/prior/Engine/context.txt" "$d/temporal.json" "$d/turns/Engine/context.txt"
cp Engine/model.tsv Engine/recognized.txt Engine/lexicon.txt Engine/detail.bin "$d/turns/Engine/"
# These two spellings were added after calibration.
grep -vxE 'beehives?' Engine/terms.txt > "$d/turns/Engine/terms.txt"
swiftc -O -D DUCKING_TRAIN_TURNS Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect-turns"
for s in calibration varied sim extra; do
    (cd "$d/turns" && "$d/collect-turns" --rows --cold < "$d/$s.tsv" > "$d/$s.row")
done
python3 Training/turns.py "$d/prior/Engine/context.txt" "$d/temporal.json" "$d/trained.txt" \
    "$d/calibration.row" "$d/varied.row" "$d/sim.row" "$d/extra.row"
git show 4a84d98:Engine/context.txt | cmp - "$d/trained.txt"
```

The comparison uses 50 features shared with the preference scorer plus two scores and their difference from each sequence model. During fitting use only public or synthetic examples where the original choice matches the final output and one of the two choices matches the prompt. The training script uses NumPy with one thread. PyTorch uses three CPU threads. Exact coefficients can depend on the build of the math libraries.

Generate the same motions for both decoders. For the additional sample use the pinned `root` URL at the top of this document. The two ranges were first downloaded after the model and thresholds were frozen. Discard both edge records. Contributors and phrases may overlap other samples.

```sh
swiftc -O "$d"/prior/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/updated"
for start in 1100000000 2800000000; do
    curl -fsSL --range "$start-$((start+33554431))" --max-filesize 33554432 \
        "$root/train.jsonl" -o "$d/block-$start" || exit 1
    test "$(wc -c < "$d/block-$start")" -eq 33554432 || exit 1
    sed '1d;$d' "$d/block-$start" | python3 Benchmarks/Human/prepare.py --intent > "$d/unused-$start.tsv"
done
cat "$d/unused-1100000000.tsv" "$d/unused-2800000000.tsv" > "$d/blind.tsv"
python3 Benchmarks/Human/turns.py > "$d/turns.tsv"
python3 Benchmarks/Human/turns.py --seed 926713 > "$d/later.tsv"
for s in dev-motion test-motion sample unseen blind turns later; do
    (cd "$d/prior" && "$d/previous" --rows --cold < "$d/$s.tsv" > "$d/old-$s.log")
    "$d/updated" --rows --cold < "$d/$s.tsv" > "$d/new-$s.log"
    grep '^gesture correct' "$d/old-$s.log" "$d/new-$s.log"
done
```

Compare word gesture rows including rejections. Count a gain when field four changes from a wrong answer to field two. Count losses the other way around. For the two new simulations, group by field seven of the input. Each of 96 planned phrases has 48 attempts. Half include a pause. The second seed changes the gestures and retains the same prompts. The cases with “beehive” and “Beyhive” informed the vocabulary. For timing, follow the 4,000-gesture method from the sequence section.

## Short swipe alternatives

Use the public training blocks in `calibration.tsv`, synthetic motions in `sim.tsv` and CC0 English sentences in `english.txt` from [Reading key sequences](#reading-key-sequences). Set `d` to their absolute directory. Generate 40,000 more motions with one or two words of left context. Sample both common phrases and distinct contexts. Keep the initial and final points when thinning a trace.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/b44"
git archive 4a84d98 Engine | tar -x -C "$d/b44"
python3 Training/brief.py --simulate "$d/english.txt" > "$d/natural.tsv"
swiftc -O -D DUCKING_TRAIN_BRIEF Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect-brief"
for s in calibration sim natural; do
    awk -F '\t' 'length($1)<=5' "$d/$s.tsv" | "$d/collect-brief" --rows --cold > "$d/$s.brief"
done
python3 Training/brief.py --fit "$d/brief.txt" "$d/calibration.brief" "$d/sim.brief" "$d/natural.brief"
git show 27a36f5:Engine/context.txt | cmp - "$d/brief.txt"
```

The collector logs the existing 50 pair features, 15 measurements for each word and 15 differences. These include two sequence likelihoods, context, endpoint errors, time near each endpoint and coverage of interior keys. Both words must have distinct paths and two to four letters, with at least one word of three or more letters. Only fit when the original choice survived the remaining passes and one of the two options was correct. The 24 hidden units train on 34,041 comparisons including 2,059 whose target was the alternative. Exact coefficients can depend on the numerical libraries.

```sh
swiftc -O "$d"/b44/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/updated"
python3 Benchmarks/Human/brief.py > "$d/paired.tsv"
python3 Benchmarks/Human/brief.py --seed 632147 > "$d/repeatbrief.tsv"
for s in paired repeatbrief dev-motion test-motion sample unseen blind; do
    (cd "$d/b44" && "$d/previous" --rows --cold < "$d/$s.tsv" > "$d/old-$s.log")
    "$d/updated" --rows --cold < "$d/$s.tsv" > "$d/new-$s.log"
    grep '^gesture correct' "$d/old-$s.log" "$d/new-$s.log"
done
```

Each seed pairs 96 predetermined prompts with 48 movements per prompt. Paired prompts share the random seed so their motion conditions are comparable. The second seed tests new movements on the same prompts. It cannot measure generalization to new phrases. Use the public recordings separately. The additional recorded split `blind.tsv` was first used with Build 44.

## Recovering missing words from key order

Use the same public recordings, motion files, calibration data, synthetic training files and Python environment as [Reading rounded turns](#reading-rounded-turns). Use the Build 45 resources to generate training rows, then run the release replay with the current resources. All paths under `d` are absolute. Only enable feature logging on public or simulated inputs.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/b45"
git archive 27a36f5 Engine | tar -x -C "$d/b45"
swiftc -O -D DUCKING_TRAIN_SEARCH Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect-search"
python3 Benchmarks/Human/pace.py < "$d/calibration.tsv" > "$d/swift.tsv"
for s in calibration varied extra sim swift; do
    awk -F '\t' 'length($1)>=3 && length($4)>100' "$d/$s.tsv" |
        (cd "$d/b45" && "$d/collect-search" --rows --cold) > "$d/$s.search"
done
python3 Training/search.py "$d/search.txt" "$d/calibration.search" "$d/varied.search" \
    "$d/extra.search" "$d/sim.search" "$d/swift.search"
git show f59f968:Engine/context.txt | cmp - "$d/search.txt"
```

The additional training replay uses the same calibration paths at 21–52% of their original duration, retaining both endpoints and limiting interior samples to 60, 90 or 120 Hz. Use the public training split only. The scorer uses the shared 50 comparison features plus 16 values covering key sequence evidence, confidence in the original third choice, rank, and sampling density. Calibration retains cases where either the original first choice or the candidate outside the top three is correct. There were 10,468 comparisons with 1,482 positive targets.

```sh
swiftc -O "$d"/b45/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/updated"
for s in dev test; do
    python3 Benchmarks/Human/pace.py --seed 347093 < "$d/$s-motion.tsv" > "$d/speed-$s.tsv"
done
python3 Benchmarks/Human/search.py > "$d/slips.tsv"
python3 Benchmarks/Human/search.py --seed 852913 > "$d/retry.tsv"
for s in dev-motion test-motion sample unseen blind speed-dev speed-test slips retry; do
    (cd "$d/b45" && "$d/previous" --rows --cold < "$d/$s.tsv" > "$d/old-$s.log")
    "$d/updated" --rows --cold < "$d/$s.tsv" > "$d/new-$s.log"
    grep '^gesture correct' "$d/old-$s.log" "$d/new-$s.log"
done
```

The speed variants remove samples and compress elapsed time. They preserve motion errors from the recorded gesture and cannot predict how a person changes their movements at speed. The off-center simulations use 128 predetermined prompts per seed, each with 24 displaced landings and 24 displaced lifts. Group by column seven to separate new vocabulary from existing words. The second seed changes the motion on the same prompts.

## Matching individual turns

Use the public and simulated training files from [Recovering missing words from key order](#recovering-missing-words-from-key-order). Keep the Build 46 resources separate from the current resources. The training flag records alternatives before the final decision and keeps the old recovery thresholds, so it should only be used on public or simulated data.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/b46"
git archive f59f968 Engine | tar -x -C "$d/b46"
swiftc -O -D DUCKING_TRAIN_ANCHORS Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect-anchors"
for s in calibration varied extra swift sim; do
    awk -F '\t' 'length($1)>=4 && length($4)>100' "$d/$s.tsv" |
        (cd "$d/b46" && "$d/collect-anchors" --rows --cold) > "$d/$s.anchors"
done
root="$PWD"
(cd "$d/b46" && python3 "$root/Training/anchors.py" "$d/anchors.txt" "$d/calibration.anchors" "$d/varied.anchors" \
    "$d/extra.anchors" "$d/swift.anchors" "$d/sim.anchors")
git show 8c4c776:Engine/context.txt | cmp - "$d/anchors.txt"
```

For each eligible pair, the 16-unit decision network uses the existing 50 comparison features, six key sequence scores and differences, three indicators of the candidate source and number of choices, and 15 alignment features. The alignment features measure the cost of visiting keys in order with locally rounded turns, the error at the nearest sampled points and the worst miss. Training retained 18,924 comparisons where the prompt matched one of the two choices, including 1,821 alternative targets. Exact coefficients may depend on the math libraries.

```sh
swiftc -O "$d"/b46/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/updated"
python3 Benchmarks/Human/corners.py > "$d/corners.tsv"
python3 Benchmarks/Human/corners.py --seed 994573 > "$d/confirm.tsv"
for s in dev-motion test-motion speed-dev speed-test sample unseen blind corners confirm; do
    (cd "$d/b46" && "$d/previous" --rows --cold < "$d/$s.tsv" > "$d/old-$s.log")
    "$d/updated" --rows --cold < "$d/$s.tsv" > "$d/new-$s.log"
    grep '^gesture correct' "$d/old-$s.log" "$d/new-$s.log"
done
```

Each seed runs the same 80 prompts, 16 times per motion type. Group on columns seven and eight for the word family and gesture style. Both seeds informed the guard against shorter rare words. The regression data in `Tests/LongSwipes.tsv` is synthetic. Each row gives the benchmark set, one-based row, preceding text, expected word and normalized coordinates after the replay filter. The additional fixtures use `brief.py --seed 632147`, `search.py --seed 852913` and the drift replay.

## Ranking close swipes with learned word classes

Build 48 shares the word-context network’s input vocabulary. The class model learns from the same CC0 English sentences. It factors adjacent word counts into 16 classes, storing two one-byte values per class and vocabulary entry. Words that often follow the same cues can support a new pairing even if the exact pair was absent. At runtime, Ducking computes a likelihood ratio using the shared classes. It treats unknown words as neutral.

The second model learns when to trust that evidence over the motion. It takes the existing 50 comparison features, nine signals per reading and their differences, plus two class scores and the difference between them. The new synthetic training set deliberately gives informal and technical words unexpected prefixes. The earlier [key-order instructions](#recovering-missing-words-from-key-order) produce the other training files. Use the same English text as in [the word-context network](#regenerate-the-word-context-network-and-swipe-vocabulary). The training replay uses Build 47 resources to avoid scoring examples with the model being trained.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/b47"
git archive 8c4c776 Engine | tar -x -C "$d/b47"
swiftc -O -D DUCKING_TRAIN_FLUENCY Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/collect-fluency"
python3 Benchmarks/Human/fluency_training.py > "$d/augment.tsv"
for s in calibration swift sim extra varied augment; do
    awk -F '\t' '$2!="" && $6=="gesture"' "$d/$s.tsv" |
        (cd "$d/b47" && "$d/collect-fluency" --rows --cold) > "$d/$s.fluency"
done
root="$PWD"
(cd "$d/b47" && python3 "$root/Training/fluency.py" "$d/english.txt" "$d/fluency.txt" \
    "$d/calibration.fluency" "$d/swift.fluency" "$d/sim.fluency" \
    "$d/extra.fluency" "$d/varied.fluency" "$d/augment.fluency")
git show 5e46d5f:Engine/context.txt | cmp - "$d/fluency.txt"
```

Compare the two releases with their own resources. Each new seed contains 96 predetermined prompts, with 16 repetitions each of fast motion, a pause, a displaced start and a displaced lift. Group on the seventh column for the prompt category and the eighth for motion.

```sh
swiftc -O "$d"/b47/Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/previous"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/updated"
python3 Benchmarks/Human/fluency.py > "$d/everyday.tsv"
python3 Benchmarks/Human/fluency.py --seed 711203 > "$d/second.tsv"
python3 Benchmarks/Human/pair_context.py > "$d/context.tsv"
python3 Benchmarks/Human/brief.py > "$d/paired.tsv"
for s in dev-motion test-motion speed-dev speed-test sample unseen blind everyday second context paired corners confirm; do
    (cd "$d/b47" && "$d/previous" --rows --cold < "$d/$s.tsv" > "$d/old-$s.log")
    "$d/updated" --rows --cold < "$d/$s.tsv" > "$d/new-$s.log"
    grep '^gesture correct' "$d/old-$s.log" "$d/new-$s.log"
done
```

`Tests/SwipeContext.tsv` uses ten selected synthetic examples with the same motion filter as Preference.swift. Each row gives the source set and one-based row, two prefix and target pairs, then the filtered points. The second pairing changes only the prefix. These are regression tests selected after evaluation. They do not estimate population accuracy.

## Revisiting a swipe after two more words

This benchmark isolates the local fallback used by Review. Each case keeps one uncertain swipe and holds the surrounding words fixed. The left context has up to two words and the right context has one or two words. For recorded data, accept a following row only when its prompt prefix equals the last two words of the current prompt so far. A missing row or sentence boundary breaks the chain. For synthetic data, take the continuation directly from the source sentence. Both releases receive the same fixed context, including a typed prefix outside the uncertain swipe. The older scorer only uses preceding words within its swipe window.

Use the training ranges from [Regenerate the weights](#regenerate-the-weights), the CC0 English sentences from [word context](#regenerate-the-word-context-network-and-swipe-vocabulary) and the existing motion replays. The older training rows lack timestamps, so the generator interpolates time uniformly. Public evaluation retains the recorded timestamps. Use an absolute path for `d`.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
repo="$PWD"
mkdir -p "$d/b48"
git archive 5e46d5f Engine | tar -x -C "$d/b48"
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/capture"
swiftc -O Engine/*.swift Benchmarks/Human/ReviewReplay.swift -o "$d/review"
swiftc -O -D DUCKING_LEGACY_REVIEW "$d"/b48/Engine/*.swift Benchmarks/Human/ReviewReplay.swift -o "$d/before"
python3 Benchmarks/Human/review_training.py --simulate "$d/english.txt" > "$d/synthetic.tsv"
python3 Benchmarks/Human/review_training.py < "$d/train.tsv" > "$d/ordered.tsv"
for s in synthetic ordered; do
    (cd "$d/b48" && "$d/capture" --capture-review --cold < "$d/$s.tsv") > "$d/$s.raw"
done
python3 Benchmarks/Human/review.py "$d/synthetic.raw" --simulated "$d/synthetic.tsv" > "$d/synthetic.prompt"
python3 Benchmarks/Human/review.py "$d/ordered.raw" > "$d/ordered.prompt"
for s in synthetic ordered; do
    (cd "$d/b48" && "$d/review" --train < "$d/$s.prompt") > "$d/$s.features"
done
(cd "$d/b48" && python3 "$repo/Training/reread.py" "$d/reread.txt" "$d/ordered.features" "$d/synthetic.features")
cmp Engine/context.txt "$d/reread.txt"
```

The 60 inputs include six properties of the pair, 18 signals per word and the difference between corresponding signals. When one of the two readings is correct, the training script also reverses their order. If both are wrong, it trains the model to decline the edit. The decision network uses 16 hidden units. The 39,450 training comparisons include 17,073 examples where the alternative was correct.

```sh
for s in dev-motion test-motion; do
    "$d/capture" --capture-review --cold < "$d/$s.tsv" > "$d/$s.raw"
    "$d/capture" --capture-review-pairs --cold < "$d/$s.tsv" > "$d/$s.full"
    python3 Benchmarks/Human/review.py "$d/$s.raw" > "$d/$s.prompt"
    python3 Benchmarks/Human/review.py "$d/$s.full" > "$d/$s.pairs"
    (cd "$d/b48" && "$d/before" < "$d/$s.prompt") > "$d/$s.old"
    "$d/review" < "$d/$s.prompt" > "$d/$s.new"
    "$d/review" < "$d/$s.pairs" > "$d/$s.expanded"
    "$d/review" --timing < "$d/$s.pairs"
    for mode in old new expanded; do
        awk -F '\t' '$3!="_" {if (tolower($3)==$1) good++; else if (tolower($2)==$1) lost++; else wrong++}
            END {print FILENAME, NR, good+0, lost+0, wrong+0}' "$d/$s.$mode"
    done
done
```

The expanded replay also retains a second spelling in the suggestion bar when both spellings have the same path and appear in the trained double-letter table. The neighboring word must support this spelling. Ordinary first-choice ranking at lift is unchanged. This replay omits Apple’s optional generative pass, other uncertain words, cursor actions and the display threshold for the inline suggestion. `bash test.sh` exercises mixed editing and undo. The simulator host checks a delayed suggestion through actual keyboard input.


## Finishing a word after a typing mistake

Use the dev and test TSVs from the [public replay](#public-qwerty-replay) and Python 3.10 or later. The input here is a fragment of a word from each prompt. No gesture, acceptance, or keyboard history is passed to the predictor. The runner asks the same Typing class used by the keyboard for the options beside the literal. Refresh time covers reading the simulated field and updating the predictions, excluding UI rendering and printing.

```sh
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Completions.swift -o "$d/completions"
python3 Benchmarks/Human/completions.py > "$d/fragments"
"$d/completions" < "$d/fragments" > "$d/strip"
python3 Benchmarks/Human/completions.py --score "$d/strip"
for split in dev test; do
    python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" > "$d/fragments"
    "$d/completions" < "$d/fragments" > "$d/strip"
    python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" --score "$d/strip"
done
```

The separate swipe check uses the same seed for each build. The new group contains seven added terms and “kibble”, an existing low-frequency control. Compare the first word on each row. The last three groups check nearby words, more specific words including “subagent”, and short messages including “hi”, “ig” and “if”.

```sh
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/swipes"
python3 Benchmarks/Human/idioms.py > "$d/idioms.tsv"
"$d/swipes" --cold --rows < "$d/idioms.tsv" > "$d/swipe-rows"
paste "$d/idioms.tsv" "$d/swipe-rows" | awk -F '\t' 'NF>12 {n[$7]++; hits[$7]+=($1==$12)} END {for (i in n) print i,hits[i],n[i]}'
```

To reproduce the baseline, use the same runners with the Engine and Shared sources from d349d28. Run the binaries from that checkout so they read its vocabulary and models.

## Ranking continuations after a missed key

Use Python 3.10+, NumPy, Xcode, `english.txt` from [word context](#regenerate-the-word-context-network-and-swipe-vocabulary) and the [public replay](#public-qwerty-replay) TSVs. Train only on public CC0 sentences. The generator varies prefix lengths and positions and includes clean input, a dropped key, a duplicate, a neighboring tap or a swap. The extractor prints the intended word for the offline trainer. It gives the predictor only the two previous words and typed fragment.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
repo="$PWD"
mkdir -p "$d/old" "$d/new"
git archive e645de6 Engine Shared | tar -x -C "$d/old"
cp -R Engine Shared "$d/new/"
swiftc -O -D DUCKING_TRAIN_COMPLETION Engine/*.swift Training/CompletionFeatures.swift -o "$d/collect"
python3 Training/finish.py --simulate "$d/english.txt" > "$d/finish.tsv"
(cd "$d/old" && "$d/collect" < "$d/finish.tsv" > "$d/finish.features")
python3 Training/finish.py --features "$d/finish.features" --output "$d/new/Engine/context.txt"
```

The 47 features consist of five input and ranking signals, 14 measurements per candidate and 14 differences. They include the kind of slip, frequency, pair evidence, class association and neural language score. The small decision network compares up to eight longer completions with the second suggestion. A higher threshold protects matching prefixes. The leading choice and the literal stay in place.

```sh
for v in old new; do
    (cd "$d/$v" && swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift \
      "$repo/Benchmarks/Human/Completions.swift" -o "$d/$v/strip")
done
for split in dev test; do
    for flag in '' '--varied'; do
        python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" $flag > "$d/fragments"
        for v in old new; do
            (cd "$d/$v" && ./strip < "$d/fragments" > "$d/$v/results")
        done
        python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" $flag \
            --baseline "$d/old/results" --score "$d/new/results"
    done
done
```

The default test is unchanged from [Build 50](#finishing-a-word-after-a-typing-mistake). The varied test gives each word a random prefix length and drops a random interior key, with an equal number of correct taps in the control. Training and testing use different sources.

## Choosing the highlighted suggestion

Use the same environment, training sentences and public replay files as in the previous section. Build 53 adds one comparison between the two suggestions already on screen. The 60 inputs are three fragment measurements, 19 measurements per word and the 19 differences. In addition to the continuation features, they cover a one-edit repair, matching endpoints, topic vocabulary and conversational frequency. The extractor skips protected input. Only the trainer sees which word is correct.

```sh
repo="$PWD"
mkdir -p "$d/base53"
git archive fc06894 Engine Shared | tar -x -C "$d/base53"
swiftc -O -D DUCKING_TRAIN_PRIORITY Engine/*.swift Training/CompletionFeatures.swift -o "$d/compare"
python3 Training/finish.py --simulate "$d/english.txt" > "$d/sentences"
python3 Training/priority.py --simulate > "$d/supplement"
for sample in sentences supplement; do
    (cd "$d/base53" && "$d/compare" < "$d/$sample" > "$d/$sample.features")
done
python3 Training/priority.py --output "$d/priority.txt" "$d/sentences.features" "$d/supplement.features"
```

The shipped model is in `Engine/context.txt`. To evaluate a new fit, use the generated file in a separate checkout. Run the comparisons below from the checkout to evaluate. The benchmark verifies that all three words on screen are preserved, including the literal. A full correct word is never a target for highlighting its own literal. For those rows, inspect changes and new highlights instead of the hit count.

```sh
(cd "$d/base53" && swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift \
    "$repo/Benchmarks/Human/Completions.swift" -o "$d/before")
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Completions.swift -o "$d/after"
for split in dev test; do
    for flag in '' '--varied' '--complete'; do
        python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" $flag > "$d/inputs"
        (cd "$d/base53" && "$d/before" --highlight < "$d/inputs" > "$d/earlier")
        "$d/after" --highlight < "$d/inputs" > "$d/later"
        python3 Benchmarks/Human/completions.py --prompts "$d/$split.tsv" $flag --highlight \
            --baseline "$d/earlier" --score "$d/later"
    done
done
```

## Short swipes with a shifted start or lift

Use the public training motion blocks from [Short swipe recognition](#short-swipe-recognition), the English sentence file from [Short swipe alternatives](#short-swipe-alternatives) and the public replay files from [Reading key sequences](#reading-key-sequences). The feature collector gives the decoder the motion and prior words only. The training program reads the target after the prediction. Use only public or synthetic input with this offline collector.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
repo="$PWD"
mkdir -p "$d/base54"
git archive 4c46c84 Engine | tar -x -C "$d/base54"
python3 Training/brief.py --simulate "$d/english.txt" > "$d/natural.tsv"
python3 Training/drift.py --simulate "$d/natural.tsv" > "$d/offset.tsv"
swiftc -O -D DUCKING_TRAIN_DRIFT Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/drift"
for sample in calibration natural offset; do
    awk -F '\t' 'length($1)>=2 && length($1)<=5' "$d/$sample.tsv" |
        (cd "$d/base54" && "$d/drift" --cold --rows) > "$d/$sample.log"
done
python3 Training/drift.py --fit "$d/fit54.txt" "$d/calibration.log" "$d/natural.log" "$d/offset.log"
```

The additional 12-unit network reads 82 features. It compares up to two common words missing from all three suggestions with the current winner. The features include the existing 50 pairwise signals, seven scores each for the winner, candidate and displaced suggestion, seven differences and four measures of fit and context. The model, stored under `drift` in `Engine/context.txt`, needs stronger support to change the insertion than to offer the third suggestion.

```sh
(cd "$d/base54" && swiftc -O Engine/*.swift "$repo/Benchmarks/Human/Preference.swift" -o "$d/before54")
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/after54"
python3 Benchmarks/Human/landing.py > "$d/landing.tsv"
python3 Benchmarks/Human/landing.py --seed 315786 > "$d/extra54.tsv"
python3 Benchmarks/Human/brief.py > "$d/paired.tsv"
python3 Benchmarks/Human/brief.py --seed 632147 > "$d/repeatbrief.tsv"
for sample in landing extra54 paired repeatbrief dev test sample blind; do
    (cd "$d/base54" && "$d/before54" --cold --rows < "$d/$sample.tsv") > "$d/before-$sample"
    "$d/after54" --cold --rows < "$d/$sample.tsv" > "$d/after-$sample"
    echo "$sample"
    grep '^gesture correct' "$d/before-$sample" "$d/after-$sample"
done
```

The landing generator fixes 48 prompts before drawing 32 paths each. Every path gets a baseline, a shifted start and a shifted end. Columns seven and eight identify the prompt group and motion. Both simulations and the development replay informed tuning. The `landing`, `extra` and `repeatbrief` fixtures in `Tests/SwipeContext.tsv` use one-based rows from landing, extra54 and repeatbrief with the same sub-point filter as the replay runner. Each test reuses the exact motion with a different prefix. The two weaker recovery cases in `Tests/main.swift` check the alternative without accepting it.

For decoder timings, use the first 4,000 multi-letter gestures of the development split. Run each version three times and compare the median of each reported percentile.

```sh
awk -F '\t' '$6 == "gesture" {print; if (++n == 4000) exit}' "$d/dev.tsv" > "$d/latency.tsv"
for version in before54 after54 after54 before54 before54 after54; do
    dir="$repo"
    if [ "$version" = before54 ]; then dir="$d/base54"; fi
    echo "$version"
    (cd "$dir" && "$d/$version" --cold < "$d/latency.tsv") | tail -1
done
```

## Comparing neighboring keys

This experiment compares two candidates already in the top three. For “in” and “on” the N provides a reference point for how far the thumb drifted near I and O. For “has” and “had” it uses the approach through H and A to interpret the lift near S and D. The eight-unit network reads 28 motion features. Training includes “us” and “is” and “if” and “of” for more examples of lateral drift. The keyboard uses the new comparison only for the first two pairs. Exact gestures, saved words and personal swipe corrections bypass it.

Use the four-column training data from [Regenerate the weights](#regenerate-the-weights), calibration gestures from [Short swipe recognition](#short-swipe-recognition) and the English sentence file from [Short swipe alternatives](#short-swipe-alternatives). The offline collector prints motion features before the replay program prints the label. Use Python 3.10 or newer with NumPy.

```sh
export PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MACOSX_DEPLOYMENT_TARGET=26.0
repo="$PWD"
mkdir -p "$d/base55"
git archive f4102d3 Engine | tar -x -C "$d/base55"
awk -F '\t' 'BEGIN{OFS="\t"} {
    n=split($4,a," ")/2; if(n<5)next
    t="0"; for(i=1;i<n;i++)t=t" "($3*i/(n-1))
    print $0,t,"gesture"
}' "$d/train.tsv" > "$d/motion.tsv"
python3 Training/brief.py --simulate "$d/english.txt" > "$d/natural.tsv"
python3 Training/neighbors.py --simulate "$d/english.txt" > "$d/sim55.tsv"
swiftc -O -D DUCKING_TRAIN_NEIGHBORS Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/neighbors"
for sample in calibration motion natural sim55; do
    awk -F '\t' '$1~/^(has|had|in|on|us|is|if|of)$/' "$d/$sample.tsv" |
        "$d/neighbors" --cold --rows > "$d/$sample-55.log"
done
python3 Training/neighbors.py --fit "$d/fit55.txt" "$d/calibration-55.log" "$d/motion-55.log" "$d/natural-55.log" "$d/sim55-55.log"
cmp "$d/fit55.txt" Engine/context.txt
```

The generator fixes the phrases before drawing each path. It tests both tenses with the same subjects. For the other groups it repeats each gesture after the competing prefix. These reversed examples stress the cost of relying on the prefix. Some combinations are intentionally unnatural. Both seeds informed development. The four new rows in `Tests/SwipeContext.tsv` use one-based row numbers from pairs, unseen and [repeatbrief](#short-swipes-with-a-shifted-start-or-lift).

```sh
(cd "$d/base55" && swiftc -O Engine/*.swift "$repo/Benchmarks/Human/Preference.swift" -o "$d/before55")
swiftc -O Engine/*.swift Benchmarks/Human/Preference.swift -o "$d/after55"
python3 Benchmarks/Human/neighbors.py > "$d/pairs.tsv"
python3 Benchmarks/Human/neighbors.py --seed 634311 > "$d/unseen.tsv"
for sample in pairs unseen; do
    (cd "$d/base55" && "$d/before55" --cold --rows < "$d/$sample.tsv") > "$d/before-$sample"
    "$d/after55" --cold --rows < "$d/$sample.tsv" > "$d/after-$sample"
    python3 Benchmarks/Human/neighbors.py --compare "$d/$sample.tsv" "$d/before-$sample" "$d/after-$sample"
done
```

## Learning a new spelling within a draft

Each synthetic example starts a new field. The first swipe is followed by a simulated correction. Two further swipes target the same spelling with different motion. The next two target nearby familiar words and the last three target short words. The spelling label only enters the model when correcting the first gesture. The replay compares the regular decoder with the extra draft ranking on identical input. It does not simulate editing or touch delivery. The editor and iOS tests exercise those separately.

Use Python 3.11 or newer and the six-column dev and test inputs from [Reading key sequences](#reading-key-sequences). The four-column files from the beginning of this document lack timing.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1
swiftc -O Engine/*.swift Benchmarks/Human/Draft.swift -o "$d/draft"
for seed in 875193 423951 2310468; do
    python3 Benchmarks/Human/draft.py --seed "$seed" | "$d/draft"
done
for split in dev test; do
    python3 Benchmarks/Human/draft.py --recorded "$d/$split.tsv" | "$d/draft"
done
```

The recorded replay groups repeated alphabetic targets of 5–24 characters outside the tap dictionary. The extended swipe vocabulary can already match some of them. Each group uses the first gesture for a simulated correction if it produced a different word and the motion passed the similarity check. All later attempts count toward the totals even if no correction was learned. They may come from different people. Use `--rows` on the Swift runner for the individual choices and the flag indicating whether the correction was learned. Do not use private messages for replay.

## First swipe after a typed name

Use the four-column public training file from [Regenerate the weights](#regenerate-the-weights) and the six-column dev and test exports from [Reading key sequences](#reading-key-sequences). For training, the four-column converter below interpolates the missing timestamps. Install NumPy in the training environment. Use Bash from the repository root and set `d` to the directory containing the three files.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1
set -eo pipefail
swiftc -O -D DUCKING_TRAIN_TYPED Engine/*.swift Benchmarks/Human/Draft.swift -o "$d/collect"
python3 Training/quoted.py | "$d/collect" --typed --rows > "$d/typed-training"
python3 Benchmarks/Human/quoted.py --recorded "$d/train.tsv" |
    "$d/collect" --typed --rows >> "$d/typed-training"
python3 Training/quoted.py --fit "$d/typed-training"
```

The printed intercept and nine coefficients go into `DraftSwipes.weights`. The generator builds new spellings from the on-device vocabulary, then simulates either the new spelling or the familiar word. Public training gestures add harder negative examples. The label is whether the new spelling or the ordinary decoder's first word matches the prompt. Comparisons where neither wins are omitted from fitting. The development set informed the insertion and suggestion thresholds. No names or touch traces go into the weights as lookup entries.

```sh
swiftc -O Engine/*.swift Benchmarks/Human/Draft.swift -o "$d/draft"
for seed in 875193 423951 2310468; do
    python3 Benchmarks/Human/draft.py --seed "$seed" | "$d/draft" --typed
done
for seed in 651242 765891; do
    python3 Benchmarks/Human/quoted.py --seed "$seed" | "$d/draft" --typed
done
for split in dev test; do
    python3 Benchmarks/Human/draft.py --recorded "$d/$split.tsv" | "$d/draft" --typed
    python3 Benchmarks/Human/quoted.py --recorded "$d/$split.tsv" | "$d/draft" --typed
done
```

In `--typed` mode the first row supplies only a hypothetical confirmed spelling. Its path never enters recognition or learning. The recorded positive replay substitutes this action for the first occurrence of a repeated target outside the tap dictionary. The distractor replay instead pairs a real swipe with a fabricated spelling that shares its endpoints. It measures accidental promotions. The hard synthetic pairs include identical key sequences such as “mesage” and “message”. The runner skips groups whose initial spelling is already recognized. An ineligible spelling such as a name with too few distinct letters still counts in the results. Neither acceptance of a spelling nor subsequent corrections are inferred from a real user's edits.

## Identical swipes with and without an apostrophe

Use the CC0 sentences, model regeneration command and verification in [Repeated letters and the next word](#repeated-letters-and-the-next-word). The additional classifier votes use both embedding tables, nearby words and conversational examples. Related pronouns supply extra examples for scarce predicates. Counts at the start of a clause are kept separately. The automatic choice for “its” requires evidence from other pronoun constructions before it can become “it’s”.

The generator fixes 21 pairs of phrases per set. For each pair it makes 32 motions, each repeated exactly for the two different contexts. The editor receives the prefix and the first motion. It receives the continuation as literal keystrokes or a second gesture. Rejections count as misses. A recovery counts only if selecting the displayed suggestion produces the intended text and leaves Undo available.

```sh
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Mixed.swift -o "$d/mixed"
for mode in "" "--check" "--both" "--both --check" "--challenge" "--both --challenge"; do
    python3 Benchmarks/Human/apostrophes.py $mode | "$d/mixed"
done
for split in dev test; do
    python3 Benchmarks/Human/apostrophes.py --recorded < "$d/$split-motion.tsv" | "$d/mixed"
done
```

Run the loop in Bash. For the baseline, use the same runner with Engine and Shared from `532d3df` and run from that checkout so it reads the corresponding resources. Use `--rows` on the executable for individual results. The synthetic prompts overlap the training examples. The second set varies the phrases and seeds and was used during development. The challenge set was added after freezing Build 62 and uses additional phrases and seeds.

The recorded control requires the original prompt order from `prepare.py --intent`. It preserves the physical stroke and checks that the next row has the expected history before tapping its target word. All qualifying first words in these files use plain spellings. This measures unwanted changes to ordinary words. It cannot establish recall for human attempts at contractions.

## Transferring evidence between grammatical constructions

Build 63 fits two regularized classifiers when you run the [spelling model training command](#repeated-letters-and-the-next-word). They use the frozen embeddings, word endings and counts on each side of a word. The training script looks for explicit subjects before auxiliaries, so an inverted question such as “will you” does not supply a positive verb label for “you”. The exported word sets only require membership checks during editing.

Compile Mixed.swift as above and run the following from the repository root. Use the same runner with the Engine directory and Shared sources at `2a41ac6` for the baseline. Run the old executable from that checkout to load the old context file.

```sh
python3 Benchmarks/Human/apostrophes.py --transfer | "$d/mixed" --pairs
python3 Benchmarks/Human/apostrophes.py --transfer --both | "$d/mixed" --pairs
for split in dev test; do
    python3 Benchmarks/Human/apostrophes.py --recorded < "$d/$split-motion.tsv" > "$d/$split-control.tsv"
    "$d/mixed" < "$d/$split-control.tsv"
done
cat "$d/dev-control.tsv" "$d/test-control.tsv" |
    python3 Benchmarks/Human/apostrophes.py --paired-recordings |
    "$d/mixed" --pairs
python3 Benchmarks/Human/apostrophes.py --corpus "$d/english.txt" | "$d/mixed"
```

The transfer set uses different seeds and 21 new phrase pairs. The first version was tested after training. The final comma check and modifier guard were refined afterward. The recorded comparison matches each control stroke to one of those pairs with the same letters. It changes the supplied contexts and intended punctuation while leaving coordinates and timing intact. It does not establish what a participant intended in a conversation. The original controls retain the source prompt history where available.

The paired runner verifies equal first motions. A pair succeeds if both messages are correct immediately or after one offered repair per message. A rejected gesture disqualifies the pair. The corpus check reuses the training sentences with simulated strokes and retains up to 96 characters before a comma boundary. It measures interference with known constructions.

## iOS vocabulary lookup

From the repository root, run the following on a Mac with Xcode installed.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O Engine/*.swift Shared/Typing.swift Benchmarks/Human/SystemVocabulary.swift -o "$TMPDIR/ducking-vocabulary"
"$TMPDIR/ducking-vocabulary"
```

This replay alternates an empty index with 12,000 synthetic spellings and 200 shortcuts. It compares the exact text, visible choices, highlighted word and quoted spelling after every key. It turns off frequency learning to keep both conditions comparable. The first pass warms the engine. The timing includes tapping and reading the bar state in memory. It excludes UIKit, layout, haptics, acquiring the iOS lexicon and the cost of communicating with a host app. The final section accepts and undoes each synthetic expansion.

The simulator host test `testSystemShortcut` requires the English iOS shortcut **omw → On my way!** and Ducking’s default automatic toolbar action. Use a disposable configured simulator. It taps real keys in another app and exercises acceptance, Undo and Space.

## Wide slips at lift

Compare Build 65 with Build 66 using the same dictionaries and the [timing replay](#timing-within-a-swipe). The additional generator integrates a speed profile with varying acceleration, approach speed, curvature, sampling frequency and event jitter. It pairs a delayed slipping press with an intentional swipe that slows before lift. It does not use the recognizer to draw paths.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1
d=$(mktemp -d)
mkdir "$d/base"
git archive 97cf176 Engine | tar -x -C "$d/base"
swiftc -O "$d"/base/Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/base-replay"
swiftc -O Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/current-replay"
for kind in fast release; do
    python3 "Benchmarks/Human/$kind.py" --seed 1375292 > "$d/$kind.tsv"
    python3 "Benchmarks/Human/$kind.py" --seed 1375292 --still > "$d/$kind-still.tsv"
done
python3 Benchmarks/Human/abrupt.py --seed 942177 > "$d/abrupt.tsv"
python3 Benchmarks/Human/modern.py > "$d/modern.tsv"
for set in fast fast-still release release-still abrupt modern; do
    for version in base current; do
        "$d/$version-replay" --rows --top-three < "$d/$set.tsv" > "$d/$version-$set.log"
        grep ' total ' "$d/$version-$set.log"
    done
    diff -u "$d/base-$set.log" "$d/current-$set.log" > "$d/$set.diff" || test "$?" = 1
done
```

For the public controls, follow the 40–270 ms filter in the timing replay. The development seeds were 6523361 for fast and release, and 652071 for the varying-acceleration generator. Check the actual changed rows as well as totals. A lost intentional swipe could otherwise be hidden by a gain elsewhere.

## Inserting a swipe into existing text

Use the `--intent` files from [Tap and swipe intent](#tap-and-swipe-intent). Each trial uses the same motion three times in the production Swift editor with learning disabled. First supply the left context alone, then put a word directly after the cursor, then put an existing space before that same word. The last two passes must yield identical text and alternatives after accounting for the space. If the first choice changes, the original must remain available. Both rejected gestures and gestures with no match count as misses.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Insertion.swift -o "$d/insert"
python3 Benchmarks/Human/mixed.py --check | "$d/insert"
python3 Benchmarks/Human/mixed.py --check --controls | "$d/insert"
python3 Benchmarks/Human/apostrophes.py --transfer | "$d/insert" --pairs
for split in dev test; do
    python3 Benchmarks/Human/mixed.py --recorded "$d/$split-motion.tsv" |
        awk -F '\t' 'length($1)<=6' | "$d/insert" --rows
done
```

For the original synthetic runs omit `--check` and change `--transfer` to `--challenge`. The two versions of each apostrophe pair share one motion. For recorded data the next prompt must confirm the preceding context, including the target. The swipes are real, the cursor placements are simulated and the supplied words are lowercased. A missing prefix can represent a fresh sentence or an unavailable part of the prompt. No next word is supplied during a normal end-of-message swipe.

## Off-center short swipes

Use the prepared public training split, the CC0 English text and the development and test files above. The Swift exporter uses the existing recognizers and prints comparison features before the final short-word decision. The training script fits a ten-unit hidden layer on 88,763 comparisons, including 1,151 where the nearby candidate was correct. Only comparisons with a correct answer on one side contribute. The training set includes shifted public training gestures, simulated phrases, names and intentional shorthand. No device history is used.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1
swiftc -O -j 2 -D DUCKING_TRAIN_COMMON Engine/*.swift Benchmarks/Human/Short.swift -o "$d/export"
awk -F '\t' 'length($1)<=6' "$d/train.tsv" | "$d/export" | gzip -1 > "$d/train.gz"
python3 Training/short_choice.py --simulate "$d/english.txt" | "$d/export" | gzip -1 > "$d/sim.gz"
python3 Training/short_choice.py --shifted < "$d/train.tsv" | "$d/export" | gzip -1 > "$d/shift.gz"
python3 Training/short_choice.py --fit "$d/context.txt" "$d/train.gz" "$d/sim.gz" "$d/shift.gz"
cmp "$d/context.txt" Engine/context.txt
```

For a paired comparison, run each binary with its own Engine directory. Count a first-choice hit when the first space-separated word in column three equals the target in column one. For top three, count any exact match in column three. Rejected gestures stay in the denominator. Use the same comparison for the prepared dev and test TSVs. The paired script varies speed, noise and corners in 30 pairs of phrases. Wide runs add a shared offset and a change of direction near lift. The numbers below are the final additional seeds. Earlier development runs used 623712 and 3927628 for standard motion, 746723 and 4097129 for wide motion. Five regression paths in Tests/SwipeContext.tsv use zero-based indices from seed 746723.

```sh
mkdir -p "$d/old"
git archive 87375e1 Engine | tar -xf - -C "$d/old"
swiftc -O -j 2 "$d"/old/Engine/*.swift Benchmarks/Human/Short.swift -o "$d/before"
swiftc -O -j 2 Engine/*.swift Benchmarks/Human/Short.swift -o "$d/after"
python3 Benchmarks/Human/short_choice.py --seed 27188220 > "$d/regular.tsv"
python3 Benchmarks/Human/short_choice.py --wide --seed 27699412 > "$d/wide.tsv"
python3 Benchmarks/Human/short.py check > "$d/messages-check.tsv"
python3 Benchmarks/Human/modern.py > "$d/current.tsv"
for group in dev test regular wide messages-check current; do
    (cd "$d/old" && "$d/before" < "$d/$group.tsv") > "$d/$group.before"
    "$d/after" < "$d/$group.tsv" > "$d/$group.after"
    for version in before after; do
        awk -F '\t' '{n=split($3,a," "); first+=($1==a[1]); for(i=1;i<=n;i++) if($1==a[i]) {bar++;break}} END {print FILENAME,NR,first,bar}' "$d/$group.$version"
    done
done
```

## Compact turns and fast release slips

Build 73 uses a 12-unit neural classifier at lift. It sees position relative to both ends at fixed fractions of contact time, motion onset, travel, peak step and the area between the stroke and its chord. It only intervenes on late-starting fast slips or sustained compact turns in Balanced mode at a word boundary with one finger. The training data comes from the phase simulator. No user text or coordinates are stored by the classifier.

Run on macOS from the repository root with NumPy installed. The earlier baseline for this change is 534d2e0. In both runs use the same input files, resources and --rows option with Intent.swift.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1
d=$(mktemp -d)
swiftc -O -j 2 -D DUCKING_TRAIN_TRAJECTORY Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/features"
python3 Training/phase.py --simulate | "$d/features" | python3 Training/trajectory.py > "$d/weights.swift"
grep -A14 'private static let trajectoryBias' Engine/Personal.swift | diff - "$d/weights.swift"
swiftc -O -j 2 Engine/*.swift Benchmarks/Human/Intent.swift -o "$d/intent"
swiftc -O -j 2 Engine/*.swift Benchmarks/{ThumbReplay,Specificity}.swift -o "$d/traces"
for seed in 7393 58217 49001 315207; do
    "$d/traces" "$seed" --motion | "$d/intent" --rows > "$d/$seed.rows"
done
for split in dev check; do
    python3 Benchmarks/Human/intent.py "$split" | "$d/intent" --rows > "$d/$split.rows"
done
python3 Benchmarks/Human/fast.py --seed 729691 | "$d/intent" --rows > "$d/fast.rows"
python3 Benchmarks/Human/release.py --seed 133157 | "$d/intent" --rows > "$d/release.rows"
python3 Benchmarks/Human/release.py --seed 715381 --still | "$d/intent" --rows > "$d/still.rows"
python3 Benchmarks/Human/fast.py --seed 96384 --still | "$d/intent" --rows > "$d/fast-still.rows"
python3 Benchmarks/Human/fast.py --seed 486513 | "$d/intent" --rows > "$d/fast-fresh.rows"
```

For public contacts use the --intent converter in [Tap and swipe intent](#tap-and-swipe-intent). One-letter prompts are only proxies for taps. Some of the baseline misses were used to refine the thresholds, including three public test swipes, so all public comparisons here are regression checks. The second two specificity seeds and final fast seed above are fresh draws of the same prompts.

## Later sentence context

Use the CC0 English file described in the word-context training instructions. The new network shares the IDs of the existing vocabulary. It trains on the first two left words nearest the swipe and three words to its right, with partial context masking. Training/window.py holds out sentence groups *before* generating overlapping examples. Existing vocabulary and older models have seen the corpus. This split tests the new component.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 PYTHONDONTWRITEBYTECODE=1 VECLIB_MAXIMUM_THREADS=1
# Set d to a working directory containing english.txt
for part in dev test train; do
    python3 Training/window.py "$d/english.txt" "$d/$part.window" "$part"
done
# train.window contains the full JSON asset including the trained window.
swiftc -O -j 2 Engine/*.swift Benchmarks/{ThumbReplay,Human/Window}.swift -o "$d/window"
for part in dev test; do
    "$d/window" --capture < "$d/$part.window" > "$d/$part.candidates"
done
"$d/window" --capture --fresh < "$d/test.window" > "$d/fresh.candidates"
for part in dev test fresh; do
    "$d/window" < "$d/$part.candidates" > "$d/$part.results"
    "$d/window" --timing < "$d/$part.candidates"
    awk -F '\t' '$5!="_" {old++; hit+=tolower($5)==$1} $6!="_" {new++; extra+=tolower($6)==$1} END {print NR, "rows, previous correct/total", hit, old, "additional correct/total", extra, new}' "$d/$part.results"
done
```

Capture simulates an offset thumb swipe on the target at a word boundary, retains only close calls from reviewChoices and keeps the neighbors fixed. It does not insert the target into the alternatives. Columns are target, left context, right context, close candidates, previous review and additional review. An underscore means no offer. The original reviewer uses the two nearest following words. The new reviewer can suggest one only when no prior three-word suggestion cleared its threshold. The production UI adds field, text, existing suggestion and personalization checks. These are proposal counts with fixed continuations, not automatic edits or end-to-end typing rates. Fresh repeats the same text with different strokes.

## Repeated names in the same draft

Compile the same harness from this checkout against both sets of sources. Set `base` to a checkout of c6668cd and `d` to a working directory containing the four-column FUTO test file from the preparation step. The recorded input uses evenly spaced samples. Keep the input order. The generator creates a competing spelling for each usable recording.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
h="$PWD/Benchmarks/Human/Repeated.swift"
for tag in before after; do
    root=$PWD
    if [ "$tag" = before ]; then root=$base; fi
    (cd "$root" && swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift "$h" -o "$d/$tag")
done
python3 Benchmarks/Human/draft.py --seed 723985 > "$d/repeat.draft"
python3 Benchmarks/Human/draft.py --seed 480251 > "$d/repeat.new"
python3 Benchmarks/Human/quoted.py --seed 723985 > "$d/repeat.quoted"
awk -F '\t' 'length($1)>=5 && length($1)<=13 && ++n<=3200' "$d/test.tsv" > "$d/first"
awk -F '\t' 'length($1)>=5 && length($1)<=13 && ++n>3200 && n<=6400' "$d/test.tsv" > "$d/second"
python3 Benchmarks/Human/quoted.py --seed 923811 --recorded "$d/first" > "$d/repeat.long"
python3 Benchmarks/Human/quoted.py --seed 982437 --recorded "$d/second" > "$d/repeat.more"
for tag in before after; do
    for group in draft new quoted long more; do
        "$d/$tag" < "$d/repeat.$group" > "$d/$group.$tag"
    done
    "$d/$tag" --once < "$d/repeat.draft" | cut -f1-6 > "$d/once.$tag"
done
cmp "$d/once.before" "$d/once.after"
```

The first row of each trial supplies the spelling to tap. The editor gets no target word as a hint during the swipe. Compare TSV columns 1–4 for equality across builds (group, tapped token, intended swipe, literal prefix preserved). Count column 5 equal to column 3 for first-choice hits and column 3 in the comma-separated column 6 for suggestion hits. Retain rejected gestures and changed prefixes. Column 7 measures the editor's swipe call in nanoseconds.

## Compound taps and mobile typing

Use a checkout of 244f7e7 as `base`, the current project as the working directory, and an absolute scratch directory `d`. Use the same current harness for both engines. On macOS with Python 3.10+ and the training dependencies, run

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
h="$PWD/Benchmarks/Autocorrect.swift"
(cd "$base" && swiftc -O Engine/*.swift "$h" -o "$d/before")
swiftc -O Engine/*.swift "$h" -o "$d/after"
python3 Training/autocorrect.py test > "$d/test.tsv"
python3 Training/autocorrect.py test stress 418529 > "$d/rnd.tsv"
python3 Benchmarks/Human/compound.py --seed 66383 "$d/test.tsv" > "$d/test.motion"
LC_ALL=C awk '/^[a-z]+$/ && length($0)>=6 && length($0)<=15 {print "word\t"$0"\t"$0"\t_"}' /usr/share/dict/words > "$d/english.tsv"
python3 Benchmarks/Human/compound.py --seed 830125 --controls "$d/english.tsv" > "$d/english.motion"
for file in test.tsv rnd.tsv test.motion english.tsv english.motion; do
    for tag in before after; do
        "$d/$tag" < "$d/$file" > "$d/$file.$tag"
    done
    python3 Benchmarks/compare_autocorrect.py "$d/$file.before" "$d/$file.after"
done
```

The stress generator accepts an optional seed. The contact replay takes eligible clean targets from the TSV, moves a key to a neighbor, and either repeats or swaps an independent key. Contact offsets toward the intended key vary from 24% to 49% of the distance. Other taps have clipped Gaussian jitter. The dictionary controls use jitter alone. This tests the decision after key assignment. The host test `KeyboardUITests/testTypedRepairs` exercises actual keyboard taps on a fresh configured simulator.

### Typing37k

Use [MostLime's cleaned Typing37k](https://huggingface.co/datasets/MostLime/typing37k-clean) derived from the [mobile typing study by Palin et al.](https://userinterfaces.aalto.fi/typing37k/). Keep the data locally. The script verifies the file digest and total slot counts.

```sh
curl -fsSL https://huggingface.co/datasets/MostLime/typing37k-clean/resolve/a3ab7394d850a70e7951bf0fafb81b75095e4de9/data/typing37k_clean.jsonl -o "$d/phone.jsonl"
python3 Benchmarks/Human/mobile.py "$d/phone.jsonl" > "$d/mobile.tsv"
for tag in before after; do
    "$d/$tag" < "$d/mobile.tsv" > "$d/mobile.$tag"
done
python3 Benchmarks/Human/mobile.py "$d/phone.jsonl" "$d/mobile.before" "$d/mobile.after"
```

The scorer drops removed messages, honors alternate answers and weights repeated messages by count. Each distinct typed token and preceding typed word goes to the Swift corrector once, with case preserved and no target. The scoring step uses lowercase output. An unchanged typo is a miss, a wrong replacement of a typo is a misfix, and changing a correct word to an unacceptable one is a false correction. Prompt IDs divisible by five form the development group. Both groups have been inspected and should be treated as regression checks. No corpus examples are used to fit weights. This measures immediate word correction with centered taps and a blank profile. It excludes Apple's spell-check veto, the gesture recognizer, user choices, and multiword or later suggestions.

### Spelling search and two suggested alternatives

For Build 78 use 2cb3f75 as the base and the same benchmark source for both binaries. Run each binary with its own checkout as the working directory so the engine loads the matching resources. Use the commands above to create the input files and compile the binaries, then run

```sh
python3 Training/autocorrect.py test stress 569213 > "$d/check.tsv"
for file in test.tsv rnd.tsv check.tsv test.motion english.tsv english.motion mobile.tsv; do
    (cd "$base" && "$d/before" < "$d/$file" > "$d/$file.before")
    "$d/after" < "$d/$file" > "$d/$file.after"
    if [ "$file" != mobile.tsv ]; then
        python3 Benchmarks/compare_autocorrect.py "$d/$file.before" "$d/$file.after"
    fi
done
python3 Benchmarks/Human/mobile.py "$d/phone.jsonl" "$d/mobile.tsv.before" "$d/mobile.tsv.after"
(cd "$base" && "$d/before" --suggestions < "$d/mobile.tsv" > "$d/bar.before")
"$d/after" --suggestions < "$d/mobile.tsv" > "$d/bar.after"
python3 Benchmarks/Human/mobile.py --suggestions "$d/phone.jsonl" "$d/bar.before" "$d/bar.after"
```

The suggestion replay scores the first two predictor alternatives after removing the literal input. It uses one preceding word and excludes editor formatting, user history, iOS vocabulary and emoji. A hit counts once even when several alternatives are acceptable.

To regenerate the spelling section of the bundled context model, use the pinned million-word source from the longer swipe vocabulary. The generator checks the SHA-256 before reading ranks.

```sh
curl -fsSL https://raw.githubusercontent.com/david47k/top-english-wordlists/b7585f32cee8e140001054ad5b0bbf373245c360/top_english_words_lower_1000000.txt -o "$d/million.txt"
curl -fsSL https://deb.debian.org/debian/pool/main/s/scowl/scowl_2020.12.07.orig.tar.gz -o "$d/scowl.tar.gz"
python3 Training/spelling.py "$d/million.txt" --scowl "$d/scowl.tar.gz" --output "$d/regenerated.txt"
cmp Engine/context.txt "$d/regenerated.txt"
```

The three-letter rank table takes 17,576 bytes. The four-letter spelling table uses one bit per possible sequence, including word boundaries, for 66,431 bytes. Both are serialized as Base64 in the existing context file.

### Partial words and optional contractions

Use 9f04147 as the base when comparing Build 79. The [spelling replay](#spelling-search-and-two-suggested-alternatives) measures how often the expected word appears when the user finishes a typo. Check for displaced completions separately as follows.

```sh
python3 Benchmarks/Human/mobile.py --prefixes "$d/phone.jsonl" > "$d/prefixes.tsv"
(cd "$base" && "$d/before" --suggestions < "$d/prefixes.tsv" > "$d/prefixes.before")
"$d/after" --suggestions < "$d/prefixes.tsv" > "$d/prefixes.after"
python3 Benchmarks/Human/mobile.py --prefixes "$d/phone.jsonl" "$d/prefixes.before" "$d/prefixes.after"
```

This replays every nonempty proper prefix of each correctly typed alphabetic word with its preceding typed word. It excludes contractions containing punctuation. Each correct full word supplies its own completion target. Repeated observations are weighted by count. A lost hit means that the target was in one of the two alternatives before and is absent from both afterward. The simulator test `KeyboardUITests/testSuggestedContraction` covers an explicit choice and Delete. The engine suite covers repeated choices, relaunch, the learning toggle and overrides.

### Short tapped words

For Build 80, use d3631ae as the baseline. Compile each version with its own checkout of Benchmarks/Autocorrect.swift and run it in its own working directory. The newer suggestion path takes tap coordinates. Reuse the [mobile and synthetic replays](#compound-taps-and-mobile-typing) above. Use the [CC0 English sentences](#regenerate-the-word-context-network-and-swipe-vocabulary) and the [pinned word ranks](#spelling-search-and-two-suggested-alternatives) to reproduce both updates from the checked-in model.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 VECLIB_MAXIMUM_THREADS=1
(cd "$base" && swiftc -O Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/before")
swiftc -O Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/after"
swiftc -O -D EXPORT_SHORT_TAPS Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/features"
python3 Training/short_taps.py train "$d/english.txt" | "$d/features" > "$d/candidates"
python3 Training/short_taps.py fit "$d/candidates" --output "$d/refit"
cmp Engine/context.txt "$d/refit"
curl -fsSL https://deb.debian.org/debian/pool/main/s/scowl/scowl_2020.12.07.orig.tar.gz -o "$d/scowl.tar.gz"
python3 Training/spelling.py "$d/million.txt" --scowl "$d/scowl.tar.gz" --output "$d/respell"
cmp Engine/context.txt "$d/respell"

for part in dev test; do
    python3 Training/short_taps.py "$part" "$d/english.txt" > "$d/$part.short"
done
python3 Training/short_taps.py test "$d/english.txt" --seed 721901 > "$d/second.short"
LC_ALL=C awk '/^[a-z]+$/ && length($0)>=3 && length($0)<=5 {print "short\t"$0"\t"$0"\t_"}' /usr/share/dict/words > "$d/dict.short"
python3 Benchmarks/Human/compound.py --controls --seed 843127 "$d/dict.short" > "$d/jitter.short"
for f in dev test second dict jitter; do
    (cd "$base" && "$d/before" < "$d/$f.short" > "$d/$f.before")
    "$d/after" < "$d/$f.short" > "$d/$f.after"
    python3 Benchmarks/compare_autocorrect.py "$d/$f.before" "$d/$f.after"
done
```

The new scorer uses 54,794 candidate rows. Lowercased sentences are split by hash before sampling. Only the new scorer uses this split. The existing language models can have seen the same sentences. The second seed changes the draws within the same test partition. The simulator test KeyboardUITests/testShortContext checks Space, immediate Delete and pressing Space again.

### Two-key suggestions

Compare Build 81 against 6ede160. Set `base` to that checkout and `d` to an absolute scratch directory. Use the [CC0 English sentences](#regenerate-the-word-context-network-and-swipe-vocabulary) for training. The export uses the same inference inputs as the release predictor. The Python script reads targets only after the Swift candidate list is complete.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 VECLIB_MAXIMUM_THREADS=1
swiftc -O -D EXPORT_TWO_KEYS Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/keys"
python3 Training/two_keys.py train "$d/english.txt" | "$d/keys" --suggestions > "$d/key-features"
python3 Training/two_keys.py fit "$d/key-features" --output "$d/refit"
cmp Engine/context.txt "$d/refit"

(cd "$base" && swiftc -O Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/before")
swiftc -O Engine/*.swift Benchmarks/Autocorrect.swift -o "$d/after"
python3 Training/two_keys.py test "$d/english.txt" > "$d/keys.tsv"
(cd "$base" && "$d/before" --suggestions < "$d/keys.tsv" > "$d/keys.before")
"$d/after" --suggestions < "$d/keys.tsv" > "$d/keys.after"
python3 Benchmarks/Human/compare_two_keys.py "$d/keys.before" "$d/keys.after"
```

Use the [mobile spelling replay](#spelling-search-and-two-suggested-alternatives) and [prefix replay](#partial-words-and-optional-contractions) above for the paired suggestion metrics. Add `--two-keys` to the two mobile scoring commands to isolate inputs of exactly two ASCII letters. Run [adaptive tap areas](#adaptive-tap-areas) with the current harness in each checkout, without PRIOR_TARGETS or --fixed. The synthetic split uses a hash of the lowercased sentence. The two-key model trains on 38,000 prompts, with 12,000 other prompts for evaluation. Both the synthetic evaluation and mobile results informed the ranking policy. Existing context encoders may have seen the same public sentences. KeyboardUITests/testTwoKeyChoice verifies selecting and undoing a repair in a separate host.

### Two errors in one word

For Build 82 compare with db6121a. Use the [compound and mobile commands](#compound-taps-and-mobile-typing) and [prefix replay](#partial-words-and-optional-contractions) with each checkout's own Engine directory. Also run the following from the current checkout with absolute paths `d` for scratch space and `base` for the older checkout. Prepare the [CC0 English sentences](#regenerate-the-word-context-network-and-swipe-vocabulary) as above.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
for seed in 593617 138207 981663 722054 395132 823079; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/$seed.tsv"
    (cd "$base" && "$d/before" < "$d/$seed.tsv" > "$d/$seed.before")
    "$d/after" < "$d/$seed.tsv" > "$d/$seed.after"
    python3 Benchmarks/compare_autocorrect.py "$d/$seed.before" "$d/$seed.after"
done
awk -F '\t' '$1=="compound" && $3~/^[a-z]+$/' "$d/test.tsv" > "$d/space.tsv"
h="$PWD/Benchmarks/Human/Space.swift"
(cd "$base" && swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift "$h" -o "$d/oldEditor")
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift "$h" -o "$d/newEditor"
(cd "$base" && "$d/oldEditor" < "$d/space.tsv" > "$d/space.before")
"$d/newEditor" < "$d/space.tsv" > "$d/space.after"
for f in before after; do
    awk -F '\t' '{n++; fixes+=($2==$5); wrong+=($5!=$2 && $5!=$3); failed+=($7=="false"); mismatch+=($5!=$3 && $5!=$6)} END{print n,fixes,wrong,failed,mismatch}' "$d/space.$f"
done
```

The generator samples two positions in a six to thirteen letter target before applying neighboring taps, omissions, repeats, extra adjacent keys or swaps. It retains the preceding word and an unchanged control. Two physical events can sometimes reduce to one edit. The edge group changes at least one endpoint. The final seed (823079) uses a new draw from the same sentence source after freezing both executables. Earlier seeds informed development. The mobile corpus did not supply spelling rules or targets to this search.

Space.swift checks the editor's center suggestion, automatic replacement and immediate Delete followed by Space. Results append the committed word, center preview and a Boolean for restoring and keeping the original. Each row resets touch learning and preferences. This replay uses lowercase input, simulated taps and no system vocabulary. KeyboardUITests/testCompoundTyping exercises the installed keyboard in a separate simulator app.

### Automatic sentence capitalization

Compare Build 83 with c62106c. Compile both editors with the current Space.swift using the [two-error instructions](#two-errors-in-one-word). Use the same test.tsv, English dictionary inputs and motion files from [compound taps](#compound-taps-and-mobile-typing). Set `mobile` to the pinned Typing37k-clean JSONL and prepare the CC0 English sentences as above.

```sh
LC_ALL=C awk -F '\t' 'BEGIN{OFS="\t"} $3~/^[a-z]+$/ {print $1,$2,$3,"_"}' "$d/test.tsv" > "$d/start"
python3 Benchmarks/Human/mobile.py --openings "$mobile" > "$d/mobile.start"
for seed in 823079 831239 835891; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" |
        awk -F '\t' 'BEGIN{OFS="\t"} $1!="clean" {print $1,$2,$3,"_"}' > "$d/start.$seed"
done
{
    LC_ALL=C awk '/^[A-Z][a-z]+$/ && length($0)>=6 && length($0)<=14 {print "name\t"tolower($0)"\t"tolower($0)"\t_"}' /usr/share/dict/words
    cat "$d/english.tsv"
    sed 's/^word/motion/' "$d/english.motion"
} | python3 Benchmarks/Human/openings.py --controls > "$d/controls"
for editor in oldEditor newEditor; do
    "$d/$editor" --manual < "$d/start" > "$d/manual.$editor"
    for f in start mobile.start start.823079 start.831239 start.835891 controls; do
        "$d/$editor" --sentence < "$d/$f" > "$d/$f.$editor"
    done
done
cmp "$d/manual.oldEditor" "$d/manual.newEditor"
for f in start start.823079 start.831239 start.835891 controls; do
    python3 Benchmarks/Human/openings.py "$d/$f.oldEditor" "$d/$f.newEditor"
done
python3 Benchmarks/Human/mobile.py --openings "$mobile" "$d/mobile.start.oldEditor" "$d/mobile.start.newEditor"
```

Every row starts with an empty document. The editor gets lowercase taps. In sentence mode the editor raises Shift, while manual mode explicitly taps Shift with automatic capitalization disabled. Spelling accuracy ignores case. The comparator separately checks capitalization, the exact center preview of changed repairs and undo followed by Space. Mobile rows use only the first word of each retained prompt when the typed word has an initial capital followed by lowercase ASCII letters. Counts are weighted by prompt frequency. Original touch coordinates and the way each participant activated Shift are unknown.

The control filter uses the existing four-letter window table, independent of either editor's output. It selects all words with at least one unobserved sequence, a prerequisite for the added correction path. The name group uses capitalized dictionary entries and includes words other than personal names. The first two draws and spelling controls informed safeguards. Seed 835891 was replayed after freezing the candidate. All three use simulated taps. KeyboardUITests/testAutomaticInitial also checks the installed keyboard with actual capitalization in a separate app.

### First and last letter errors

Compare Build 84 with 2b2e23e using the same Space.swift harness for both. Set `d` to an absolute scratch directory, use the CC0 English sentences from [compound taps](#compound-taps-and-mobile-typing) and set `mobile` to the pinned Typing37k-clean JSONL.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 VECLIB_MAXIMUM_THREADS=1
mkdir -p "$d/83"
git archive 2b2e23e Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/83" -xf -
swiftc -O -j 2 "$d/83"/Engine/*.swift "$d/83"/Shared/*.swift Benchmarks/Human/Space.swift -o "$d/oldEditor"
swiftc -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Space.swift -o "$d/newEditor"
for seed in 845513 846187; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/end.$seed"
    for editor in oldEditor newEditor; do
        "$d/$editor" --record-taps < "$d/end.$seed" > "$d/end.$seed.$editor"
    done
    python3 Benchmarks/Human/openings.py --contextual "$d/end.$seed.oldEditor" "$d/end.$seed.newEditor"
done
python3 Benchmarks/Human/mobile.py --contextual "$mobile" > "$d/contextual"
awk 'NR%5==1' "$d/contextual" > "$d/timing"
for editor in oldEditor newEditor; do
    "$d/$editor" < "$d/contextual" > "$d/contextual.$editor"
done
python3 Benchmarks/Human/mobile.py --contextual "$mobile" "$d/contextual.oldEditor" "$d/contextual.newEditor"
for editor in oldEditor newEditor newEditor oldEditor; do
    "$d/$editor" --timing < "$d/timing" > /dev/null
done
```

The motion generator chooses the intended word and positions before introducing a slip at one end and an independent interior error. Each trial also has a correctly spelled control. Both use simulated coordinates with drift and jitter. Seed 846187 was drawn after freezing the candidate. The editor gets the preceding word when available. It never receives the target. The comparison requires identical text immediately before Space. A wrong replacement changes that text to something other than the target. This separates mistakes at Space from taps the adaptive boundaries already redirected.

The mobile subset includes lowercase ASCII words of 6–14 letters with one preceding typed word. It uses center taps, counts repeated observations and accepts the dataset's alternative spellings. Timing covers only the editor's Space handler. To check capitals, manual Shift and unusual dictionary words, repeat [the sentence-opening tests](#automatic-sentence-capitalization) with the two editors above.

### Double consonants and highlighted suggestions

Compare Build 85 with 7abe90d. Follow [the editor instructions](#first-and-last-letter-errors) with `7abe90d` as the archive revision and the current Space.swift for both builds. The preceding section's `contextual` input uses the pinned mobile file.

```sh
python3 Benchmarks/Human/doubles.py "$d/english.txt" > "$d/doubles"
awk -F '\t' 'BEGIN{OFS="\t"}{print $1,$2,$3,"_"}' "$d/doubles" > "$d/doubles.start"
for editor in oldEditor newEditor; do
    "$d/$editor" < "$d/doubles" > "$d/doubles.$editor"
    "$d/$editor" --sentence < "$d/doubles.start" > "$d/doubles.start.$editor"
    "$d/$editor" --record-highlight < "$d/contextual" > "$d/highlight.$editor"
done
python3 Benchmarks/Human/openings.py --contextual "$d/doubles.oldEditor" "$d/doubles.newEditor"
python3 Benchmarks/Human/openings.py "$d/doubles.start.oldEditor" "$d/doubles.start.newEditor"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" "$d/highlight.oldEditor" "$d/highlight.newEditor"
```

The generator takes the first occurrence of each distinct 6–13 letter word containing a doubled letter in the CC0 English sentences. It generates one missing and one extra tap for each internal double consonant and preserves clean spellings, lengthened vowels, stretched endpoints and runs of four as controls. This deliberately includes words outside the keyboard vocabulary. The opening run uses the same cases with automatic Shift and no previous word.

`--record-highlight` captures the actual highlighted suggestion before Space. The second visible slot may contain a suggestion with no highlight. The mobile report separates correct highlights left unchanged from those followed by a wrong replacement. Measurements replay the shared editor with no iOS spell checker or typing history.

### iOS spelling agreement

Compare Build 86 with c571697. This uses the UIKit checker in the iOS 27.3 simulator. A Mac replay without UIKit cannot exercise this fallback. Use an absolute scratch directory `d`, the pinned mobile file `mobile` and a booted disposable English simulator `id`. The command-line editor does not require enabling the keyboard. The separate host UI test does.

```sh
mkdir -p "$d/85"
git archive c571697 Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/85" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/85"/Engine/*.swift "$d/85"/Shared/*.swift Benchmarks/Human/Space.swift -o "$d/ios85"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Space.swift -o "$d/ios86"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" > "$d/contextual"
python3 Benchmarks/Human/mobile.py --openings "$mobile" > "$d/start"
python3 Benchmarks/Human/spelling_controls.py --dictionary /usr/share/dict/words > "$d/dictionary"
awk 'NR%5==1' "$d/contextual" > "$d/timing"
for seed in 867403 867557; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/new.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/edge.$seed"
done
python3 Benchmarks/Human/spelling_controls.py --inputs "$d"/new.867* "$d"/edge.867* > "$d/holdout"
for tag in 85 86; do
    for f in dictionary holdout contextual; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/start" --record-highlight --sentence > "$d/start.$tag"
done
for f in dictionary holdout; do
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.85" "$d/$f.86"
done
python3 Benchmarks/Human/mobile.py --contextual "$mobile" "$d/contextual.85" "$d/contextual.86"
python3 Benchmarks/Human/mobile.py --openings "$mobile" "$d/start.85" "$d/start.86"
for tag in 85 86 86 85; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/timing" --record-highlight --timing > /dev/null
done
```

The screen enumerates possible edits of frequent words and includes every matching raw spelling from the supplied dictionary or replay. It deliberately includes more substitutions than the keyboard permits. No intended word is used for filtering replay rows. Seeds 867152 and 867241 informed development. The final two draws were generated after freezing the candidate. Use the same English text and [motion generator](#first-and-last-letter-errors) as above.

The mobile scorer distinguishes the second displayed option from the actively highlighted option. A quoted literal can have a visible alternative without an active highlight. Both columns are captured before Space. User-learned spellings, locale and OS version can change UIKit decisions. The mobile data is weighted by occurrence, and the shared editor uses simulated taps. The iOS host test `testSystemSpellingAgreement` exercises corrections and undo in the installed extension.

## Adaptive tap areas

Use the same replay harness with two builds. From the repository root, set `d` to an absolute scratch directory and run

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$d/base"
git archive ad12f5c Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/base" -xf -
swiftc -O -D PRIOR_TARGETS "$d/base"/Engine/*.swift "$d/base"/Shared/*.swift Benchmarks/Human/Targets.swift -o "$d/old"
swiftc -O Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Targets.swift -o "$d/new"
for seed in 39275 212055 492385; do
    for tag in old new; do
        "$d/$tag" "$seed" > "$d/$seed.targets.$tag"
        "$d/$tag" "$seed" --commit > "$d/$seed.commit.$tag"
    done
done
python3 Benchmarks/Human/compare_targets.py "$d"
```

Each seed uses six groups of 700 synthetic words with the same 39.5 × 54 point pitches. The initial profile gets 30 examples per key except in the cold group. Off-center taps have opposing horizontal biases on either side and a vertical offset. The spread group has different horizontal and vertical noise by letter. The overlap flag simulates the old two-thumb bypass. Both versions receive the same points. Nonletter controls are excluded. The first replay measures inserted letters before Space. The second starts over, presses Space after each word and allows continuing personalization. Each group receives a new calibration. No user data or physical phone measurements are included.

To compare the adaptive switch in the same build, compile the current harness as above, then run

```sh
for seed in 39275 212055 492385; do
    "$d/new" "$seed" --fixed > "$d/$seed.targets.old"
    "$d/new" "$seed" > "$d/$seed.targets.new"
    "$d/new" "$seed" --fixed --commit > "$d/$seed.commit.old"
    "$d/new" "$seed" --commit > "$d/$seed.commit.new"
done
python3 Benchmarks/Human/compare_targets.py "$d"
```

## Repeated correction choices

Use the simulator, scratch directory and Typing37k-clean file from [iOS spelling agreement](#ios-spelling-agreement). Build 86 is the reference. Both editors use the current replay driver. Each practice row has its own empty correction memory. The driver taps the recorded alternative twice in independent fields, verifies both insertions and tests Space in a third field. Delete must restore the original spelling and a second Space must leave it alone.

```sh
mkdir -p "$d/86"
git archive 05cb52e Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/86" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/86"/Engine/*.swift "$d/86"/Shared/*.swift Benchmarks/Human/Space.swift -o "$d/ios86"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Space.swift -o "$d/ios87"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" > "$d/contextual"
for tag in 86 87; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/contextual" --record-highlight > "$d/cold.$tag"
done
cmp "$d/cold.86" "$d/cold.87"
awk -F'\t' 'BEGIN{OFS="\t"} $3==$6 && $7~/^[a-z]+$/ && index($7,$3)!=1 && index($3,$7)!=1 { print $1,$2,$3,$4,$7 }' "$d/cold.86" > "$d/picks"
for tag in 86 87; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/picks" --practice --record-highlight > "$d/picks.$tag"
done
python3 Benchmarks/Human/mobile.py --practice "$mobile" "$d/picks.86" "$d/picks.87"
```

The script chooses the center word whenever the reference left the input alone and neither spelling is a prefix of the other. Only the scorer sees the accepted targets. Each distinct input and preceding word counts once. A correct pick must match every recorded intent for that query, with the original absent from all accepted spellings. A valid input must match every recorded intent. Other cases include deliberately wrong picks and mixed intents. This measures learning from explicit choices, separate from unattended accuracy.

## Neighboring keys on first use

Compare against f7c7fbc. Follow [iOS spelling agreement](#ios-spelling-agreement) with that reference, substituting 87 and 88 for the two build numbers. Use the same mobile inputs, simulator setup, context and opening scorers. Use the [English sentence file](#first-and-last-letter-errors) for the following additional replays.

```sh
python3 Benchmarks/Human/spelling_controls.py --neighbors --dictionary /usr/share/dict/words > "$d/neighbors"
for seed in 887419 887883 888127 888451; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/double.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/edge.$seed"
done
python3 Benchmarks/Human/spelling_controls.py --neighbors --inputs "$d"/double.88* "$d"/edge.88* > "$d/competing"
for seed in 883721 888739; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --single-slip --seed "$seed" > "$d/slip.$seed"
done
for f in neighbors competing slip.883721 slip.888739; do
    for tag in 87 88; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.87" "$d/$f.88"
done
```

Each single-slip pair starts with a selected word and its preceding word. Both trials use identical simulated hand bias and tap noise. One internal character in the second trial lands on an adjacent key, up to 0.46 key widths toward the intended center. The screen for compound errors takes only raw spellings within an internal neighboring substitution of the top 12,000 ranked spellings, excluding recognized inputs. The screen never uses the target. Only the matching subset goes through the editor.

Seed 883721 and the earlier compound inputs from Build 86 informed development. The other five seeds were held out. Test the installed extension using `testNeighboringKeyRepair` on a fresh keyboard fixture.

## Missing letters on Space

Use the simulator, mobile dataset, and compilation steps from [iOS spelling agreement](#ios-spelling-agreement) with reference ae431df. Call the two executables `ios95` and `ios96`. Score the contextual and opening mobile inputs as in that section. Use the same English sentences as in [neighboring keys on first use](#neighboring-keys-on-first-use).

```sh
python3 Benchmarks/Human/spelling_controls.py --omit --dictionary /usr/share/dict/words > "$d/dict96"
for seed in 962131 963251; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --omit --seed "$seed" > "$d/omit.$seed"
done
for seed in 887419 887883 888127 888451 963007 963047 963109 963113; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/double.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --endpoint-motion --seed "$seed" > "$d/edge.$seed"
done
for prefix in 88 963; do
    python3 Benchmarks/Human/spelling_controls.py --omit --inputs "$d"/double."$prefix"* "$d"/edge."$prefix"* > "$d/mixed.$prefix"
done
for f in dict96 omit.962131 omit.963251 mixed.88 mixed.963; do
    for tag in 95 96; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.95" "$d/$f.96"
done
```

Each omission pair keeps the previous word, the hand bias, and all other tap coordinates identical. The generator selects an internal position uniformly from a 7–13 letter target and drops that contact. The dictionary and compound screens include unranked spellings obtainable by dropping one internal contact from a top 12,000 word. These screens use only the raw input. Both include potential cases that the implementation excludes. The seeds starting with 963 were drawn after freezing the candidate. They are fresh trials from the same sentence pool and may repeat words seen during development.

Run `testMissingKeyRepair` on the installed keyboard for an independent test through the host text field.

## Uncommon typed spellings

Follow [iOS spelling agreement](#ios-spelling-agreement) with reference 8cf87ef and executables `ios96` and `ios97`. Replay the contextual and sentence-opening mobile data as in that section. Reuse the two paired omission files from [missing letters on Space](#missing-letters-on-space) and the same English sentences. Use an empty scratch directory for the numbered motion files.

```sh
python3 Benchmarks/Human/extended.py --dictionary /usr/share/dict/words > "$d/webster"
python3 Benchmarks/Human/extended.py --sentences "$d/english.txt" > "$d/natural"
for seed in 887419 887883 888127 888451 963007 963047 963109 963113 970337 970463 970613 970687; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/double.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/edge.$seed"
done
for seed in 970337 970463 970613 970687; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --omit > "$d/missed.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --single-slip > "$d/slip.$seed"
done
for prefix in 88 963; do
    python3 Benchmarks/Human/extended.py --inputs "$d"/double."$prefix"* "$d"/edge."$prefix"* > "$d/ext.$prefix"
done
python3 Benchmarks/Human/extended.py --inputs "$d"/*.970* > "$d/fresh"
for f in webster natural ext.88 ext.963 fresh omit.962131 omit.963251; do
    for tag in 96 97; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.96" "$d/$f.97"
done
```

The controls intersect the shipped packed vocabulary with lowercase dictionary entries or words from public English sentences. Dictionary entries follow “the”. Sentence entries use the first observed preceding word for each distinct spelling, including empty context. These deliberately stress uncommon words and contain some historical spellings. The compound and mixed replays filter by the raw spelling alone. Seeds beginning with 970 were drawn after choosing the spelling rule. All simulations draw from the same sentence pool and may share words. The installed keyboard test `testExtendedSpelling` also exercises explicit selection and Delete, which these Space replays skip. Use `testExtendedPractice` on a fresh keyboard to check two explicit picks followed by automatic correction, rejection and a new field. For a larger learning comparison, repeat [the selection replay](#repeated-correction-choices) with the same two executables, forming the pick file from the unmodified Build 96 contextual run.

## Missing letters in uncommon spellings

Use [uncommon typed spellings](#uncommon-typed-spellings) with reference 42e7d8f and executables `ios97` and `ios98`. Repeat the same mobile, vocabulary and simulated typing runs. To enumerate ambiguous spellings and sample additional motion, run the following in the same scratch setup.

```sh
python3 Benchmarks/Human/extended.py --omissions > "$d/printed"
for seed in 980337 980463 980613 980687; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/double.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/edge.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --omit > "$d/missed.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --single-slip > "$d/slip.$seed"
done
python3 Benchmarks/Human/extended.py --inputs "$d"/*.980* > "$d/extra"
for f in printed extra; do
    for tag in 97 98; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.97" "$d/$f.98"
done
```

The enumeration drops an internal letter from an 8–15 letter word among the top 12,000, leaving at least two letters on each side. It keeps only spellings found in the extended vocabulary. Every query follows “the”. The assumed target comes from the generator, and a real writer could mean the shorter spelling. The motion sample uses fresh seeds on the same sentences as earlier runs. Only the raw input spelling determines inclusion. Run `testPrintedOmission` on a fresh installed keyboard for the interaction with Delete, a quoted spelling and a later field.

The mobile scorer also counts unchanged inputs for which the highlight differs by one substitution. It separately reports potential repairs, changes to valid inputs and wrong replacements of typos. For timing, take every fifth row of the generated contextual file starting at row one. Run the resulting 3,722 rows with the same flags in order 97, 98, 98, 97, 98, 97, 97, 98. Compare the medians of each build’s four reported percentiles.

## Single neighboring substitutions

Compare against 20d26f9. Use [iOS spelling agreement](#ios-spelling-agreement) with executables `ios98` and `ios99` for the mobile and sentence-opening runs. Repeat the [neighboring-key controls](#neighboring-keys-on-first-use) and [omission pairs](#missing-letters-on-space). To prepare additional inputs, use the same public English sentences in an empty scratch directory.

```sh
for seed in 992463 993067; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --single-slip > "$d/slip.$seed"
done
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 993031 --edge-slip > "$d/edge-slip"
for seed in 991733 991859 991883 991919; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --compound-motion > "$d/compound-motion.$seed"
done
for seed in 980337 980463 980613 980687; do
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" > "$d/double.$seed"
    python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --endpoint-motion > "$d/edge.$seed"
done
for seed in 992123 992227 992341 992429 994017 994063 994131 994223; do
    for mode in compound-motion endpoint-motion; do
        python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --"$mode" > "$d/$mode.$seed"
    done
done
python3 Benchmarks/Human/spelling_controls.py --all-neighbors --inputs "$d"/compound-motion.991* "$d"/double.980* "$d"/edge.980* > "$d/stress"
for group in 992 994; do
    python3 Benchmarks/Human/spelling_controls.py --all-neighbors --inputs "$d"/*motion."$group"* > "$d/stress.$group"
done
python3 Benchmarks/Human/spelling_controls.py --all-neighbors --dictionary /usr/share/dict/words > "$d/centered"
for f in slip.992463 slip.993067 edge-slip stress stress.992 stress.994 centered boundary; do
    if test "$f" = boundary; then
        python3 Benchmarks/Human/boundary.py < "$d/centered.98" > "$d/boundary"
    fi
    for tag in 98 99; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.98" "$d/$f.99"
done
```

The single-slip generator reuses the clean word’s noise on a neighboring hit. `--edge-slip` restricts the hit to the first or last position. `--compound-motion` combines an internal slip with a second error at a separate position. The screen uses only the raw spelling. It includes all positions one adjacent substitution from a top 12,000 word and excludes ranked inputs that the fallback already protects. The 994 seeds were generated after the final rule was fixed. The sentences can repeat across samples.

The boundary diagnostic selects only dictionary entries that Build 98 left intact at key centers with a highlighted one-letter alternative. It moves that tap 46% of the way toward the suggested key. Use these exact same coordinates on both builds. Repeat the boundary replay with `--record-taps` in place of `--record-highlight` and omit `--highlight` when scoring to separate changed taps from Space edits. This is a deliberately adversarial test with no frequency weighting. For latency use the alternating order in [missing letters in uncommon spellings](#missing-letters-in-uncommon-spellings) with 98 and 99. Use `testSingleKeySubstitutions` in the installed host on a fresh keyboard.

## Protecting uncommon neighbors

Compare against d127e87 with the [iOS spelling agreement](#ios-spelling-agreement) driver. Compile each editor against its own source and pass its own model path on every run, including [startup](#fresh-process-prediction-startup) and Space timing. The spelling generator checks the SHA-256 digest of each input. The pinned SCOWL archive supplies lowercase English and regional spellings through level 80. Above level 70 a spelling must also occur in the million-word list. Only store pairs with a single adjacent key difference where the alternative is in the direct scorer and outside the first 2,048 spoken and printed words. The spelling list is independent of the test inputs.

Repeat the [single neighboring substitutions](#single-neighboring-substitutions) trials. Reuse the boundary coordinates from Build 98 even when the new editor offers different suggestions. Prepare the extra trials in a clean scratch directory with the same public sentences.

```sh
for seed in 1000111 1000141 1000181 1000211 1000277 1000349 1000403 1000417 1002087; do
    for mode in single-slip edge-slip; do
        python3 Benchmarks/Human/motor.py "$d/english.txt" --"$mode" --seed "$seed" > "$d/$mode.$seed"
    done
done
python3 - "$d" <<'PY'
import json, sys
from pathlib import Path
d = Path(sys.argv[1])
pairs = json.loads(Path("Engine/context.txt").read_text())["spelling"]["neighboringForms"]
names = {pair.split()[0] for pair in pairs}
with (d/"filtered").open("w") as output:
    for path in sorted(d.glob("*-slip.1000*")):
        for line in path.open():
            if line.split("\t")[2] in names:
                output.write(line)
PY
cat "$d/single-slip.1002087" "$d/edge-slip.1002087" > "$d/full"
for f in centered boundary filtered full; do
    for tag in 99 100; do
        root=$PWD
        if test "$tag" = 99; then root="$d/99"; fi
        xcrun simctl spawn "$id" "$d/ios$tag" "$root/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.99" "$d/$f.100"
done
```

Only the 132 matching rows from the first eight seeds were replayed. Use these to examine the cost of protecting ambiguous spellings. Seed 1002087 was generated after tuning and replayed in full. The sentences can overlap. Run `testValidNeighbor` on a fresh installed keyboard to test the actual F/G boundary, the center button and Delete. Run `testSingleKeySubstitutions` with fresh preferences because Delete records a rejection.

The 440 pt host uses a 3.5 pt inset on each side and a 43.3 pt letter pitch. A 44 pt pitch places O about 2.45 pt toward P. To measure the sensitivity of initial letters separately, use Build 100's contextual key-center results with highlights. Select the rows whose middle suggestion changes just the first key to an adjacent letter. Move that tap 7% of the way toward the suggestion. The second command using `initial_contacts.py` restores all untested rows unchanged for frequency weighting.

```sh
python3 Benchmarks/Human/initial_contacts.py "$d/contextual.100" > "$d/initial"
xcrun simctl spawn "$id" "$d/ios100" "$PWD/Engine/model.tsv" "$d/initial" --record-highlight > "$d/initial.100"
python3 Benchmarks/Human/initial_contacts.py "$d/contextual.100" "$d/initial.100" > "$d/merged.100"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" "$d/contextual.100" "$d/merged.100"
```

## Extra taps on Space

Compare with d68c564 using [iOS spelling agreement](#ios-spelling-agreement) for the paired context and automatic Shift trials. Keep the same simulator, resources and spelling checker for both editors. Use the public sentences from [single neighboring substitutions](#single-neighboring-substitutions), its four 991 compound samples and its eight 994 compound and endpoint samples.

```sh
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 1010191 --extra > "$d/extra"
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 1011049 --extra > "$d/unseen"
python3 Benchmarks/Human/spelling_controls.py --extra --dictionary /usr/share/dict/words > "$d/dictExtra"
python3 Benchmarks/Human/spelling_controls.py --extra --inputs "$d"/compound-motion.991* "$d"/*motion.994* > "$d/mixedExtra"
for seed in 1011103 1011157 1011221 1011293; do
    for mode in compound-motion endpoint-motion; do
        python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" --"$mode" > "$d/$mode.$seed"
    done
done
python3 Benchmarks/Human/spelling_controls.py --extra --inputs "$d"/*motion.1011* > "$d/hiddenExtra"
```

For the regional controls use the [pinned SCOWL archive](#spelling-search-and-two-suggested-alternatives) from the spelling resource build. The editor sees only the raw spelling and previous word. The screen selects words seven to fourteen letters long that fall outside the first 12,000 conversational words but enter that group by deleting one letter.

```sh
python3 - "$d/scowl.tar.gz" <<'PY' > "$d/words"
import re, sys, tarfile
with tarfile.open(sys.argv[1], "r:gz") as source:
    for member in source:
        level = re.fullmatch(r"scowl-2020[.]12[.]07/final/(?:english|american|british|canadian|australian)-words[.]([0-9]+)", member.name)
        if level and int(level[1]) <= 80 and member.isfile():
            print(source.extractfile(member).read().decode("latin1"))
PY
python3 Benchmarks/Human/spelling_controls.py --extra --dictionary "$d/words" > "$d/speller"
for f in extra unseen dictExtra speller mixedExtra hiddenExtra; do
    for tag in 100 101; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --timing > "$d/$f.$tag"
    done
    python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$f.100" "$d/$f.101"
done
```

Each clean control uses the same coordinates as its paired error with only the added contact removed. The extra touch repeats the letter or lands on an adjacent key before or after the intended stroke. The second 4,000 pairs and the 1011 compound samples use new seeds after choosing the thresholds. Words and sentences may recur. For latency, repeat the 3,722-line alternating Space test from [missing letters in uncommon spellings](#missing-letters-in-uncommon-spellings). Run `testExtraContacts` and `testTypedRepairs` on a fresh installed keyboard.

To attribute wrong outputs to touch selection or Space, replay the rows that differed from the original keys. Check that the final outputs agree across the two replays. A duplicate means that collapsing a single pair of consecutive identical letters recovers the intended word. The intended word is used only in scoring.

```sh
for f in extra unseen mixedExtra hiddenExtra; do
    awk -F '\t' '$3!=$(NF-2)' "$d/$f.101" > "$d/$f.changed"
    cut -f1-5 "$d/$f.changed" > "$d/$f.keys"
    xcrun simctl spawn "$id" "$d/ios101" "$PWD/Engine/model.tsv" "$d/$f.keys" --record-taps > "$d/$f.trace"
    cut -f1-5,7-9 "$d/$f.changed" > "$d/$f.expected"
    cut -f1-5,7-9 "$d/$f.trace" | cmp - "$d/$f.expected"
    python3 Benchmarks/Human/openings.py --trace "$d/$f.trace"
done
```

## Adaptive duplicate contacts

Follow [iOS spelling agreement](#ios-spelling-agreement) with reference 1c5eb46. Use the current replay driver for both editors, named `ios101` and `ios102`. Keep the mobile runs with `--record-highlight`. Generate the files from [extra taps on Space](#extra-taps-on-space) and use the same English sentences. The following replays record the visible prefix immediately before Space in column six.

```sh
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 102301 --graze > "$d/graze"
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 102509 --mixed-graze > "$d/mixed"
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 102811 --graze > "$d/fresh"
python3 Benchmarks/Human/motor.py "$d/english.txt" --seed 102883 --mixed-graze > "$d/freshMix"
cat "$d/speller" "$d/dictExtra" | sort -u | python3 Benchmarks/Human/duplicate_controls.py | sort -u > "$d/valid"
for f in extra unseen mixedExtra hiddenExtra graze mixed fresh freshMix valid; do
    for tag in 101 102; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-taps > "$d/$f.$tag"
    done
    cut -f1-6 "$d/$f.101" > "$d/before"
    cut -f1-6 "$d/$f.102" | cmp - "$d/before"
    python3 Benchmarks/Human/openings.py --contextual "$d/$f.101" "$d/$f.102"
    paste "$d/$f.101" "$d/$f.102" | awk -F '\t' '
        $8==$2 && $17!=$2 {lost++}
        $7!=$16 && ($16!=$2 || $17!=$2) {wrong++}
        $7!=$16 && $8==$2 {previouslyShown++}
        END {print "lost center",lost+0,"bad change",wrong+0,"already in center",previouslyShown+0}'
done
```

Each extra tap lands 44–49% of the way from a neighboring key toward the intended letter, followed by the intended press. Mixed trials add a separate substitution, omission or swap. Swaps of identical letters leave only a clean control. Seeds 102811 and 102883 were drawn after tuning. Words may recur. Dictionary controls move an existing contact 49% toward an adjacent letter in the same word without inserting a tap. This stresses the boundary between a genuine letter pair and an accidental duplicate.

Time all letters with `--time-letters` and the first Space with `--timing`. Use `--record-highlight` in both groups. Compare medians of the four percentiles for each editor, alternating as in [missing letters in uncommon spellings](#missing-letters-in-uncommon-spellings). Test the installed extension with `testAdaptiveDuplicate`, `testExtraContacts` and `testTypedRepairs` on a fresh simulator clone.

```sh
awk 'NR%5==1' "$d/mobile" > "$d/timing"
awk -F '\t' '$3!=$6' "$d/graze.101" "$d/fresh.101" | cut -f1-5 > "$d/borders"
for f in timing borders; do
    for tag in 101 102 102 101 102 101 101 102; do
        echo "$f $tag"
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --time-letters --timing > /dev/null
    done
done
```

## Spelling search performance

Use the same simulator and input files as [adaptive duplicate contacts](#adaptive-duplicate-contacts). Compare 0d73f4b with the current editor. Keep the same Swift driver for both, using `--record-taps` on the nine contact sets and `--record-highlight` on mobile and start. Add `--sentence` for start. Compare entire output files with `cmp`. Repeat the alternating letter and Space measurements with Xcode builds and other replays finished.

The direct search benchmark uses the 1,693 reassigned contacts in `borders`. Every query uses the original keys and excludes the intended word so the search checks for other plausible readings. It exercises both a single edit with any substitution and two edits with the stricter substitution rule. It measures process CPU time after model loading and input parsing. This is a workload for comparing search costs. It runs both searches on every input regardless of which one the editor would use. Concatenating the driver to a temporary copy gives it file-local access to the search without changing the production API.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0 VECLIB_MAXIMUM_THREADS=1
git show 0d73f4b:Engine/Predictor.swift > "$d/old.swift"
for tag in 102 103; do
    src=Engine/Predictor.swift
    if test "$tag" = 102; then src="$d/old.swift"; fi
    cat "$src" Benchmarks/Human/Rivals.swift > "$d/Predictor$tag.swift"
    swiftc -O -j 2 Engine/Personal.swift Engine/Phrase.swift Engine/Review.swift "$d/Predictor$tag.swift" Benchmarks/ThumbReplay.swift -o "$d/search$tag"
done
for tag in 102 103 103 102 103 102 102 103; do
    echo "$tag"
    "$d/search$tag" < "$d/borders" > "$d/answers$tag"
    if test -e "$d/answers103"; then cmp "$d/answers102" "$d/answers103" || exit 1; fi
done
for tag in 102 103; do
    "$d/search$tag" --swipes > "$d/swipes$tag"
done
cmp "$d/swipes102" "$d/swipes103"
```

Each search output line has one bit per query. Compare the median CPU microseconds across four runs per build and edit budget. The swipe replay uses 32 variations of each phrase in `ThumbReplay.phrases`, propagating the previous prediction. Each output row preserves the ordered alternatives or a blank for no suggestions. Run `bash test.sh` for the independent geometry and weight checks and the full comparison on candidates skipped during the regression suite.

## Scanning spelling candidates

Use [spelling search performance](#spelling-search-performance) with reference 6253b5a and tags 103 and 104. Run the same `Space.swift` driver for both timing builds. Repeat the alternating timing series with the two build labels exchanged and take the median of all eight runs per build. With `--time-letters`, the last tap in each trial contributes to both the letter distribution and the final tap distribution. The latter isolates work triggered when an input first resembles a complete spelling.

Check the first-letter, last-letter and two-end searches separately. Take the first 1,500 words with 7–14 letters from the ranked list. Substitute the key on the right of each endpoint, or the key on the left for the last key of a row. Run each query once allowing the original word as a rival and again excluding it. A true/false pair shows that only the original word was found. Compare all decisions, including the cases where other plausible spellings exist.

```sh
python3 - <<'PY' > "$d/endpoints"
from itertools import islice
from pathlib import Path
import re
rows = ["qwertyuiop","asdfghjkl","zxcvbnm"]
step = {c: row[i+1 if i+1 < len(row) else i-1] for row in rows for i,c in enumerate(row)}
words = Path("Engine/recognized.txt").read_text().splitlines()
for w in islice((w for w in words if re.fullmatch("[a-z]{7,14}", w)), 1500):
    for left,right in [(True,False),(False,True),(True,True)]:
        raw = (step[w[0]] if left else w[0])+w[1:-1]+(step[w[-1]] if right else w[-1])
        for excluded in ["_",w]:
            print("end",excluded,raw,sep="\t")
PY
for tag in search103 search104;do
    "$d/$tag" < "$d/endpoints" > "$d/endpoints.$tag"
done
cmp "$d/endpoints.search103" "$d/endpoints.search104"
python3 - "$d/endpoints.search104" <<'PY'
import sys
for row in open(sys.argv[1]):
    bits=row.strip()
    assert len(bits)==9000
    print([sum(a=="1" and b=="0" for a,b in zip(bits[j::6],bits[j+1::6])) for j in (0,2,4)])
PY
```

## Tap scoring and calibration

Use the [iOS spelling agreement](#ios-spelling-agreement) setup with reference 2e0c352 and the same current `Space.swift` driver for both builds. Prepare the [adaptive duplicate contacts](#adaptive-duplicate-contacts) fixtures and timing files. Compare all nine contact files with `--record-taps`, and both mobile files with `--record-highlight` and the usual `--sentence` flag for openings. Use tags 104 and 105. Repeat the [sustained typing](#sustained-typing) traces with the same two revisions to check suggestions between word boundaries.

The optional calibration uses the app's calibration sequence at 90 ms intervals. Synthetic taps shift right by 0.17 key widths on the left half and left by 0.12 on the right, with a downward offset of 0.06. Each trial starts with the same profile. None of these measurements use saved user data.

```sh
awk -F '\t' '$1=="graze" {print; if (++n==2000) exit}' "$d/graze" > "$d/grazeErrors"
for f in timing borders grazeErrors; do
    for tag in 104 105; do
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight --calibrated > "$d/$f.cal$tag"
    done
    cmp "$d/$f.cal104" "$d/$f.cal105"
done
python3 Benchmarks/Human/mobile.py --contextual --audit-highlights "$mobile" "$d/mobile.104" "$d/mobile.105"
python3 Benchmarks/Human/mobile.py --openings --audit-highlights "$mobile" "$d/start.104" "$d/start.105"
```

Run the alternating timing sequence from [adaptive duplicate contacts](#adaptive-duplicate-contacts) once without calibration and again with `--calibrated`. Use `--time-letters --timing` for both, including the final tap distribution as in [scanning spelling candidates](#scanning-spelling-candidates).

The audit counts weighted occurrences where Space preserved the input and a different suggestion was highlighted. It asks what accepting that suggestion would have done. For typos it counts fixes and wrong replacements. For correct words it separates spoiled words from valid alternatives. A longer word beginning with the full input counts as a completion before testing other edit types.

### Comparing against Build 74

Use the two mobile files above and a separate checkout of the engine and its assets. Build 74 predates `beginSession`. Disable the unused calibration branch in a temporary copy of the driver. Both revisions use the same uncalibrated resets, centered taps, English UIKit spelling and checks of Delete and second Space.

```sh
mkdir -p "$d/b74"
git archive c6668cd Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/b74" -xf -
sed 's/editor.beginSession(settings)/preconditionFailure("Calibration disabled")/' Benchmarks/Human/Space.swift > "$d/b74/Space.swift"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/b74"/Engine/*.swift "$d/b74"/Shared/*.swift "$d/b74/Space.swift" -o "$d/ios74"
xcrun simctl spawn "$id" "$d/ios74" "$d/b74/Engine/model.tsv" "$d/mobile" --record-highlight > "$d/mobile.74"
xcrun simctl spawn "$id" "$d/ios74" "$d/b74/Engine/model.tsv" "$d/start" --record-highlight --sentence > "$d/start.74"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" "$d/mobile.74" "$d/mobile.104" "$d/mobile.105"
python3 Benchmarks/Human/mobile.py --openings "$mobile" "$d/start.74" "$d/start.104" "$d/start.105"
```

## Correcting a selected word

Use the [iOS spelling agreement](#ios-spelling-agreement) setup and the pinned Typing37k data. Compile the current editor with the selection replay enabled. The reference editor uses the standard replay without this flag. Each query first types the word and presses Space. For unchanged results the harness simulates selecting just the word, tapping each available option separately and pressing Delete. Only the scorer sees the expected spellings.

```sh
mkdir -p "$d/159"
git archive f395d39 Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/159" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/159"/Engine/*.swift "$d/159"/Shared/*.swift Benchmarks/Human/Space.swift -o "$d/ios159"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 -D DUCKING_SELECTED Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Space.swift -o "$d/ios160"
for f in five long start; do
    case "$f" in
        five) args="--contextual --five-only"; mode= ;;
        long) args=--contextual; mode= ;;
        start) args=--openings; mode=--sentence ;;
    esac
    python3 Benchmarks/Human/mobile.py $args "$mobile" > "$d/$f"
    xcrun simctl spawn "$id" "$d/ios159" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight $mode > "$d/$f.159"
    xcrun simctl spawn "$id" "$d/ios160" "$PWD/Engine/model.tsv" "$d/$f" --selected $mode > "$d/$f.160"
    cut -f1-6 "$d/$f.159" > "$d/baseline"
    cut -f1-6 "$d/$f.160" | cmp - "$d/baseline"
    python3 Benchmarks/Human/mobile.py $args --selected "$mobile" "$d/$f.160"
done
```

Run the shell loop in Bash for argument splitting. On a configured 440 × 956 simulator run `testSelectedSpelling`, `testSelectedMiddleWord` and `testSelectedFormatting` to verify the actual selection and the switch between spelling and formatting actions.

## Repeated letters and five-letter words

Use the [iOS spelling agreement](#ios-spelling-agreement) setup with reference `8e906bb`, the current `Space.swift` and tags 158 and 159. Use Python 3.10 or later. Generate all files before launching either replay.

```sh
python3 Benchmarks/Human/double_taps.py > "$d/repeats"
python3 Benchmarks/Human/double_taps.py --context > "$d/compound"
python3 Benchmarks/Human/mobile.py --contextual --five-only "$mobile" > "$d/five"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" > "$d/long"
python3 Benchmarks/Human/mobile.py --openings "$mobile" > "$d/start"
for tag in 158 159; do
    for f in repeats compound five long start; do
        case "$f" in repeats|start) mode=--sentence ;; *) mode= ;; esac
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$f" --record-highlight $mode > "$d/$f.$tag"
    done
done
python3 Benchmarks/Human/double_taps.py --compare "$d/repeats.158" "$d/repeats.159"
python3 Benchmarks/Human/double_taps.py --context --compare "$d/compound.158" "$d/compound.159"
python3 Benchmarks/Human/mobile.py --audit-highlights --contextual --five-only "$mobile" "$d/five.158" "$d/five.159"
python3 Benchmarks/Human/mobile.py --audit-highlights --contextual "$mobile" "$d/long.158" "$d/long.159"
python3 Benchmarks/Human/mobile.py --audit-highlights --openings "$mobile" "$d/start.158" "$d/start.159"
awk 'FNR%10==1' "$d/long" "$d/five" > "$d/latency"
for tag in 158 159 159 158 158 159; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/latency" --record-highlight --timing > /dev/null
done
```

The generator picks intended words from the first 6,000 ranked entries before applying errors. Longer words get an interior duplicate, a duplicate plus a neighboring key, or one missing half of a double. Five-letter words get one or two neighboring keys. The contextual stress test samples two-key errors and assigns an unrelated common prefix. The editor receives only the typed text, its preceding word and simulated contacts. Run `testHighlightedRepeats` with Ducking selected on a fresh 440 × 956 simulator to verify the actual picker, Delete and rejection path.

## Adjacent swaps and five-letter words

For build 155, follow [iOS spelling agreement](#ios-spelling-agreement) with reference `f5e9a0d` and tags 154 and 155. Use the same UIKit checker, model and simulator for both editors. Generate the intended words from the first 3,000 ranked entries, then reverse each distinct adjacent pair in each eligible word. This includes ambiguous inputs such as “three” produced by swapping two letters of “there”. The editor receives only the typed letters. The report counts matches to the intended word ignoring case and checks the initial capital separately.

```sh
python3 Benchmarks/Human/openings.py --swaps > "$d/swaps"
python3 Benchmarks/Human/mobile.py --contextual --five-only "$mobile" > "$d/five"
for tag in 154 155; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/swaps" --record-highlight --sentence > "$d/swaps.$tag"
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/five" --record-highlight > "$d/five.$tag"
done
python3 Benchmarks/Human/openings.py --highlight "$d/swaps.154" "$d/swaps.155"
python3 Benchmarks/Human/mobile.py --contextual --five-only --audit-highlights "$mobile" "$d/five.154" "$d/five.155"
```

Also run the [contextual and sentence-opening checks](#contextual-highlights-on-space) below, including both compound-motion seeds. The five-letter sample uses the same filtering and weighting as the six-to-fourteen-letter sample and has no overlap with it.

## Retyping after holding Delete

Compile the current `Space.swift` against both [build 156](https://github.com/yajasmalhotra/ducking/commit/0fc5418) and the current editor using the [iOS spelling agreement](#ios-spelling-agreement) instructions. Each trial starts with empty preferences. Type the input, press Space, hold Delete through the word, then retype it in a new field with the same prefix. Preserve correction memory across the attempts and reset touch learning. Score the second Space, including whether Delete and a second Space preserve a deliberate rejection. Omit `--erase-retry` to measure fresh attempts separately.

```sh
python3 Benchmarks/Human/openings.py --swaps > "$d/swaps"
python3 Benchmarks/Human/mobile.py --contextual --five-only "$mobile" > "$d/five"
python3 Benchmarks/Human/mobile.py --contextual "$mobile" > "$d/mobile"
for tag in 156 157; do
    for group in swaps five mobile; do
        flags=(--erase-retry --record-highlight)
        if [[ "$group" == swaps ]]; then flags+=(--sentence); fi
        xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$group" "${flags[@]}" > "$d/$group.$tag"
    done
done
python3 Benchmarks/Human/openings.py --highlight "$d/swaps.156" "$d/swaps.157"
python3 Benchmarks/Human/mobile.py --contextual --five-only --audit-highlights "$mobile" "$d/five.156" "$d/five.157"
python3 Benchmarks/Human/mobile.py --contextual --audit-highlights "$mobile" "$d/mobile.156" "$d/mobile.157"
```

To exercise the real keyboard, run `testEditedLetterSwap` on a simulator with Ducking selected and correction memory clear.

## Contextual highlights on Space

Follow [iOS spelling agreement](#ios-spelling-agreement) with reference a52c7b0 and tags 105 and 106. Use the same `Space.swift` driver with both builds. For both runs record the highlight, the middle choice, the actual edit, and the Delete and repeat Space check. The audit now counts recoveries in the original missed set even if suggestion ranking changes later.

```sh
for tag in 105 106; do
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/contextual" --record-highlight > "$d/contextual.$tag"
    xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/start" --sentence --record-highlight > "$d/start.$tag"
done
python3 Benchmarks/Human/mobile.py --contextual --audit-highlights "$mobile" "$d/contextual.105" "$d/contextual.106"
python3 Benchmarks/Human/mobile.py --openings --audit-highlights "$mobile" "$d/start.105" "$d/start.106"
```

Reuse the nine [adaptive duplicate](#adaptive-duplicate-contacts) contact sets, including the clean and mixed controls. These additional fixtures generate independent neighboring substitutions and compound errors. Seed 106563 was used for development. The second seed reuses the sentence source and draws new contacts.

```sh
for seed in 106563 106997; do
    for mode in single-slip edge-slip compound-motion; do
        f="$d/$mode.$seed"
        python3 Benchmarks/Human/motor.py "$d/english.txt" --seed "$seed" "--$mode" > "$f"
        for tag in 105 106; do
            xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$f" --record-taps > "$f.$tag"
        done
        python3 Benchmarks/Human/openings.py --contextual "$f.105" "$f.106"
    done
done
```

Use the [extra tap](#extra-taps-on-space) files `speller` and `dictExtra` with the following screen. Unlike the neighbor-only control, this covers deletions, insertions, substitutions and swaps including both endpoints. The second run deliberately adds a common preceding word to exercise grammatical evidence.

```sh
python3 Benchmarks/Human/spelling_controls.py --all-edits --dictionary /usr/share/dict/words > "$d/oneEdit"
cat "$d/speller" "$d/dictExtra" | sort -u > "$d/otherWords"
for f in oneEdit otherWords; do
    awk -F '\t' 'BEGIN {OFS=FS} {$4="the"; print}' "$d/$f" > "$d/$f.the"
    for set in "$f" "$f.the"; do
        for tag in 105 106; do
            xcrun simctl spawn "$id" "$d/ios$tag" "$PWD/Engine/model.tsv" "$d/$set" --record-highlight > "$d/$set.$tag"
        done
        python3 Benchmarks/Human/openings.py --contextual --highlight "$d/$set.105" "$d/$set.106"
    done
done
```

Repeat the centered timing run from [tap scoring and calibration](#tap-scoring-and-calibration) without calibration on 3,722 inputs. Use the build order 105, 106, 106, 105, 106, 105, 105, 106. Compare outputs with the same rows in the complete replay.

For installed tests launch KeyboardHost with `--field=search`, `--field=email`, `--field=url` or `--field=web` on the same simulator size as the typing fixture. Omit the flag for ordinary typing. Run `testActionKeys`, `testAddressActions`, `testWebActions`, `testHighlightedContext`, `testSingleKeySubstitutions` and `testTypedRepairs`. Use a fresh test keyboard for rejection tests.

## Fresh-process prediction startup

Compare the editor with debfa27 on a booted local simulator. Set `id` to its identifier and `d` to an absolute scratch directory. Use the same Swift driver, SDK, resources and device for both builds. The driver supplies an empty document and default settings. No personal preferences or user text are read.

```sh
mkdir -p "$d/88"
git archive debfa27 Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/88" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/88"/Engine/*.swift "$d/88"/Shared/*.swift Benchmarks/Human/Startup.swift -o "$d/load88"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Startup.swift -o "$d/load89"
for trial in 1 2 3 4 5; do
    for tag in 88 89 89 88; do
        printf '%s\t' "$tag"
        xcrun simctl spawn "$id" "$d/load$tag" "$PWD/Engine/model.tsv"
    done
done > "$d/launch.tsv"
python3 - "$d/launch.tsv" <<'PY'
from collections import defaultdict
from statistics import median
import sys
samples = defaultdict(list)
choices = set()
for line in open(sys.argv[1]):
    version, setup, ready, cpu, rss, bar = line.strip().split("\t")
    choices.add(bar)
    samples[version].append(tuple(map(float,(setup, ready, cpu, rss))))
assert len(choices) == 1 and len(samples) == 2
for version, rows in samples.items():
    print(version, len(rows), *(round(median(column), 2) for column in zip(*rows)))
PY
```

The four numeric columns measure synchronous editor setup in milliseconds, elapsed milliseconds from construction to the first nonempty suggestion publication, process CPU milliseconds across all threads, and peak process resident memory in MiB at that point. Every row comes from a new process. System file caches can stay warm. The measurement excludes the host proxy, drawing, system keyboard transitions, and any delay before the benchmark starts. Simulator process memory includes shared frameworks and differs from the device extension's memory footprint.

## Sustained typing

Use the English sentences and contextual mobile input from [neighboring keys on first use](#neighboring-keys-on-first-use), an absolute scratch directory `d` and a disposable booted English simulator `id`. Use only public fixtures. Trace mode writes the full host text at every tap.

```sh
mkdir -p "$d/89"
git archive 3b48335 Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/89" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$d/89"/Engine/*.swift "$d/89"/Shared/*.swift Benchmarks/Human/Sustained.swift -o "$d/tap89"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Sustained.swift -o "$d/tap90"
python3 - "$d/english.txt" <<'PY' > "$d/sample"
import random, re, sys
data = [l.strip().lower() for l in open(sys.argv[1]) if re.fullmatch("[a-zA-Z .!?,']{30,140}", l.strip())]
print(*random.Random(90231).sample(data, 300), sep='\n')
PY
python3 - "$d/contextual" "$d/slip.883721" <<'PY' > "$d/errors"
import random, re, sys
rng = random.Random(90750)
for name in sys.argv[1:]:
    rows = [l.split('\t') for l in open(name)]
    pairs = [(r[3].strip().lower(), r[2].lower()) for r in rows]
    for prev, word in rng.sample([p for p in pairs if re.fullmatch("[a-z'_]+", p[0]+p[1])], 1250):
        print(('' if prev == '_' else prev+' ')+word+' ')
PY
for f in sample errors; do
    for tag in 89 90; do
        xcrun simctl spawn "$id" "$d/tap$tag" "$PWD/Engine/model.tsv" "$d/$f" --trace > "$d/$f.$tag.trace"
    done
    cmp "$d/$f.89.trace" "$d/$f.90.trace" || exit 1
done
for trial in 1 2 3; do
    for tag in 89 90 90 89; do
        echo "$tag"
        xcrun simctl spawn "$id" "$d/tap$tag" "$PWD/Engine/model.tsv" "$d/sample"
    done
done > "$d/timing"
```

Each run uses a fresh editor and waits for the first suggestions. Each line starts a new field. Letters use key centers, with 85 ms between simulated timestamps and no wall-clock sleep. The editor uses UIKit spelling and reads the last 96 characters of a local string. The trace records text, Shift, undo availability, literal, highlight and displayed choices. The error replay uses only the raw spellings and preceding words from the source rows, discarding target labels and motion coordinates.

The timed run measures the tap handler and reading its suggestion state. Each group reports count, p50, p95 and p99 in microseconds and total milliseconds. Add both groups' totals within each run before taking the median across runs. The final line counts change notifications, host context reads and replacement eligibility checks. Notifications can be coalesced. These numbers exclude rendering, proxy round trips and keyboard presentation.

### Sustained typing with learning storage

For the build 147 comparison use the same simulator, public `sample` and `errors` fixtures and `Sustained.swift` driver for both builds. Pass `--persist` to create a random, empty defaults suite per process. The driver ends the last session before removing that suite. The extra timer starts after the model is ready and includes field changes, per-field refreshes and waiting for final learning writes. Use trace mode separately from timings.

```sh
mkdir -p "$d/146"
git archive 14684ff Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/146" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
for tag in 146 147; do
    root="$d/146"
    if [ "$tag" = 147 ]; then root="$PWD"; fi
    xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 "$root"/Engine/*.swift "$root"/Shared/Typing.swift "$root"/Shared/Transfer.swift Benchmarks/Human/Sustained.swift -o "$d/tap$tag"
    for f in sample errors; do
        xcrun simctl spawn "$id" "$d/tap$tag" "$PWD/Engine/model.tsv" "$d/$f" --persist --trace > "$d/$f.$tag.trace"
    done
done
for f in sample errors; do
    cmp "$d/$f.146.trace" "$d/$f.147.trace" || exit 1
done
for tag in 146 147 147 146 146 147; do
    for f in sample errors; do
        echo "$tag $f"
        xcrun simctl spawn "$id" "$d/tap$tag" "$PWD/Engine/model.tsv" "$d/$f" --persist
    done
done
```

### Build 154 replay

Use the same [sustained typing](#sustained-typing-with-learning-storage) commands with `27dfd30` in place of `14684ff` and tags 153 and 154. Point both versions at the same `Engine/model.tsv`. Compare the two trace pairs with `cmp` before timing. Use a fresh defaults suite on every invocation, including timed runs. For steady-state timing, stop the UI runner and avoid concurrent builds.

To check the save cadence and migration, run `bash test.sh`. The learning tests cover a background checkpoint with no field switch, ordering of interleaved writes, close, reset, calibration, legacy data, duplicate entries and malformed counts.

## Keyboard reappearance

Use an absolute scratch directory `d` and a booted iOS simulator `id`. The first test measures reopening a field on the same editor. It decodes synthetic preferences on every iteration. Imported names are accompanied by up to 64 saved words. Each row gives the number of names, median and p95 in microseconds over 31 repetitions, then the opening choices. File I/O and live UIKit lexicon retrieval are excluded.

```sh
mkdir -p "$d/90"
git archive 37ea010 Engine Shared/Typing.swift Shared/Transfer.swift | tar -C "$d/90" -xf -
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 -D DUCKING_REOPEN_REFERENCE "$d/90"/Engine/*.swift "$d/90"/Shared/*.swift Benchmarks/Human/Reopen.swift -o "$d/reopen90"
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios26.0-simulator -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/Reopen.swift -o "$d/reopen91"
for tag in 90 91 91 90; do
    echo "$tag"
    xcrun simctl spawn "$id" "$d/reopen$tag" "$PWD/Engine/model.tsv"
done
xcrun simctl spawn "$id" "$d/reopen91" "$PWD/Engine/model.tsv" --controllers
```

The second test creates a new editor each time in one process with default preferences. It compares rebuilding the bundled model and reusing the loaded indexes in the same executable. The output gives median milliseconds through first suggestions over ten trials per path. It excludes the first load of the shared base. It cannot measure visible keyboard motion.

For the build 148 comparison use the same commands with reference `25bff83`. Pass `--stored` to both binaries. This writes a fresh temporary settings file for each fixture size and primes the editor with that file. Every timed iteration rereads the file. The reference decodes it on every appearance. Build 148 uses the same single-entry settings reader as the keyboard controller. Repeat the four-process order three times and take the median of each process’s median and p95. For the [fresh process check](#fresh-process-prediction-startup) use the same reference with the normal startup driver.

For the installed extension, use a disposable simulator with Ducking selected and KeyboardHost installed. Build KeyboardHost from this revision for both releases. After installing each keyboard, run the following using a new directory for each version. Keep the app foregrounded and use the same portrait orientation throughout.

```sh
app=local.ducking.KeyboardHost
trace="$(xcrun simctl get_app_container "$id" "$app" data)/Library/Caches/presentation.tsv"
for i in 1 2 3 4; do
    xcrun simctl launch --terminate-running-process "$id" "$app" --measure-presentation
    sleep 8
    mv "$trace" "$d/open.$i.tsv"
done
python3 Benchmarks/Human/presentation.py --height 347 --height 364 "$d"/open.[234].tsv
```

To isolate keyboard presentation from launch work in the host, add `--delayed-focus` after `--measure-presentation`. The test host starts sampling immediately, waits one second, marks focus and then requests the keyboard. The analysis ignores any frames before that marker. For build 148, discard one warm-up launch and alternate immediate and delayed first focus in order A B B A A B, with two repeat openings per launch. Analyze each group separately. A new host process can reuse a running keyboard extension.

An invisible marker follows UIKit's keyboard layout guide in the host. Each launch requests focus, hides the keyboard and reopens it twice. Only timing and height values are recorded. Analyze the first launch after installing separately because the system footer height can differ. Choose the expected settled height for the test device. The example uses a 440 by 956 point simulator that reported either a 75 or 92 point footer plus 272 points of extension content. Check the reported sequence against the footer on each run.

The analyzer reports time to the final target notification, time until the marker first gets within a point of its final height, the largest rise between consecutive display-link samples and the time between those two samples. Check the interval on the individual trial before attributing a large step to a layout change. Missed callbacks can inflate the step. The marker measures host movement and cannot reveal keycap geometry or measure a physical device's frame rate.

For a cold comparison with Ducking already selected, terminate the test host and install one simulator Release build before each launch. Use the same host and device for both versions, and add `--delayed-focus`. Use order A B B A B A A B, then B A A B A B B A. Save each new trace with its build, block and trial number, then run the analyzer separately on each build's eight files. Keep the first opening separate from the two repeats. To compare Apple English, select it with the globe and verify the selection persists after relaunch. Skip the installation step for Apple since its keyboard ships with the simulator.

## Suggestion bar preparation

This local fixture measures preparation of the words, literal, highlight and iOS text replacement for one layout. It types 24 synthetic drafts into an in-memory host and supplies four fabricated vocabulary entries. The trace mode outputs one row after every tap. Timing mode averages 500 reads at each state and reports percentiles over those averages. The loop includes consuming the fields in a checksum. It excludes model startup, typing the character, view layout, animation and insertion into another app.

Run from the project root on macOS with build 152 in the local Git history. The baseline reads the individual properties used by the old buttons.

```sh
d=$(mktemp -d)
git show 59681d9:Shared/Typing.swift > "$d/Typing.swift"
swiftc -O -j 2 -D LEGACY_ROW Engine/*.swift "$d/Typing.swift" Shared/Transfer.swift Benchmarks/Human/SuggestionRow.swift -o "$d/before"
swiftc -O -j 2 Engine/*.swift Shared/Typing.swift Shared/Transfer.swift Benchmarks/Human/SuggestionRow.swift -o "$d/after"
"$d/before" --trace > "$d/before.txt"
"$d/after" --trace > "$d/after.txt"
cmp "$d/before.txt" "$d/after.txt"
for tool in before after after before before after; do
    echo "$tool"
    "$d/$tool"
done
```

## Local tool search

The optimized macOS fixture times only the in-memory command matcher. It uses fabricated data at the configured item limits of eight custom writing commands, eight keys and sixteen snippets. The live path searches actions without scanning keys or snippets. The submitted path includes those saved items. Each pass warms up with 30 queries, then times 600 searches across 15 inputs. The count includes warm-up matches and one extra per preview. UI rendering, key events, disk access and provider requests are excluded.

```sh
d=$(mktemp -d)
swiftc -O -whole-module-optimization Shared/Agent.swift Benchmarks/Human/ToolSearch.swift -o "$d/search"
"$d/search"
```

## Key previews

Run `testKeyPreviews` in KeyboardUITests with Ducking selected on a disposable 440 × 956 point simulator. The installed extension handles Q, P, G twice, B, a held E with a slide to É and an immediate return to P. Use a screen recording to check the bubble shape, lift and fade. XCTest checks the committed characters. The ordinary XCTest pause between actions is too long to exercise overlapping preview releases.

For short intervals, use the standalone SwiftUI fixture on a disposable Apple Silicon simulator. It mounts the shared board with a synthetic document, no language model, and no saved settings. The script adds a timing driver and an optional Reduce Motion override to a temporary source copy. These are excluded from production targets.

```sh
probe=$(bash Benchmarks/Human/build-preview-probe.sh)
app=local.ducking.PreviewProbe
xcrun simctl install "$id" "$probe"
result="$(xcrun simctl get_app_container "$id" "$app" data)/Library/Caches/preview.txt"
for mode in --normal --reduce; do
    xcrun simctl launch --terminate-running-process "$id" "$app" "$mode"
    sleep 9
    mv "$result" "$d/preview.$mode"
    grep -qx PASS "$d/preview.$mode" || exit 1
done
```

Each run presses the left, right and middle of the top row, then sends three bursts of eleven taps including a repeated key. Requested down and up intervals are 35/38, 20/28 and 0/32 ms. The last case begins and ends each press in a single update. The driver checks the identity of each pressed preview, eventual dismissal, cancellation on swipe or interrupted accent selection, the disabled setting and the entire inserted string. It invokes the same board handlers as the contact surface. It cannot simulate UIKit touch delivery, guarantee scheduling intervals or measure device frame rate.

## Panel changes

Run `testKeyboardModes` and `testEmojiColumns` in KeyboardUITests on the same 440 × 956 point phone. The former uses no explicit settling delay between panels and their first controls. XCTest still introduces a pause between actions. The latter selects near the edge of a cell, scrolls the emoji grid, chooses a different emoji and returns to Q.

To cover the smaller phone layout and an interrupted hold, build and install the preview fixture above. Use a portrait simulator at least 402 points wide. This driver mounts the keyboard at 402 × 253 points and observes the spacebar frame in the host. It opens emoji, starts Delete with a 120 ms repeat delay and requests ABC after 35 ms. After another 560 ms, exactly one character should be gone and there should be no repeat task. The test also visits tools and pin selection, then checks that the spacebar frame stayed fixed. The timing driver calls board handlers directly, so a pass cannot establish real two-finger touch delivery.

```sh
result="$(xcrun simctl get_app_container "$id" "$app" data)/Library/Caches/panels.txt"
for mode in --normal --reduce; do
    if test -e "$result"; then mv "$result" "$d/previous.$mode"; fi
    xcrun simctl launch --terminate-running-process "$id" "$app" --panels "$mode"
    sleep 8
    mv "$result" "$d/panels.$mode"
    grep -qx PASS "$d/panels.$mode" || exit 1
done
```

## Letter label updates

The preview fixture can count how many times SwiftUI evaluates the label builder for the three letter rows. It mounts the real board with no predictive model, alternates two sets of suggestions 20 times at requested 80 ms intervals and records the board and label counts. It then toggles Shift, switches through numbers and alternate symbols, restores letters and enters and leaves cursor mode. All six transitions must rebuild the labels. The fixture checks the dimensions and relative positions of all 26 frames on each layout, allowing less than one point for rounding.

On a disposable 440 × 956 point simulator, set `id` to the simulator identifier and `d` to an absolute scratch directory. The optional path to `build-preview-probe.sh` chooses a previous board implementation while keeping the same harness.

```sh
git show fb184c3:Shared/Board.swift > "$d/before.swift"
app=local.ducking.PreviewProbe
for version in before after; do
    board="$d/before.swift"
    if test "$version" = after; then board=Shared/Board.swift; fi
    probe=$(bash Benchmarks/Human/build-preview-probe.sh "$board")
    xcrun simctl install "$id" "$probe"
    output="$(xcrun simctl get_app_container "$id" "$app" data)/Library/Caches/refresh.txt"
    if test -e "$output"; then mv "$output" "$d/previous.$version"; fi
    xcrun simctl launch --terminate-running-process "$id" "$app" --refresh
    sleep 7
    mv "$output" "$d/labels.$version"
    cat "$d/labels.$version"
    echo
done
grep -Eq '^board=([2-9][0-9]|[1-9][0-9]{2,}) labels=[1-9][0-9]*$' "$d/labels.before"
grep -Eq '^board=([2-9][0-9]|[1-9][0-9]{2,}) labels=0$' "$d/labels.after"
```

Counts can vary across runs. One prediction change may trigger multiple SwiftUI updates. This measures construction of label views, not the number of frames displayed or the time from tap to insertion.
