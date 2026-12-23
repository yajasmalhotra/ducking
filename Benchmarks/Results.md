# Ducking keyboard benchmarks

## Imperfect gesture replay

We chose 72 phrases and replayed each 32 times using simulated thumb offsets, rounded corners, uneven samples, and a drifting lift. Each swipe carries the previous prediction forward. The test includes the Balanced sensitivity gate. Single letters are treated as taps and excluded from swipe counts. The scorer ignores capitalization and otherwise requires exact spelling. For example, “I'm” counts as a miss for “im”.

| Test | Before (5af9406) | With contextual ranking |
| --- | ---: | ---: |
| First choices across all three sets | 6,373 / 7,072 | 6,720 / 7,072 |
| Top three | 6,764 / 7,072 | 7,011 / 7,072 |
| Entire phrase correct | 1,711 / 2,304 | 1,980 / 2,304 |
| Main set | 2,728 / 3,072 | 2,961 / 3,072 |
| Additional set with history | 1,556 / 1,696 | 1,635 / 1,696 |
| Later set | 2,089 / 2,304 | 2,124 / 2,304 |
| Subagent in two phrases | 0 / 64 | 64 / 64 |
| Separate two-letter test | 1,388 / 1,500 | 1,421 / 1,500 |
| Separate three-letter noisy test | 95 / 101 | 94 / 101 |
| Separate continuous curves | 185 / 200 | 186 / 200 |
| Main set p95 per swipe | 0.82 ms | 0.75 ms |
| Additional set p95 with history | 3.10 ms | 2.14 ms |
| Peak benchmark process footprint | 24.56 MB | 25.58 MB |

Run `bash benchmark.sh` from this version. To measure the baseline, pass a checkout of `5af9406` as the first argument. The script uses the same current benchmark sources for both engine versions. For peak footprint, run the optimized executable directly under macOS `/usr/bin/time -l`, excluding compilation.

The corpora are development checks. We inspected errors during tuning and some examples overlap the conversational model. Real-world accuracy needs independent human traces. Times are one optimized run per engine on a Mac, including gesture classification and ranking. They exclude rendering, app input, and the optional system model. The footprint includes the benchmark harness and its test data. Timing varies with system load.

Remaining confusions include “meet” and “met”, whose traced shapes can be identical, and “bug” and “big”, which rely on a small change in the middle of a short gesture. The late set also exposed “tab” as a missing common swipe. We added it during this pass.

## Common swipe vocabulary

This comparison runs the same synthetic gestures against build 10 (`8c670cd`) and build 11, using the default settings and an empty learning history. Counts are correct first choices on the Mac. Actual thumb movements and iPhone touch sampling can differ.

| Synthetic swipes | Build 10 | Build 11 |
|---|---:|---:|
| “hi” with drift and curvature | 0/50 | 50/50 |
| 30 two-letter words, 50 paths each | 967/1,500 | 1,388/1,500 |
| Three-letter words, clean | 97/101 | 97/101 |
| Three-letter words, noisy | 95/101 | 95/101 |
| Everyday words, cut corners | 188/200 | 191/200 |
| Everyday words, endpoint drift | 171/200 | 180/200 |
| Everyday words, mixed errors | 147/200 | 163/200 |
| Everyday words, continuous curves | 179/200 | 185/200 |
| Texting terms, noisy | 46/50 | 46/50 |

The two-letter test varies the start by 0.32 key widths, the lift by 0.45 and the curvature independently. “hi” is part of the 1,500 trials. These inputs were visible during tuning. The benchmark measures the decoder after a gesture has been recognized. Gesture activation is tested separately.

Short uncommon words are deliberately less available. The previous “ilk” test after “even” went from 50/50 to 0/50 with the limit on. “ig”, “if” and “idk” stayed at 50/50 each. The full vocabulary remains available in settings.

To repeat this comparison, use `8c670cd` in place of `b34d61d` in the commands below.

## Earlier engine comparison

These are repeatable engineering checks against commit `b34d61d`. They measure the Swift engine on a Mac using simulated input. The iPhone extension also has a system spellchecker veto, host app text context, and real touch sampling. Results will differ on hardware.

| Measure | Baseline | Updated |
|---|---:|---:|
| Original 100 clean swipes, first choice | 81 | 98 |
| Original 100 clean swipes, top three | 83 | 100 |
| Original 100 noisy swipes, first choice | 73 | 89 |
| Original 100 noisy swipes, top three | 81 | 99 |
| Additional 100 noisy swipes, first choice | 45 | 92 |
| Additional 100 noisy swipes, top three | 49 | 98 |
| 50 lowercase texting terms unchanged after taps | 50 | 50 |
| Same 50 terms, exact-case clean swipe first choice | 27 | 46 |
| Same 50 terms, exact-case noisy swipe first choice | 23 | 43 |
| 30 repair cases, automatic | 13 | 17 |
| 30 repair cases, automatic or one suggestion tap | 13 | 30 |
| 50 preservation cases, unwanted automatic changes | 0 | 0 |
| 8 rejected replacements repeated after undo | 8 | 0 |
| 320 speed-dependent boundary taps correct | 154 | 320 |

## Short words in context

With “even” as the preceding word, we repeated 50 variations of each gesture. The comparison is case-sensitive.

| Target | Baseline first choice | Updated first choice |
|---|---:|---:|
| ig | 0 | 50 |
| if | 50 | 50 |
| idk | 50 | 50 |
| ilk | 0 | 50 |

## Method and limits

- The original 100 words and perturbation formula are unchanged from the earlier swipe experiment. The second set adds everyday vocabulary. One clean path visits the letter centers. One noisy path per word uses a deterministic offset of up to 0.23 key widths horizontally and 0.21 row heights vertically, with corners rounded toward adjacent letters. The 100-word sets ignore capitalization. Shorthand scores require the exact lowercase spelling.
- The 30 repairs include missed spaces, contractions and neighboring-letter mistakes. An automatic hit must match the expected message after the final space. Otherwise the harness replays the case and tries each displayed option once. The 13 extra results require explicit acceptance. No multiword rewrite of earlier words is automatic.
- The speed check trains identical keys with deliberately opposite horizontal offsets at two speeds and then probes their boundaries. It isolates a particular failure mode. It cannot estimate real typing accuracy. The fixtures were visible during development and some terms and phrases overlap training data.
- One optimized Mac run measured a median of 0.60 ms and a 95th percentile of 1.71 ms per original noisy swipe, up from 0.09 ms and 0.15 ms. These timings exclude startup, rendering and insertion. The program prints fresh timings on every run.
- Clean misses on the original list were “yall” → “y’all” and “imma” → “ima.” Both share a trajectory with the chosen spelling. Choosing the alternative teaches Ducking your preference. “coffee” and “water” also missed on the noisy set. The full miss list is printed by the benchmark.

## Reproduce

In a checkout with the baseline commit available, use the same harness against both versions. This extracts a separate tree without changing your branch.

```sh
before=$(mktemp -d)
git archive b34d61d | tar -x -C "$before"
bash benchmark.sh "$before"
bash benchmark.sh
bash test.sh
```
