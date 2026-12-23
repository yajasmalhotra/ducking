# Ducking keyboard benchmarks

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
