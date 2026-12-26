# Ducking keyboard benchmarks

## Build 160 · Correcting a selected word

The [selection replay](Human/README.md#correcting-a-selected-word) types the same 26,835 unique Typing37k inputs as build 159. It selects the word when Space leaves it unchanged. The columns below count observations by frequency. The original highlight and Space result matched build 159 for every input.

| Input | Correct highlight left literal | Correct first choice on selection | Valid inputs with a spelling offer |
|---|---:|---:|---:|
| Five letters after a word | 891 | 665 | 0 / 124,624 |
| Six to fourteen letters after a word | 3,886 | 3,028 | 84 / 260,639 |
| Sentence openings | 1,210 | 608 | 0 / 139,073 |
| Total | 5,987 | 4,301 | 84 / 524,336 |

Double-tapping exposed the intended spelling first for 71.8% of these previously highlighted misses. The offer still requires a tap. Across all 15,333 typos left unchanged, including cases without a correct highlight, 4,883 had the right spelling among the available choices. No valid input was changed on Space. The first prototype offered alternatives on 1,359 valid occurrences. Preferring the closest spellings and restricting capitalized inputs reduced that to 84.

The replay applied 6,121 displayed choices across 4,822 distinct inputs. Immediate Delete restored the original text for each. This is an editor check with simulated selections and UIKit spelling checks. It cannot establish how often people notice or choose a correction. These samples informed development.

## Build 159 · Repeated letters and five-letter words

Compared with [build 158](https://github.com/yajasmalhotra/ducking/commit/8e906bb) using the [iOS editor replay](Human/README.md#repeated-letters-and-five-letter-words). These Typing37k counts weight each observation by frequency. The last column counts wrong replacements of mistyped words in each build.

| Input | Typos | Correct before | Correct after | Wrong in either build |
|---|---:|---:|---:|---:|
| Five letters after a word | 3,346 | 1,030 | 1,038 | 67 |
| Six to fourteen letters after a word | 12,899 | 3,200 | 3,227 | 69 |
| Sentence openings | 4,352 | 815 | 820 | 43 |

All 40 gains came from previously highlighted spellings left literal on Space. There were no lost fixes. The 544,933 occurrences include 20,597 typos and 524,336 valid inputs. Both builds left all valid inputs unchanged. The three samples still have 5,987 correctly highlighted typos that stay literal. The samples informed tuning, so real typing can differ.

| Generated sentence openings | Inputs | Correct before | Correct after |
|---|---:|---:|---:|
| Extra internal repeat | 13,602 | 2,500 | 4,195 |
| Missing second letter | 716 | 76 | 162 |
| Extra repeat and adjacent key | 13,602 | 550 | 550 |
| Five letters, one adjacent key | 13,038 | 545 | 545 |
| Five letters, two adjacent keys | 13,038 | 57 | 57 |

All 1,781 changed outputs matched the intended spelling and the old highlight. Both builds made 296 incorrect replacements in this deliberately difficult generated set. The new five-letter substitution rule requires a preceding word, so it remains inactive at sentence openings. A separate stress test with 9,066 two-key errors after arbitrary common words produced identical output in both builds. Those contexts test ambiguity and do not model natural phrases.

An earlier trial recovered 43 recorded typos but changed two simulated compound errors to the wrong words. Checking for nearby alternatives to the proposed spelling kept those inputs literal. The replay checks immediate Delete and a second Space after each edit. The host test also checks undoing a correction made when tapping an emoji.

On 2,449 contextual inputs, the median Space processing time was 0.079 ms before and 0.078 ms after. The 95th percentile was 0.208 ms before and 0.226 ms after. These are medians of three optimized simulator runs per build with other build activity on the Mac. The difference is smaller than the variation between runs. This measures editor work inside the Space tap and excludes UI rendering, haptics and host IPC.

## Build 158 · Verification text from Mail and Messages

The [format replay](Verification.swift) checks six synthetic English code messages with a warning and an expiry. It varies the wording, order and line breaks. The negative cases append a second number, an OTP line, a link or a domain-bound SMS suffix to each message.

| Result | Build 157 | Build 158 |
|---|---:|---:|
| Exact code, including case and leading zeros | 36 / 2,304 | 2,304 / 2,304 |
| Incorrect code returned | 0 | 0 |
| Invalid excerpts accepted | 0 / 9,216 | 0 / 9,216 |
| Median parsing time, µs | 21.67 | 32.21 |
| 95th percentile parsing time, µs | 35.21 | 65.83 |

These cases exercise the expanded grammar. They don't estimate coverage of real inboxes. Timing covers the labeled parser for the positive set on one Mac run, including early rejection in the older build. It excludes clipboard access, UI and Keychain. Parsing runs on an explicit action, outside normal typing.

```sh
d=$(mktemp -d)
git show 9fe87cf:Shared/Transfer.swift > "$d/before.swift"
swiftc -O -D DUCKING_CODE_ACTION "$d/before.swift" Benchmarks/Verification.swift -o "$d/before"
swiftc -O -D DUCKING_CODE_ACTION Shared/Transfer.swift Benchmarks/Verification.swift -o "$d/current"
"$d/before"
"$d/current" --require-all
```

## Build 157 · Erasing a corrected word

The [Delete replay](Human/README.md#retyping-after-holding-delete) measures a specific failure. Type a word, press Space, hold Delete until the word disappears, and type the same word again in a new field. [Build 156](https://github.com/yajasmalhotra/ducking/commit/0fc5418) remembered the first Delete as a rejection even when the user kept deleting. The table scores the **second attempt only**. These figures do not measure general autocorrect accuracy.

| Sample | Trials | Corrected before | Corrected after | New wrong replacements |
|---|---:|---:|---:|---:|
| Exatc with varied tap positions | 2,000 | 0 | 2,000 | 0 |
| exatc with different preceding words | 1,000 | 0 | 1,000 | 0 |
| Generated adjacent swaps, all positions | 11,186 | 0 | 860 | 0 |
| Typing37k five-letter typos | 3,346 | 0 | 6 | 0 |
| Typing37k six to fourteen-letter typos | 12,899 | 0 | 30 | 0 |

The 860 recoveries came from 2,054 swaps of the final pair. Every change agreed with the middle suggestion. Delete followed by Space still preserved the original spelling. Both builds left all 385,263 valid Typing37k inputs unchanged. Typing37k observations are weighted by their occurrence counts. The repeated Delete sequence is simulated. The samples informed tuning and do not predict how often someone erases and retypes a word.

An earlier version recovered 6,603 swaps across all positions but repeated four incorrect edits in the longer Typing37k sample. The final rule only reconsiders a clear final swap, where the next Delete edits one of the reversed letters. In a separate run without the initial erase, all 35,664 output rows across the generated and two Typing37k files matched build 156 byte for byte.

## Build 155 · Adjacent swaps and edits within a word

Compared with [build 154](https://github.com/yajasmalhotra/ducking/commit/f5e9a0d) using the [paired simulator replay](Human/README.md#adjacent-swaps-and-five-letter-words). Each trial starts without typing history. The public Typing37k rows use observation counts. The generated rows count each input once.

| Sample | Typo trials | Correct before | Correct after | Wrong replacements before and after |
|---|---:|---:|---:|---:|
| Generated adjacent swaps, automatic Shift | 11,186 | 9,573 | 9,836 | 24 |
| Typing37k, five letters after another word | 3,346 | 1,029 | 1,030 | 67 |
| Typing37k, six to fourteen letters after another word | 12,899 | 3,194 | 3,200 | 69 |
| Typing37k, sentence openings | 4,352 | 814 | 815 | 43 |

The targeted swap replay improved from 85.58% to 87.93%. All 263 changed results agreed with the displayed middle choice. Delete and repeat Space passed throughout. Across the three public samples, eight more typos were fixed, no previous fixes were lost, and neither version spoiled any of the 524,336 valid inputs. These sets informed tuning. They give regression coverage and cannot establish the error rate on a particular phone.

Both builds corrected a fresh “Exatc” in 2,000 simulated variations of key position and lowercase “exatc” after 1,000 preceding words. The single-word replays omit edits and past rejections. Separate editor tests exercise deleting a trailing character, restoring a rejected correction with two deliberate selections, and respecting another Undo.

The first experiment changed three uncommon spellings and made incorrect replacements on simulated compound typos. After restricting the new rule to familiar words, all 28,402 dictionary control rows and 63,700 compound-motion rows matched the baseline byte for byte. This preserves existing mistakes in those sets.

## Build 154 · Prediction and learning saves

Compared with [build 153](https://github.com/yajasmalhotra/ducking/commit/27dfd30) on a local iOS simulator using the [sustained typing benchmark](Human/README.md#build-154-replay). Each cell is the median of three runs per build in A B B A A B order. Both used the same UIKit spelling checks, model and a new temporary preferences suite per process.

| Editor work | 153 sentences | 154 sentences | 153 typo cases | 154 typo cases |
|---|---:|---:|---:|---:|
| Median letter, µs | 64.88 | 61.04 | 57.00 | 55.25 |
| Letter p95, µs | 118.79 | 112.62 | 116.00 | 111.67 |
| Median separator, µs | 127.62 | 87.67 | 121.83 | 89.08 |
| Separator p95, µs | 193.92 | 150.46 | 241.21 | 207.29 |
| Timed taps, ms | 1,364.62 | 1,199.75 | 2,601.75 | 2,380.74 |
| Replay with field changes and final saves, ms | 1,747.96 | 1,441.87 | 3,851.53 | 4,182.96 |

The replay traces were identical for 17,092 sentence taps and 34,833 typo-case taps, including document text, Shift, Undo, literal text, highlighted choice and suggestion order. These timings include editing and reading the suggestion state. They exclude view layout, the host proxy and startup. The replay runs without real-time pauses between taps.

Next-word scoring now visits model output rows in order and resolves sparse phrase cues once. The tap index stores a length bound in spare bits so impossible spellings can be skipped without increasing entry size. During continuous typing the keyboard combines pending learning saves on a one-second timer. A session close still flushes pending updates. Repeatedly closing short fields exercises that synchronous work much more heavily than writing full sentences.

The full sentence replay improved 17.5%. The 2,500 short fields took 8.6% longer end to end, or 0.13 ms more per field on average, despite an 8.5% drop in timed tap work. An earlier trial with batched saves and the original dictionary storage showed a 13% penalty on this workload. This is a trade-off for retaining the latest learning state across field changes. The measurements do not establish hardware latency, memory use or battery life.

## Build 153 · Suggestion bar

Both layouts now share a single set of labels, highlight and replacement target for each render. It expires with that render. The keyboard still validates a replacement when tapped. The [suggestion bar fixture](Human/README.md#suggestion-bar-preparation) produced identical traces for all 143 typing states compared with [build 152](https://github.com/yajasmalhotra/ducking/commit/59681d9).

| Preparing one suggestion row | Build 152 | Build 153 |
|---|---:|---:|
| Median | 9.18 µs | 2.47 µs |
| p95 | 10.03 µs | 2.59 µs |

Each value is the median of three optimized macOS run percentiles, in order A B B A A B. These are averages over 500 repeated reads per state. A single layout’s data preparation took about 73% less time at the median. This measures a small part of a keystroke and excludes SwiftUI drawing, touch processing, prediction and host insertion.

## Build 152 · Tool search

Compared with [build 151](https://github.com/yajasmalhotra/ducking/commit/88806fd), ASCII queries now scan ASCII labels for whole words, prefixes and partial matches without splitting each label. Unicode queries and labels still use Swift’s string matching. The [local fixture](Human/README.md#local-tool-search) ran in order A B B A A B. Each cell is the median of three run percentiles on this Mac. Each run timed 600 queries after 30 warm-ups.

| Matcher | 151 median | 152 median | 151 p95 | 152 p95 |
|---|---:|---:|---:|---:|
| Inline action | 33.4 µs | 4.8 µs | 85.7 µs | 12.8 µs |
| Submitted search | 383.4 µs | 18.0 µs | 682.5 µs | 52.2 µs |

The fixture totals stayed at 1,008 inline and 1,050 submitted. A separate comparison of 4,400 generated queries against the old implementation found identical ordered results and inline choices. These timings exclude the UI and model generation. The fixture uses long synthetic snippets and timings varied with system load.

## Build 150 · Tool search

The [local matcher fixture](Human/README.md#local-tool-search) compares two implementations of the new ranking rules. Build 149 used different matching rules and had no live shortcut. Both versions here used the same synthetic commands, keys, snippets and queries. A split every label into words. B first rejected labels missing a search term, so most long snippets never needed splitting.

| macOS matcher | A median | B median | B p95 |
|---|---:|---:|---:|
| Live writing shortcut | 112.5 µs | 32.9 µs | 63.7 µs |
| Submitted search | 1,403.5 µs | 356.9 µs | 523.3 µs |

Values average the corresponding percentiles of two optimized runs per version, in order A B B A. Each run produced the same aggregate match counts. The regression suite checks individual results, including exact names, ambiguous actions, custom instructions, saved snippets, shortcut keys and excluded tools. The fixture excludes UI rendering and does not predict end-to-end iPhone latency.

The simulator extension executable grew from 5,993,056 bytes in build 149 to 6,107,584 bytes (+1.9%). The unsigned iPhone and simulator Release builds passed. The installed extension passed the writing search, height after Maps link insertion, one-handed layout and GIF setup tests. AI provider requests were tested with mocks.

## Build 149 · First keyboard layout

Compared with [94da8d3](https://github.com/yajasmalhotra/ducking/commit/94da8d3) on a 440 × 956 point iOS 27.3 simulator. The alternate panels for numbers, tools and emoji now sit behind separate SwiftUI view boundaries. The simulator keyboard executable shrank from 6,265,344 to 5,993,056 bytes (4.3%). Memory use was not measured in this comparison.

In separate diagnostic builds, a temporary timestamp at the end of `configureBoard()` and another at the first `registerGrid` callback measured the time to register the touch surface. Each trial installed one build and opened the same host with [delayed focus](Human/README.md#keyboard-reappearance), in order A B B A B A A B. The interval fell from a median **91.6 ms** (90.5–97.4) to **81.9 ms** (80.1–84.4). Registration can precede visible presentation. The timing code was removed for the release comparison.

The uninstrumented Release builds ran in the same order and then with A and B swapped. The host measured time from focus to the first sample within one point of the final height. Medians include eight first openings and sixteen repeat openings per build.

| Host measurement | Build 148 | Build 149 |
|---|---:|---:|
| First opening | 593.6 ms | 580.0 ms |
| Repeat opening | 415.3 ms | 417.0 ms |
| Largest sampled rise on first opening | 224.2 pt | 224.2 pt |

First opening medians were 595.9 and 578.0 ms in the first block and tied at 584.3 ms in the second. Repeat openings were 5.3 ms slower in the first block and 1.9 ms faster in the second. These samples show a smaller executable and earlier grid registration more clearly than a consistent change in visible speed.

The unsigned iPhone and simulator Release builds and the full local regression suite passed. The installed extension passed six UI tests covering keyboard modes, emoji scrolling, number and verification pads, decimal input, GIF setup, writing search and height after search.

### First opening compared with Apple English

All sixteen first openings of Ducking went through 75, 299 and 347 points. All thirty-two repeats went straight to 347 points.

Apple English targeted 347 points directly on all three launches after a globe switch. A separate UIKit control with no SwiftUI, predictions or typing logic still went from 75 to 299 points. Explicitly setting the initial frame and preferred size to 440 × 272, enabling self-sizing and adding a fixed-height child produced 75 → 299 → 347 on both trials. The 224-point rise can occur without Ducking's layout work. These trials do not establish whether another extension configuration can prevent it.

## Build 148 · Prediction startup and keyboard settings

Compared with [25bff83](https://github.com/yajasmalhotra/ducking/commit/25bff83) on one iOS 27.3 simulator. [Cold starts](Human/README.md#fresh-process-prediction-startup) used ten new processes per version in alternating A B B A blocks. Each process displayed **And / The / To**.

| Median measurement | Build 147 | Build 148 |
|---|---:|---:|
| Synchronous editor setup | 5.15 ms | 6.15 ms |
| First suggestions including setup | 57.27 ms | 51.49 ms |
| CPU time through first suggestions | 78.40 ms | 78.33 ms |
| Peak process resident memory | 109.13 MiB | 109.09 MiB |

The frequency list now loads alongside the tap indexes and language weights. Sorting in smaller prefix groups kept CPU time near baseline. First suggestions arrived 10.1% sooner, though the synchronous portion of editor setup was about 1 ms longer. These figures exclude host presentation.

[Warm openings](Human/README.md#keyboard-reappearance) used six processes per version, each with 31 appearances per fixture size. Values below summarize the median of the per-process medians and p95s. Each timed appearance includes reading an unchanged file and refreshing the editor. The controller reuses decoded settings only on a byte match. Changes, removal and invalid data are covered separately in the local tests.

| Imported entries | 147 median | 148 median | 147 p95 | 148 p95 |
|---|---:|---:|---:|---:|
| 0 | 37.08 µs | 32.02 µs | 42.35 µs | 35.15 µs |
| 128 | 132.40 µs | 34.21 µs | 139.31 µs | 38.50 µs |
| 2,048 | 1,341.69 µs | 40.83 µs | 1,390.02 µs | 44.33 µs |

A diagnostic export of 250,826 records matched byte for byte, including word and phrase scores, ordered completions and swipe geometry. Both [sustained typing traces](Human/README.md#sustained-typing-with-learning-storage) matched across all 51,925 taps.

### First focus in the host

The [presentation probe](Human/README.md#keyboard-reappearance) compared focusing on launch with waiting one second before focusing on the same 440 × 956 point simulator. All six first openings targeted 75, 299 and 347 points in sequence. All twelve repeat openings targeted 347 points directly. Waiting for host launch to finish did not remove the jump.

| Median time from focus to within 1 pt of final height | First opening | Repeat opening |
|---|---:|---:|
| Focus on launch | 469.2 ms | 417.8 ms |
| Focus after one second | 460.6 ms | 414.9 ms |

These are host layout guide samples. They do not isolate the extension's share of the delay or establish a change in animation speed from build 147. The Release extension passed the suggestion transition and height after search checks. The compound typing test initially failed on a profile that had previously undone the same correction. On a fresh clone the same binary corrected the typo, reverted it on Delete and respected the rejection on the next Space.

## Build 147 · Typing with learning enabled

[Reproduction steps](Human/README.md#sustained-typing-with-learning-storage). Compared with [14684ff](https://github.com/yajasmalhotra/ducking/commit/14684ff) on an iOS 27.3 simulator using UIKit spelling and a fresh defaults suite in each process. Results are medians of three runs per build in A B B A A B order. Both builds see 85 ms between synthetic taps, with no wall-clock sleep. Separators include spaces and punctuation.

| Editor metric | Sentences 146 | Sentences 147 | Typo fixtures 146 | Typo fixtures 147 |
|---|---:|---:|---:|---:|
| Median letter | 73.92 µs | 68.71 µs | 66.92 µs | 60.63 µs |
| Letter p95 | 138.96 µs | 128.54 µs | 133.79 µs | 122.92 µs |
| Median separator | 1,049.75 µs | 130.79 µs | 862.25 µs | 126.04 µs |
| Separator p95 | 1,386.79 µs | 202.38 µs | 1,099.58 µs | 257.54 µs |
| Total timed tap work | 4,289.72 ms | 1,446.68 ms | 5,587.40 ms | 2,743.31 ms |
| Whole replay with session changes | 4,296.29 ms | 1,822.11 ms | 5,629.02 ms | 3,890.28 ms |

Learning updates the active model immediately. A serial writer saves aggregate touch offsets and keyed frequency counts, skipping superseded queued snapshots. The whole replay includes clearing each field, refreshing suggestions and waiting for outstanding writes. These costs matter particularly on the 2,500 short typo fixtures. The simulator driver excludes UI rendering, host proxy latency and initial model loading.

The 17,092 sentence taps and 34,833 typo-fixture taps gave byte-identical traces of field text, Shift, Undo, literal spelling, highlight and displayed suggestions. Counts of editor notifications, context reads and replacement checks also matched. This verifies behavior on those fixtures, without measuring on-device frame times or battery use.

In a separate 103,850-tap run (both inputs twice), sampling the simulator benchmark process with `ps` every 250 ms gave observed peak resident sizes of 143.3 MiB and 144.7 MiB respectively. This single comparison includes the simulator runtime and UIKit. It does not establish an iPhone keyboard extension memory budget.

## Build 146 · Swipe matching

Compared with [a93392c](https://github.com/yajasmalhotra/ducking/commit/a93392c) using the local macOS Swift 6.4.4 engine benchmark compiled with `-O`. Each cell is the median of three runs per build, ordered A B B A A B. Both builds ran the same synthetic inputs with one Accelerate thread. These timings cover recognition on finger lift and exclude keyboard rendering and host insertion.

| Phrase replay | Median before | Median after | p95 before | p95 after |
|---|---:|---:|---:|---:|
| Standard | 0.538 ms | 0.478 ms | 1.461 ms | 1.300 ms |
| With history | 0.570 ms | 0.510 ms | 1.705 ms | 1.530 ms |
| Fresh phrases | 0.570 ms | 0.505 ms | 1.436 ms | 1.266 ms |

For this comparison, both benchmark binaries also printed the ordered lowercased candidates after timing each phrase swipe, two-letter swipe, original and additional 100-word run, and imprecise gesture. All 9,672 rows matched byte for byte. The standard replay kept 3,028 first choices correct out of 3,072. Tap repairs stayed at 19/30 automatic and 30/30 including one-tap options. The same preservation case changed (`youre`), and all 50 shorthand cases stayed unchanged.

Across the entire benchmark, including the extra output, median elapsed time fell from 8.35 to 7.42 seconds and retired instructions fell from 109.24 to 89.89 billion. Peak process memory was similar at 38.60 and 38.44 MB. These are local benchmark measurements. The iPhone extension's latency and memory still need device measurements.

## Build 121 · Optional phrase completions

Run `bash benchmark.sh` to replay the [101 sentence openings](Words.swift). The host supplies earlier words, and the benchmark taps the final word at key centers. It checks the highlighted suggestion before Space and the resulting text after Space. The phrase count measures how often Ducking offers a continuation. The test has no labels for what the user intended to write next.

| Local replay | Build 120 | Build 121 |
|---|---:|---:|
| Openings with a highlighted phrase | 0/101 | 18/101 |
| Unexpected edits after Space on those inputs | 0/101 | 0/101 |
| Automatic repairs | 19/30 | 19/30 |
| Repairs available automatically or in one tap | 30/30 | 30/30 |
| Preservation cases changed | 1/50 | 1/50 |
| Shorthand left unchanged | 50/50 | 50/50 |
| Entire swipe phrases correct on the first replay | 980/1,024 | 980/1,024 |

Both runs changed `youre` in the preservation set. These small fixtures do not measure a population-wide false correction rate. The [iOS interaction test](../Tests/Host/KeyboardUITests.swift) also checks explicit acceptance, one-press Delete, continuing with Space and choosing the adjacent emoji.

## Build 106 · Applying highlighted corrections in context

The [paired iOS simulator replay](Human/README.md#contextual-highlights-on-space) compares the editor with a52c7b0, using the same UIKit English spell checker and the same centered taps. The comparison tracked the specific items where Build 105 showed the intended spelling and preserved the typo. The denominator includes completions, possible names, ambiguous contractions and other suggestions that should sometimes remain optional.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) weighted observations | Build 105 | Build 106 |
|---|---:|---:|
| Automatic repairs after a preceding word, out of 12,899 typos | 2,966 | 3,194 |
| Automatic repairs at sentence start, out of 4,352 typos | 790 | 814 |
| All automatic repairs, out of 17,251 typos | 3,756 | 4,008 |
| Correct highlights left unapplied | 5,412 | 5,160 |
| Typos changed to another wrong word | 112 | 112 |
| Correct inputs changed incorrectly, out of 399,712 | 0 | 0 |

All 252 additional fixes came from the original missed set (4.66%). They covered 220 distinct input and context pairs. Of these 252 weighted occurrences, 201 were on the test split. The suggestions stayed the same and every previous fix was retained. All new fixes were neighboring substitutions. The editor also checked that Delete restores the original spelling and that a second Space keeps it. These are repeated public observations, not an estimate of individual typing accuracy.

A new fallback considers an adjacent key or transposition in a verified 6–14 letter tap sequence. A preceding word must support the candidate through a known pair or positive grammatical evidence. At sentence start a familiar target and unusual spelling pattern are required. The editor still checks the system dictionary, user vocabulary, rejections and competing one-edit spellings. It defers when a similarly common plural could explain the input. No new vocabulary, example-specific replacements or network requests were added to autocorrect.

### Where broader rules failed

An early version recovered 1,386 of the missed cases but changed 20 typos into another wrong word and also changed uncommon dictionary words. A narrower version recovered 419 with no new errors on the mobile subset, yet introduced 126 wrong edits on simulated compound inputs that included extra contacts. A 300-fix version avoided those mistakes but added four errors on the second compound sample. Both motion seeds informed the final decision. The final version leaves extra or missing taps to the existing rules and requires supporting context even for very unusual spellings.

| Simulated typing with touch noise | Rows | Correct before | Correct after | Wrong replacements before and after |
|---|---:|---:|---:|---:|
| Neighbor inside the word | 8,000 | 3,555 | 3,866 | 14 |
| Neighbor at a word edge | 8,000 | 2,685 | 2,842 | 33 |
| Two simultaneous errors | 31,850 | 6,028 | 6,028 | 623 |
| Paired clean controls | 47,850 | 47,845 | 47,845 | 5 |

Both builds changed “shands” four times and split “andaman” once on the clean controls. The zero false changes in the centered mobile test therefore cannot be generalized to all typing. No previous correct result was lost. The 72,260 earlier extra, mixed and boundary tap trials also matched. All 14,201 spelling controls and their repetitions after “the” were unchanged. These included 7,547 dictionary neighbors, 6,437 extra-contact controls and 217 earlier spelling controls. The groups can contain overlapping words.

| Simulator editor time in ms, median / p95 / p99 | Build 105 | Build 106 |
|---|---:|---:|
| Letters | 0.062 / 0.121 / 0.173 | 0.063 / 0.123 / 0.175 |
| Final tap | 0.061 / 0.102 / 0.121 | 0.063 / 0.103 / 0.124 |
| Space | 0.130 / 0.205 / 0.266 | 0.135 / 0.219 / 0.313 |

These are medians over four alternating runs per build on 3,722 centered inputs. Measured Space processing increased by 0.005 ms at the median and 0.046 ms at p99 using the unrounded times. The simulator editor benchmark excludes the host, touch delivery and drawing. It does not measure latency on a physical phone.

### Action keys and suggestions

Compared the host's Search, Send, Go, Join, Next and Done screens against the system keyboard on iOS 27.3. Search uses a magnifying glass, Send uses an up arrow, Go and Join use a right arrow, Next uses a neutral chevron and Done uses a checkmark. The host still receives the same submit event. Email and URL suggestions append missing characters on selection. Credential and number fields suppress these offers. Calculation suggestions require an explicit equals sign and a tap to insert.

The Swift suite, both Release builds and iPhone code signature checks passed. All six installed keyboard tests passed on a clean simulator, including Space, Delete, repeated Space, Search submission, email completion and URL shortcuts. Repeating a first-correction test on an editor that had already rejected that spelling kept the original as intended. The UI fixture now allows up to five seconds for the host accessibility value to update.

## Build 105 · Tap scoring and calibration

[Paired replays](Human/README.md#tap-scoring-and-calibration) against 2e0c352. The editor checks which letters are present before loading a possible spelling. It preserves prefix completions and vocabulary order. To score taps it reuses three rows of alignment costs and only looks up a learned key center when it could affect the result. Calibration can move a center by at most 0.24 key units and the distance penalty stops at 2. Tests compared the scores directly with the full alignment matrix for both fresh and shifted profiles, with and without contact coordinates.

The 72,260 contact rows, 20,964 mobile rows and 7,415 additional calibrated trials matched Build 104 byte for byte. Calibration affected 660 of the 1,693 boundary rows compared with an empty profile. On continuous text and error fixtures, the editors agreed after each of 51,925 taps on text, suggestions, Shift and undo availability. This checks for changed behavior, including existing mistakes.

| Simulator editor time in ms, median / p95 / p99 | Build 104 | Build 105 |
|---|---:|---:|
| Centered, Letter | 0.065 / 0.141 / 0.217 | 0.062 / 0.123 / 0.176 |
| Centered, Last tap | 0.063 / 0.110 / 0.162 | 0.062 / 0.103 / 0.124 |
| Centered, Space | 0.143 / 0.284 / 0.406 | 0.131 / 0.211 / 0.289 |
| Boundary, Letter | 0.064 / 0.127 / 0.191 | 0.062 / 0.117 / 0.163 |
| Boundary, Last tap | 0.078 / 0.128 / 0.158 | 0.077 / 0.124 / 0.144 |
| Boundary, Space | 0.194 / 0.348 / 0.401 | 0.136 / 0.308 / 0.342 |
| Centered with calibration, Letter | 0.063 / 0.131 / 0.188 | 0.063 / 0.125 / 0.178 |
| Centered with calibration, Last tap | 0.062 / 0.107 / 0.151 | 0.063 / 0.104 / 0.125 |
| Centered with calibration, Space | 0.206 / 0.282 / 0.363 | 0.195 / 0.233 / 0.304 |
| Boundary with calibration, Letter | 0.064 / 0.126 / 0.178 | 0.063 / 0.117 / 0.164 |
| Boundary with calibration, Last tap | 0.074 / 0.127 / 0.160 | 0.072 / 0.119 / 0.145 |
| Boundary with calibration, Space | 0.204 / 0.339 / 0.404 | 0.150 / 0.307 / 0.354 |

Four alternating runs per build and condition, taking medians of the percentiles. Each run used 3,722 centered inputs or 1,693 inputs with a tap reassigned near a key boundary in the original test. On boundary inputs, median Space time fell by 30% with a fresh profile and 26% with calibration. On centered inputs with calibration, median final tap time increased by about 0.4 µs. Simulator timings exclude host latency and rendering. All timed outputs matched their references.

The Swift suite, both Release builds, iPhone signature verification and six installed simulator keyboard tests passed. The tests exercised adaptive duplicates, extra contacts, previews, suggestion transitions, swipe insertion and typed repairs.

### Since Build 74

A [direct comparison](Human/README.md#comparing-against-build-74) replayed the same centered taps through Build 74 (c6668cd) and Builds 104 and 105. The latter two agreed on every row. The [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) sample covers automatically capitalized sentence openings and lowercase words of 6–14 letters following another word. It weights repeated observations by frequency. The simulator used UIKit English spelling checks, no training between items and no personal data.

| Result | Build 74 | Builds 104 and 105 |
|---|---:|---:|
| Corrected on Space after a prior word, out of 12,899 typos | 2,374 | 2,966 |
| Corrected on Space at sentence start, out of 4,352 typos | 617 | 790 |
| Total automatic repairs, out of 17,251 | 2,991 (17.34%) | 3,756 (21.77%) |
| Intended word in middle suggestion for those typos | 9,187 | 9,999 |
| Typos changed to another mistake | 120 | 112 |
| Correct words changed incorrectly, out of 399,712 | 0 | 0 |

There were 787 gains and 22 lost fixes, for 765 more repairs overall (+25.6%). New fixes included “tommorow”, “suprised” and sentence-opening “Dont”. The keyboard now left some former fixes alone, including “calles” for “called” ten times and “posible” for “possible” twice. It avoided nine wrong edits and made one new wrong edit where “wouldnt” meant “would”. Of the 765 net gains, 596 were on the test split. These results measure immediate corrections on this subset. They do not establish a zero false correction rate on a phone or on less common dictionary entries.

### Which highlights should become automatic?

In the centered mobile replay, 5,412 typos had the correct highlight yet remained unchanged after Space. The table groups **all** unapplied highlights by what would happen if the editor always accepted that kind of suggestion. Counts are weighted by occurrence. The last column counts changes between two valid answers separately.

| Change to input | Typos fixed | Typos changed to another mistake | Correct words spoiled | Valid alternatives |
|---|---:|---:|---:|---:|
| Apostrophe | 406 | 24 | 0 | 0 |
| Missing internal or initial letter | 437 | 52 | 0 | 0 |
| Adjacent swap | 117 | 13 | 0 | 0 |
| Extra letter removed | 540 | 238 | 9 | 0 |
| Substitution | 2,449 | 364 | 554 | 0 |
| Completion | 817 | 1,674 | 239,105 | 2,838 |
| Other | 646 | 1,653 | 2,635 | 108 |

Completions include even a single letter appended to the input. A blanket rule for apostrophes at the start of a sentence would have fixed 401 typos and made 22 wrong edits. A following word could help distinguish “Im going” from “Im am”. This build leaves acceptance rules unchanged.

## Build 104 · Scanning spelling candidates

[Matched replays](Human/README.md#scanning-spelling-candidates) against 6253b5a. The search now reads the letter filter in place. It only loads the spelling from a first- or last-letter bucket when the filter allows an exact comparison. The alternate prefix search still checks rivals with two different endpoints. No dictionary or scoring threshold changed.

| Direct search on 1,693 queries per run | Build 103 | Build 104 |
|---|---:|---:|
| One-edit batch CPU time | 144.9 ms | 12.3 ms |
| Two-edit batch CPU time | 114.4 ms | 34.0 ms |

These are macOS process CPU medians from four alternating runs per build. Machine load varied between experiments, so only compare columns within this table. Both builds returned the same 3,386 decisions. An additional 9,000 endpoint queries per edit budget also matched. For 773 two-end typos the two-edit search found the original spelling as the only rival. All 3,072 ordered swipe outputs were identical.

The first timing sample on a newly booted simulator left “rafaell” unchanged despite highlighting “rafael”. Build 103 did the same on the first isolated replay. Later attempts on both builds corrected it, and a separate UIKit spelling probe accepted “rafael” and rejected the variants. The initial miss remains unexplained. The subsequent complete comparison matched byte for byte on all 72,260 contact rows and 20,964 mobile replay rows, including the undo checks. This measures agreement with Build 103, which still leaves some valid corrections unapplied.

| Simulator editor time in ms, median / p95 / p99 | Build 103 | Build 104 |
|---|---:|---:|
| Letters on 3,722 centered inputs | 0.063 / 0.133 / 0.190 | 0.064 / 0.137 / 0.201 |
| Last tap on centered inputs | 0.063 / 0.109 / 0.160 | 0.063 / 0.110 / 0.167 |
| Space on centered inputs | 0.143 / 0.289 / 0.423 | 0.144 / 0.294 / 0.446 |
| Letters on 1,693 inputs with a reassigned tap | 0.064 / 0.167 / 0.354 | 0.065 / 0.131 / 0.195 |
| Last tap on reassigned inputs | 0.121 / 0.418 / 0.631 | 0.080 / 0.135 / 0.192 |
| Space on reassigned inputs | 0.193 / 0.347 / 0.400 | 0.199 / 0.382 / 0.583 |

Medians of eight runs per build, alternating four times and then repeating with build order reversed. On reassigned inputs the last tap improved at all three percentiles. Space was slower, especially at p99. Centered inputs also measured slightly slower. These are simulator editor timings excluding host and rendering.

The Swift suite, both Release builds, signature verification and six installed simulator tests passed. They covered adaptive duplicates, extra contacts, typed repairs, suggestion transitions, previews and swipe insertion.

## Build 103 · Checking possible spellings

[Replay and timing instructions](Human/README.md#spelling-search-performance). Build 102 (0d73f4b) compared a word with thousands of possible rivals, up to three times on a reassigned tap. Build 103 records which letters occur an odd number of times in each dictionary entry. A substitution can change at most two such counts, an insertion or deletion one, and a swap none. If more letters differ than the edit budget permits, the search skips the entry. Other candidates still go through the original comparison. Personal entries retain the full search.

The filter uses four bytes inside the existing 40-byte record. Tests verified its stride, the top and bottom rows of every bundled swipe and all five swipe weights. During the Swift suite, every filtered entry encountered was also checked against the original comparison.

| Direct search on 1,693 inputs per run | Build 102 | Build 103 |
|---|---:|---:|
| CPU time for one-edit searches | 657.7 ms | 343.8 ms |
| CPU time for two-edit searches | 763.3 ms | 283.4 ms |

These are median batch CPU times from four alternating runs per build on macOS. Both builds found rivals for the same 71 inputs with one edit allowed and the same 1,234 with two edits allowed. The search benchmark forces both checks for every input. Most taps need neither.

The iOS simulator replays matched byte for byte across 72,260 simulated contact rows and 20,964 mobile replay rows. These include the displayed spelling for contact trials or the highlight for mobile trials, the middle suggestion, the text after Space and the undo check. All 3,072 simulated swipe lists matched in order on macOS, including empty responses.

| Simulator editor time in ms, median / p95 / p99 | Build 102 | Build 103 |
|---|---:|---:|
| Letters on 3,722 centered inputs | 0.063 / 0.131 / 0.198 | 0.063 / 0.131 / 0.197 |
| Space on centered inputs | 0.139 / 0.279 / 0.479 | 0.139 / 0.269 / 0.388 |
| Letters on 1,693 inputs with a reassigned boundary tap | 0.064 / 0.192 / 0.464 | 0.065 / 0.169 / 0.352 |
| Space on the same boundary inputs | 0.187 / 0.322 / 0.369 | 0.189 / 0.330 / 0.379 |

The 99th percentile fell 24% for letters in the boundary group and 19% for Space in the centered group. Boundary Space was slightly slower. Medians changed by less than 0.003 ms. Each figure is the median of four alternating runs after builds and host tests finished. Absolute times varied considerably with machine load, so compare only the paired measurements in this table. Timings exclude rendering and live proxy calls.

Both Release builds, local iPhone signature verification and the full Swift suite passed. The installed simulator extension passed `testAdaptiveDuplicate`, `testExtraContacts`, `testTypedRepairs`, `testKeyPreviews`, `testSuggestionTransitions` and `testSwipeInsertion`. These tests check text and interaction behavior. They do not measure animation frame delivery.

## Build 102 · Adaptive duplicate contacts

[Paired iOS editor replays](Human/README.md#adaptive-duplicate-contacts) against 1c5eb46. A touch just inside V after “conne” can become an anticipated C. If the next tap lands on C, the user sees “conneccting”. Space can now repair this to “connecting”. Delete restores the spelling the user saw, and pressing Space again keeps it.

The editor checks that exactly one boundary tap changed, it formed a repeated letter and removing that contact reconciles the physical and displayed spellings. A repair needs an ordinary word, a visible highlight, agreement from the iOS dictionary and no nearby alternative. The initial prototype displaced some correct suggestions, including “citizens” in favor of “citizen”. The final rule preserves competing middle suggestions when a second slip could explain the input or another common ending is plausible. It uses the existing vocabulary and indexes.

| Simulated typing | Build 101 | Build 102 |
|---|---:|---:|
| Correct on the first 4,000 extra boundary taps | 1,164 | 1,276 |
| Correct on 4,000 fresh boundary taps | 1,229 | 1,333 |
| Wrong edits across the 8,000 boundary taps | 1,290 | 1,074 |
| Intended word in the middle across those taps | 5,096 | 5,324 |
| Correct on the earlier 8,000 extra taps | 2,239 | 2,258 |
| Wrong edits on those earlier taps | 121 | 102 |

The boundary test deliberately adds an extra press near a letter. Its error rate does not estimate everyday typing. All 235 changed outputs across both sets matched the target and the middle suggestion. In 111 of those cases the target was already in the middle in Build 101. Every pre-Space spelling was identical between builds. No correct middle suggestion was lost in these tests, and Delete and second Space checks passed.

Both editors made the same changes on 7,926 mixed boundary errors (471 correct, 282 wrong), 1,256 earlier compound errors (16 correct, 162 wrong) and 13,874 dictionary trials with a genuine letter near a boundary (224 wrong). Of the 33,204 paired clean controls, both editors incorrectly split “andaman” into “and a man” once. The other controls were unchanged.

The centered [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) replay was unchanged. Both builds fixed 3,756 of 17,251 typos, made 112 wrong edits and left 5,412 correct highlights unapplied. Neither changed any of the 399,712 valid inputs.

| Simulator editor time in ms, median / p95 / p99 | Build 101 | Build 102 |
|---|---:|---:|
| Letters on 3,722 centered inputs | 0.152 / 0.327 / 0.468 | 0.156 / 0.333 / 0.495 |
| Space on centered inputs | 0.358 / 0.754 / 1.212 | 0.351 / 0.744 / 1.197 |
| Letters on 1,693 inputs with a reassigned boundary tap | 0.139 / 0.273 / 0.398 | 0.152 / 0.453 / 1.084 |
| Space on the same boundary inputs | 0.407 / 0.618 / 0.751 | 0.443 / 0.780 / 0.941 |

Each value is the median of four alternating runs per editor. The timing covers synchronous editor work and excludes host rendering. The boundary subset shows a measurable cost at the tail. All 216 additional repairs in that subset matched the visible highlight in the timing replay.

Both Release builds, local iPhone signature verification and the full Swift suite passed. The installed keyboard passed `testAdaptiveDuplicate`, `testExtraContacts` and `testTypedRepairs` on the simulator. No physical device was used.

## Build 101 · Extra contacts in a word

[Paired iOS editor replays](Human/README.md#extra-taps-on-space) against d68c564. After the normal scorer abstains, Space can accept a highlighted word that removes one internal letter. Ducking requires matching letters on both sides, agreement from the iOS spelling checker and no plausible competing repair within two typing errors. An accidental repeat must have two letters before the repeated pair. Other added taps must explain an unfamiliar four-letter sequence or lead to a very common word with at least seven letters. An exact match in the extended printed vocabulary, an intentional case pattern or an earlier rejection still protects the input. This reuses the bundled indexes.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) replay | Build 100 | Build 101 |
|---|---:|---:|
| Correct after a preceding word, out of 12,899 typos | 2,931 | 2,966 |
| Correct at sentence start, out of 4,352 typos | 787 | 790 |
| Correct highlights left unchanged, across both groups | 5,450 | 5,412 |
| Wrong replacements of typos | 112 | 112 |
| False changes to 399,712 valid words | 0 | 0 |

The mobile replay simulates centered taps on recorded spellings. All 38 additional repairs matched the visible highlight. Examples include “bussiness” → “business”, “problably” → “probably” and sentence-initial “Insteresting” → “Interesting”. Ten gains came from the development split and 28 from the test split. The spellings informed development, so the counts describe these inputs.

| Simulated extra contacts | Build 100 | Build 101 |
|---|---:|---:|
| Correct on the initial 4,000 | 1,001 | 1,077 |
| Correct on 4,000 drawn after tuning | 1,087 | 1,162 |
| Wrong edits on all 8,000 | 121 | 121 |
| False changes to 8,000 paired clean words | 0 | 0 |

Of the 151 additional repairs, 84 fixed repeated taps and 67 removed adjacent-key hits. Every changed result matched the highlighted word and survived the Delete and second Space checks. Separate replays of 113 earlier controls with a potentially eligible highlight produced identical edits.

The first prototype changed the uncommon “beeware” to “beware”. Requiring two letters before a repeated pair prevented that change. The final version left all outcomes on both dictionary screens unchanged, including the existing 38 wrong edits in 2,161 system dictionary entries and 47 in 5,702 SCOWL entries. These lists overlap. The two screened compound samples included 9,204 clean controls, 679 initial errors and 577 additional errors. Both versions kept the controls intact and made 16 correct and 162 wrong repairs on the errors. The screen deliberately selects confusing spellings with one deletion leading to a common word.

A second replay recorded the text immediately before Space. All 2,538 changed outputs in the extra and compound samples matched the first replay. Of the 121 wrong outputs in the extra-contact trials, 103 already contained an unintended duplicate before Space, 17 arose on Space and one involved both. In 57 of the 103 cases the middle option was the intended word. These counts include adaptive key decisions because the editor receives the full touch sequence.

In four alternating 3,722-input runs per editor, median Space time went from 0.336 to 0.301 ms. Median p95 went from 0.658 to 0.606 ms and p99 from 1.019 to 0.993 ms. Individual medians ranged from 0.266 to 0.401 ms, so the comparison does not establish a speedup. The simulator measurements exclude host rendering.

Both Release builds, local iPhone signature verification and the full Swift suite passed. The installed keyboard passed `testExtraContacts` and `testTypedRepairs` on a fresh simulator clone. Delete restored “bussiness” and a second Space respected that choice. The host preserved “beeware”, “ig” and “idk”.

## Build 100 · Protecting uncommon neighbors

[Paired editor replays](Human/README.md#protecting-uncommon-neighbors) against d127e87. When a tap near the edge of G spells “gearless”, Space used to change it to “fearless”. The alternative now stays in the middle without a highlight. A compact table of 1,053 directed pairs covers 1,026 spellings. It adds 31,981 bytes to the bundled context file, including the [SCOWL notice](../Training/SCOWL-Copyright.txt). It can veto an existing repair. Strong context can preserve that repair, as in “she cardies” → “she carries”. Selecting an alternative twice can teach it, and Delete can reverse that preference.

| Outcome | Build 99 | Build 100 |
|---|---:|---:|
| False changes on 734 valid words with one tap near a boundary | 271 | 223 |
| False changes on 1,408 valid words at key centers | 31 | 29 |
| Correct repairs on 17,251 recorded typos | 3,718 | 3,718 |
| Wrong replacements on those typos | 112 | 112 |
| False changes on 399,712 recorded valid words | 0 | 0 |
| Correct repairs on 20,000 simulated neighboring slips | 8,558 | 8,558 |
| Correct repairs on 8,000 additional slips drawn after tuning | 3,197 | 3,197 |

The 734 entries are a deliberately difficult subset of the 1,408 dictionary controls. They include historical spellings. Both builds used the same coordinates. The 48 saved words are a 17.7% relative drop in false changes on this subset. The [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) replay uses simulated key centers and includes examples used during development. Three correct highlights disappeared across the two mobile groups, but the answers stayed in the center. The two groups of simulated slips had 42 and 25 wrong replacements respectively, with no changes to any of their 28,000 paired clean controls. Results on the 8,000 omissions also held at 1,488 correct and 73 wrong.

A separate screen selected 132 rows from 64,000 simulated slips and their paired controls by matching the typed spelling against the new table. All 16 clean inputs survived. Among the 116 slips, correct repairs fell from 14 to 6, with no wrong replacements. An earlier version without the context check kept only 4. The eight remaining misses, including “roding” → “riding”, still offered the intended word in the middle. These trials informed tuning. This screen measures the tradeoff on affected words, not an everyday error rate.

An installed test exposed a sensitivity to the first contact. Its old 44 pt pitch placed the O tap about 2.45 pt to the right of center. The host showed “as orobably” before Space and “as probably” after it. The recorded target was “as probable”. The centered test now uses the measured 43.3 pt pitch. The production touch score still has this ambiguity.

In a separate Build 100 diagnostic, moving the first contact 7% toward the center suggestion on 371 contextual queries gave 36 additional correct repairs when weighted by occurrence. The “as orobably” error appeared, and a wrong change from “yround” to “round” disappeared. The total remained 69 wrong contextual changes. This artificial displacement favors the suggestion by construction. It tests sensitivity, not the expected gain from changing a threshold.

In the final simulator comparison after UI testing, ten fresh processes per editor reached first suggestions in a median 160.02 ms and 157.87 ms respectively. Median peak process memory was 70.08 and 69.80 MiB. Four alternating 3,722-input runs per editor gave median Space times of 0.346 and 0.361 ms, p95 of 0.710 and 0.766 ms and p99 of 1.086 and 1.148 ms. Host load varied sharply. Earlier batches included concurrent compilation and ranged from 56 to 124 ms for first suggestions in Build 100. The editor timing excludes rendering and extension presentation. These measurements do not establish a startup improvement or predict phone latency.

Both Release builds, the local iPhone signature check, and the Swift regression suite passed. The installed simulator keyboard passed `testSingleKeySubstitutions`, `testTypedRepairs` and `testValidNeighbor` on a fresh clone with the corrected pitch. The last test tapped 20 pt to the left of G, confirmed “gearless” survived Space, selected “fearless” in the middle and used Delete to restore “gearless”.

## Build 99 · Single neighboring substitutions

[Paired editor replays](Human/README.md#single-neighboring-substitutions) against 20d26f9. Space can now apply a highlighted correction such as “pribably” → “probably” or “securitt” → “security” even if the input contains familiar four-letter sequences. A first-letter repair requires an unusual beginning. Last-letter repairs exclude changes to or from a final “s”. An isolated tap moving toward a neighboring key can support a weaker spelling match. This uses the personalized centers for that contact. The new cases still require agreement from iOS and check competing words up to two typing errors away.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) occurrences | Build 98 | Build 99 |
|---|---:|---:|
| Corrected after a preceding word, out of 12,899 typos | 2,909 | 2,931 |
| Corrected at sentence start, out of 4,352 typos | 781 | 787 |
| Correct contextual highlight left unchanged, out of 6,989 | 4,206 | 4,184 |
| Wrong replacements across both groups | 112 | 112 |
| False changes to 399,712 valid words | 0 | 0 |

The 28 additional repairs covered 26 spellings. Eight were in the development split and 20 in the test split. These spellings informed development. The mobile runs simulate key-center taps. Both builds showed the same suggestions and highlights, and every changed result matched the highlight.

| Simulated contacts | Build 98 | Build 99 |
|---|---:|---:|
| Correct repairs in 16,000 internal slips | 7,177 | 7,197 |
| Correct repairs in 4,000 first or last key slips | 1,343 | 1,361 |
| Wrong replacements on the 20,000 slips | 42 | 42 |
| False changes to 20,000 paired clean controls | 0 | 0 |
| Correct repairs on 8,000 omissions | 1,488 | 1,488 |

A prototype allowed an isolated edge tap to overrule alternatives two edits away. It confused “fractured” with “fractures” and introduced other wrong replacements. A second prototype allowed too many initial substitutions. It changed “yappiness” and chose “probably” for a recorded “orobably” intended as “probable”. Both were discarded. The new controls retain both forms of ambiguity. In a separate draw of 254,012 mixed trials, 1,319 met the neighboring-key screen. The builds made identical edits on all 1,319, including 489 wrong replacements. This screen deliberately concentrates on ambiguous inputs.

The centered dictionary controls had 31 false changes in 1,408 entries in both builds. Of the unchanged spellings, 734 had a highlighted one-letter alternative. Moving one contact 46% of the way toward that alternative produced 271 false changes in each build. Recording the pre-Space spelling confirmed all 271 occurred on Space. These controls include rare and historical words selected specifically for confusion with a common word. They measure a vulnerability to overcorrection and cannot estimate its prevalence in everyday typing.

Across eight alternating 3,722-input runs, median Space time went from 0.1382 ms to 0.1385 ms. The median 95th percentile increased from 0.266 to 0.275 ms and the 99th from 0.385 to 0.412 ms. The extra checks have a small measured cost on the slower inputs. These editor timings exclude host and rendering work.

Both Release builds, the local iPhone signature check, the Swift suite and four installed simulator tests passed. The keyboard corrected “the securitt”, “will pribably” and sentence-initial “intetesting”. Delete restored “the securitt” and a second Space preserved the rejection. The host kept “as orobably”, “ig” and “idk” intact.

## Build 98 · Missing letters in uncommon spellings

[Paired editor runs](Human/README.md#missing-letters-in-uncommon-spellings) against 42e7d8f. A misspelling like “suprised” can occur often enough in books to enter the extended vocabulary. The bar highlighted “surprised” while Space preserved the original. If the main scorer abstains, the editor can now restore one internal letter in a rare printed spelling of at least seven letters. It requires a highlighted common word or inflection, agreement from the iOS spelling checker and no close rival. A recognized name, a personal spelling or rejection still vetoes this fallback. The change uses the existing index and adds no word list.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) occurrences | Build 97 | Build 98 |
|---|---:|---:|
| Corrected after a preceding word, out of 12,899 typos | 2,856 | 2,909 |
| Correct highlight but unchanged on Space, out of 6,989 | 4,259 | 4,206 |
| Corrected at sentence start, out of 4,352 typos | 781 | 781 |
| Wrong replacements across both groups | 112 | 112 |
| False changes to 399,712 valid words | 0 | 0 |

Of the 53 additional repairs, 44 were “suprised”, three “ocurred”, two each “infomation” and “immediatly”, one “resonable” and one “aproach”. That is six distinct input spellings. The development split gained 13 and the test split gained 40. These recordings informed development. Suggestions and highlights were unchanged. Ambiguous “suprising” still requires a tap because “uprising” is also one edit away.

On 8,000 simulated omissions, correct replacements rose from 1,482 to 1,488. Wrong replacements stayed at 73 and the 8,000 clean controls had zero false changes. The earlier 7,064 compound and clean cases with exact printed matches were unchanged. The previous mixed sample gained 17 correct repairs. A fresh draw of 317,230 simulated trials yielded 5,334 exact matches, with 12 additional correct repairs and no other output changes. Six of its 4,186 clean cases still changed incorrectly, repeated occurrences of “shands” and “tempel”. The dictionary and sentence controls retained 71 false changes in 29,148 spellings and three in 3,431 respectively.

On the 401 generated word pairs where both spellings occur in print, the keyboard chose the generator’s intended word 128 times, up from 112. The shorter form may be intentional. This diagnostic cannot establish real-world accuracy. The simulations reuse sentences and overlap, so gains across groups cannot be added.

Of the 4,206 missed contextual repairs with a correct highlight, 2,047 differ by a single substitution. The mobile scorer now estimates what would happen if Space applied every currently skipped highlight of that shape. On the same contextual replay, that would also change 268 valid words and introduce 265 wrong replacements of other typos. This is a diagnostic only. No blanket substitution rule ships.

Eight alternating runs of 3,722 contextual inputs gave median Space times of 0.142 ms before and 0.137 ms after. Median 95th percentiles were 0.281 and 0.266 ms. These are simulator editor times. They exclude rendering and host communication, and the small differences do not establish a speedup on hardware.

Both Release builds, local iPhone signature verification and the full Swift suite passed. The installed simulator extension passed four host tests covering missed taps, the new repair, learned corrections and typed edits. Space corrected “am suprised”, Delete restored the original, a quoted “immediatly” persisted in a new field and “retuning” stayed intact.

## Build 97 · Uncommon typed spellings

[Paired simulator replays](Human/README.md#uncommon-typed-spellings) against 8cf87ef. Some automatic corrections ignored exact matches in the extended vocabulary. For instance, “the asturian” became “the austrian”. The keyboard now checks the existing packed word and frequency band before applying a repair. Multiple edits to an exact match require confirmation. An input in the first 150,000 printed words also takes precedence over a replacement outside the first 12,000 conversational words. A single slip toward a common word can still be repaired, as in “have recieved”. This adds no word list to the app.

| Input group | Build 96 false changes | Build 97 false changes |
|---|---:|---:|
| 29,148 lowercase dictionary spellings after “the” | 84 | 71 |
| 3,431 distinct spellings in their first sentence context | 5 | 3 |
| 8,000 clean words in the paired omission tests | 1 | 0 |
| 399,712 valid mobile word occurrences | 0 | 0 |

The first two groups only include exact matches in the extended vocabulary. Some entries are archaic. Groups overlap, so their improvements cannot be added. The sentence cases recovered were “asturian” and “scheerer”. The remaining three errors were “fronte”, “shands” and “tempel”. The [mobile replay](https://huggingface.co/datasets/MostLime/typing37k-clean) retained 3,637 correct fixes and 112 wrong replacements of 17,251 typo occurrences.

A first pass also suppressed highlights for multi-edit alternatives. It lost 174 correct contextual highlights. Keeping these alternatives eligible for highlighting restored the original 6,989 correct highlights after a preceding word and 2,056 at sentence start. On clean dictionary and sentence spellings, 988 and 177 competing highlights were removed respectively. The alternative stayed in the center.

Screening 506,176 earlier compound and clean trials yielded 7,064 exact vocabulary matches. Screening a fresh draw of 317,210 mixed and clean trials yielded 5,414 matches. The two keyboards produced identical text on these subsets. Across both, three correct suggestions lost their highlight (“squadrons”, “clarissa” and “tierney”), but all three stayed in the center. On the 8,000 simulated omissions the same 1,482 repairs and 73 wrong replacements remained.

An early version lost one learned repair in 7,357 scripted repeated-choice cases. The final version respects repeated acceptance when the scorer proposes the same correction. It produced identical text to Build 96 on all 7,357 cases. A manual selection of an eligible spelling repair can now be reversed with Delete even with history disabled. Undo after a learned repair still prevents a repeat change.

With Xcode idle, eight runs of the same 3,722 inputs in order 96, 97, 97, 96, 97, 96, 96, 97 gave median Space times of 0.139 and 0.140 ms. The median 95th percentile was 0.271 and 0.275 ms respectively. These are simulator editor times and exclude rendering and host proxy overhead. Both Release builds, local device signature verification and the full Swift suite passed. On the installed simulator extension, Space kept “the asturian”, a tap selected “the austrian”, Delete restored the original and “have recieved” corrected to “have received”. The separate repeated-choice test confirmed learning and rejection across fields.

## Build 96 · Missed taps inside a word

[Paired iOS 27.3 simulator replays](Human/README.md#missing-letters-on-space) against ae431df. When the editor would leave a word unchanged, it can now fill one internal gap if the highlighted word keeps at least two letters on each side. The spelling must be unknown, iOS must agree with the change, and no plausible competing spelling within two typing slips can remain. For less common targets, only a missing vowel in a group of consonants qualifies. There are no per-example spelling overrides.

| Recorded [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) occurrences | Build 95 | Build 96 |
|---|---:|---:|
| Fixed out of 12,899 typos after another word | 2,849 | 2,856 |
| Correct highlight left unchanged out of 6,989 after another word | 4,266 | 4,259 |
| Fixed out of 4,352 sentence-opening typos | 779 | 781 |
| Wrong replacements of typos across both sets | 112 | 112 |
| False changes to 399,712 valid occurrences | 0 | 0 |

The nine additional fixes span six distinct input and context pairs. All matched the active highlight. Five of the seven additional contextual fixes were in the test split. No correct fixes were lost.

| Simulated contacts | Build 95 | Build 96 |
|---|---:|---:|
| Fixed out of 4,000 internal omissions used in development | 723 | 746 |
| Fixed out of 4,000 fresh internal omissions | 723 | 736 |
| Wrong replacements across the two omission sets | 73 | 73 |
| False changes across 8,000 paired clean spellings | 1 | 1 |

The clean error in both builds changed lowercase “asturian” to “austrian” after “the”. The simulator's English checker rejected both “asturian” and “Asturian”. The generator reuses a sentence pool, so the fresh trials can repeat target words. Neither the recorded nor simulated sets estimate accuracy on a particular person's phone.

A prototype allowed any missing letter for all eligible ranks. It added three false replacements on 332 dictionary controls. The final version changed none of the baseline outputs on those 332 controls or 729 screened compound trials. The baseline still made nine wrong dictionary changes. The editor checked Delete and a second Space for every replacement in the 38,025 replay rows. All passed.

With Xcode idle, 3,722 contextual inputs were replayed in order 95, 96, 96, 95, 96, 95, 95, 96. Median Space time across runs stayed at 0.139 ms. The median of the four 95th percentiles rose from 0.269 to 0.286 ms. The 99th percentiles ranged from 0.374 to 0.381 ms before and 0.390 to 0.479 ms after. These are simulator editor costs, excluding keyboard presentation and the host text proxy.

The Swift suite, both Release builds and local iPhone signature check passed. Four installed extension tests passed on the 440-point simulator. In the new test, Space repaired “be competitve” and “law enforcment”, Delete and a second Space kept the rejected spelling, and “the reigion” remained unchanged.

## Build 95 · Reuse unchanged letter labels

The [letter label fixture](Human/README.md#letter-label-updates) alternated two sets of suggestions 20 times. On the 440 × 956 simulator the previous board rebuilt letter labels 988 times across 38 board updates. The new board rebuilt them zero times across 37 updates. The initial render is excluded. All six subsequent changes to Shift, symbols and trackpad mode refreshed all 26 letters. A deliberately broken layout failed the key-position check. This counts SwiftUI work and does not measure GPU frames, battery life or tap latency.

### First-opening investigation

Temporary instrumentation in a separate simulator build showed the keyboard process surviving three launches of the host. In four separate process starts the predictor was ready 61–64 ms after editor initialization. The touch grid registered 182–184 ms after initialization. These are internal timestamps on the previous implementation. Registration can precede visible presentation. An experiment deferring the spelling checker shifted work to later in the opening and was discarded.

The final comparison used uninstrumented Release extensions and the [host guide probe](Human/README.md#keyboard-reappearance). Each trial terminated the test host, installed one keyboard, then launched the host with two repeat openings. Order was 94, 95, 95, 94, 95, 94, 94, 95. Each measurement starts at focus. The same simulator used dark appearance, standard text and a 75 point system footer throughout.

| Host guide measurement | Samples per build | Build 94 median | Build 95 median |
|---|---:|---:|---:|
| First request for final height | 4 | 583.1 ms | 579.3 ms |
| First opening within 1 pt of final height | 4 | 592.7 ms | 589.1 ms |
| Largest rise between samples on first opening | 4 | 224.5 pt | 224.3 pt |
| Repeat opening within 1 pt of final height | 8 | 422.2 ms | 418.2 ms |

Every initial opening reported 75, 299 and 347 points in sequence. The first trial took 1,225 ms to settle, and the other seven took 568–595 ms. The small differences between medians do not establish a startup speedup. The first-opening jump remains visible in the host measurements.

Both Release builds passed, including local iPhone signature verification. The full regression suite passed. On the 440-point simulator the installed extension passed mode switches, adaptive tap boundaries, key previews, swipe insertion and typed repairs. In dark-mode recordings the most common keycap edges on four sampled horizontal lines agreed within one point of Build 94.

## Build 94 · Switching panels

In the [402 × 253 point fixture](Human/README.md#panel-changes), the spacebar's touch frame previously moved up 8.25 points and grew from 50 to 51.25 points on entering emoji. It now keeps the same position and height. In a synthetic interrupted hold, the driver requested ABC 35 ms after starting Delete, with a 120 ms repeat delay. The old handlers deleted six characters by the end of the test. The new handlers deleted one and cleared the repeat task. Both normal and forced Reduce Motion paths passed. A temporary full-width variant on a 756 point iPad mini simulator also kept its 56 point bottom row fixed. This test bypasses UIKit touch delivery.

The installed Release extension on a 440 × 956 point iPhone simulator passed switching between letters, digits, alternate symbols, emoji, tools and pin selection, in light mode and dark mode with larger text. Separate tests passed for tapping the edge of the tenth emoji column, scrolling and returning to typing, key previews, toolbar navigation, typed repairs and swipe insertion. Recordings showed complete emoji columns after scrolling. The full suite and both Release builds passed, including iPhone code signature verification.

### First opening remains uneven

The [presentation probe](Human/README.md#keyboard-reappearance) followed the host's keyboard guide on the same simulator in dark mode with standard text. Four blocks ran in order 94, 93, 93, 94. Each block reinstalled that build, then launched the host three times with two repeat openings per launch. Times are medians from focus to the first sample within one point of the final height.

| Host guide | Observations per build | Build 93 | Build 94 |
|---|---:|---:|---:|
| First launch after installation | 2 | 614.4 ms | 914.0 ms |
| First opening on subsequent launches | 4 | 511.0 ms | 495.7 ms |
| Reopening within the same launch | 12 | 420.4 ms | 421.7 ms |

Every first opening went through 75, 299 and 347 points. Reopenings targeted 347 points directly. The largest sampled rise on subsequent launches was a median 231.1 points before and 281.5 after. Display-link sampling can miss intermediate positions. A separate experiment enabling self-sizing and reporting preferred content size still produced the intermediate heights and was discarded. Both post-install launches were slower on Build 94, including time before the first footer request. The small sample cannot isolate the cause or establish physical phone performance.

## Build 93 · Suggestion bar

Two choices used to lose their entire empty right column when the labels crossed a width threshold. In a 360 point suggestion area with a 120 point completion, increasing the first measured label from 120 to 121 points moved the completion center from 180 to 270.25. The revised layout moves it from 193.5 to 194.5, giving up the empty space gradually. These numbers come from the layout math. The regression suite sweeps 231 label widths at each of five available widths, checking adjacent steps, centering with room to spare, label fit and minimum touch targets.

The 85 ms entry effect applies to the glass behind a newly mounted correction. The word and its touch target update immediately. In a light-mode recording the highlight behind “Really” expanded over multiple frames with the text stationary. This checks visual continuity on a simulator, not hardware frame timing. Reduce Motion skips the entry effect and button scaling.

On a disposable 440 × 956 point iPhone simulator, `KeyboardUITests/testSuggestionTransitions` typed `reciever` and `enviornment` and selected the center item after each. The installed Release extension inserted “Receiver” and “Environment” with a trailing space in light mode and in dark mode with larger system text. Separate tests passed for a competing completion, a contraction and its undo, swipe insertion and the system shortcut. The full regression suite, both Release builds and the iPhone code signature check passed.

## Build 92 · Key preview animation

The [installed keyboard and burst tests](Human/README.md#key-previews) cover tap feedback, held alternatives, rapid rollover and cancellation. Build 91 removed its preview after a 62 ms pause. Build 92 displays the letter immediately, lifts it from the key over 65 ms and fades it out over 55 ms after 25 ms of release time. Reduce Motion skips the lift. A new press replaces the old preview immediately, including two consecutive presses of the same key. Each release can dismiss only its own preview.

In a light-mode simulator recording of two G presses, a 4 × 3 point sample at (220, 682) went from luma 235 directly to 207 on both releases in Build 91. In the new preview it went through 221 and 212 on one release and 217 and 209 on the other. These are observations from a variable-rate screen recording on a 440 × 956 point iPhone simulator. They verify intermediate displayed states and do not establish physical latency or frame rate.

The installed extension passed the edge and accent sequence in light and dark appearance, including a larger text setting. The final dark-mode Release also passed inserting a swipe between words and typed corrections with undo. Both Release builds, the iPhone signature verification and the full regression suite passed.

The standalone SwiftUI fixture passed all 33 burst taps in order, including repeated presses and same-update releases. Swipe dismissal, interrupted accent selection and preview disabling also passed. The final checks used a 440 point iPhone simulator and a 756 point iPad mini simulator. The tablet fixture forced the Reduce Motion path for the preview. These synthetic calls bypass UIKit touch delivery.

## Build 91 · Keyboard presentation and reopening

[Editor and installed host measurements](Human/README.md#keyboard-reappearance) on an iOS 27.3 simulator. The extension now builds one board with the actual keyboard controls and pins its height independently of the system's temporary container sizes. In a diagnostic build the 440 point wide board stayed 272 points tall as UIKit supplied container heights of 956, 224 and 272 points. The bottom edge follows the container. Temporary layout logging was removed before the Release comparison.

| Host layout guide | Build 90 | Build 91 |
|---|---:|---:|
| First opening, time to final height request | 314.0 ms | 282.1 ms |
| First opening, within 1 pt of settled | 508.4 ms | 487.3 ms |
| First opening, largest observed rise between samples | 234.6 pt | 234.2 pt |
| Repeat opening, within 1 pt of settled | 427.9 ms | 425.7 ms |

These are medians from three launches of the test host per build with two reopenings each, in order by build. Timing starts at the focus marker. The first launch immediately after installation was recorded separately and took 1,343 and 611 ms respectively to settle. That single pair used different footer heights. Across the eight launches the system first supplied a 75 or 92 point footer, then added 224 points and finally another 48 points. All 16 reopenings targeted the final height directly. The host's large initial movement remains. The small sample, display-link sampling and simulator variability preclude a claim of smoother system animation on a phone.

The full editor now reuses bundled weights and indexes across controllers within the extension process. A separate simulator benchmark alternated ten new editors per path in the same executable. First suggestions took a median 50.73 ms when rebuilding and 0.041 ms when sharing a previously loaded base. This excludes the first controller's model load, host communication and rendering.

For a returning editor with unchanged preferences, the median of two 31-run medians fell from 10.25 to 1.29 ms with 2,048 synthetic imported names and 64 personal words. With 128 names it fell from 0.81 to 0.11 ms. The empty case remained around 0.014 ms. A new editor still prepares its own personal entries. The shared base contains only bundled data.

Both Release builds passed and the iPhone signature verified. The full regression suite passed with per-editor models, including separation of personal entries, switching into credential fields, and invalidating edited or deleted words. The installed simulator keyboard passed compound typo correction, swipe insertion, tools panel navigation and typed repair tests.

## Build 90 · Sustained typing

[Per-tap simulator replay](Human/README.md#sustained-typing) against 3b48335 on iOS 27.3. Each column is the median of six runs of the same 300 sentences. Each group of four used builds 89, 90, 90, 89. Every run started a fresh process and waited for prediction loading before timing.

| Work across 17,092 taps | Build 89 | Build 90 |
|---|---:|---:|
| Median letter | 92.48 µs | 62.60 µs |
| Letter p95 | 176.21 µs | 123.88 µs |
| Letter p99 | 218.46 µs | 180.98 µs |
| Median separator | 269.83 µs | 250.67 µs |
| Separator p95 | 346.31 µs | 320.21 µs |
| Separator p99 | 414.10 µs | 379.98 µs |
| Total measured editor time | 2,238.47 ms | 1,711.69 ms |
| Observable change notifications | 36,998 | 17,497 |
| Context reads | 40,153 | 34,185 |
| Replacement eligibility checks | 6,075 | 6,075 |

The editor spent 23.5% less time handling taps and reading suggestion state. It skips impossible edit distances using a distinct-letter mask, preserves longer prefix completions, precomputes the opening shortlist and scans only the last two context words. It also reuses a verified post-insertion snapshot and avoids redundant Shift publications. The editor still checks the document before erasing an autocorrected token.

The 17,092 sentence taps and 34,833 additional taps from mobile and single-slip fixtures produced byte-identical traces across builds. They cover text, Shift, undo availability, literal, highlight and displayed options. This checks behavior against the previous build, including its remaining mistakes. The simulated editor uses UIKit spelling and an in-memory host. The measurements exclude proxy latency, drawing and presentation. A change notification does not necessarily cause a separate frame.

In a separate [startup check](Human/README.md#fresh-process-prediction-startup) with ten new processes per build, median first suggestions took 55.38 ms on Build 89 and 55.83 ms on Build 90. Process CPU time was 71.75 and 72.50 ms respectively. Peak resident memory was 69.72 and 69.54 MiB. These small differences fall within the spread of the runs. Both Release builds and the iPhone signature verification passed. The full regression suite and installed simulator tests for adaptive boundaries, compound typing and typed repairs passed.

## Build 89 · Faster prediction startup

[Fresh-process editor benchmark](Human/README.md#fresh-process-prediction-startup) against debfa27 in the iOS 27.3 simulator. Each column reports the median of ten new processes. Runs alternated in groups of four, first 88, then 89 twice, then 88 again.

| Startup measurement | Build 88 | Build 89 |
|---|---:|---:|
| Synchronous editor setup | 2.94 ms | 3.14 ms |
| First nonempty suggestions, including setup | 106.56 ms | 55.86 ms |
| Total CPU time through first suggestions | 108.85 ms | 72.57 ms |
| Peak process resident memory | 71.12 MiB | 69.72 MiB |

The loader scans UTF-8 tables by row, reduces sorting and repeated dictionary lookups, and builds two prefix indexes together. A second worker decodes language weights while the main prediction worker prepares word lists. The caller waits for both before publishing the predictor. In a separate comparison the serial version of the optimized loader took 67.92 ms and the parallel one took 55.30 ms. Synchronous setup varied by a fraction of a millisecond. The benchmark excludes keyboard presentation, rendering and IPC. It uses a fresh editor with no personal data and does not measure total launch time on an iPhone.

All twenty processes displayed **And / The / To**. A separate comparison of 250,826 lines of indexed data matched byte for byte, including ordered completion buckets, word and phrase scores, short paths and swipe geometry. The full suite passed, including taps made while the model was loading. Both Release builds passed, as did the signed iPhone build verification and the installed simulator keyboard tests for compound typing and typed repairs.

## Build 88 · Correcting a neighboring key on the first try

[Paired simulator replays](Human/README.md#neighboring-keys-on-first-use) against f7c7fbc. After the normal correction path abstains, Space can now apply the highlighted replacement when an internal neighboring tap explains all the unfamiliar letter sequences in an unknown 6–14 letter spelling. The target must be among the 12,000 most frequent ranked words. UIKit must reject the input and accept the suggestion. Another plausible spelling within two typing slips blocks the change.

| iOS 27.3 replay | Build 87 | Build 88 |
|---|---:|---:|
| Fixed out of 12,899 contextual typos | 2,821 | 2,849 |
| Correct highlight left unchanged out of 6,989 | 4,294 | 4,266 |
| Wrong replacements of contextual typos | 69 | 69 |
| Fixed out of 4,352 sentence-opening typos | 777 | 779 |
| Wrong replacements of opening typos | 43 | 43 |
| False changes to 399,712 valid tokens across both mobile sets | 0 | 0 |
| Fixed out of 4,000 simulated neighboring slips used in development | 1,797 | 1,818 |
| Fixed out of 4,000 held-out neighboring slips | 1,747 | 1,771 |
| Wrong replacements across the two simulated slip sets | 14 | 14 |
| False changes to 8,000 paired clean inputs | 0 | 0 |

The mobile sets weight recorded [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) spellings by occurrence. Touch coordinates are simulated. Single-slip results count each generated trial once. All changed mobile results matched the active highlight. No fixes were lost. Delete and a second Space respected the original spelling in all 43,298 replay rows.

A prototype that checked only one-edit alternatives introduced three wrong changes on 399 dictionary controls and 34 on 490 screened compound cases. The stricter check changed none of those cases. Of 253,222 additional generated rows, 1,028 matched the candidate screen. All 1,028 produced unchanged results. These are difficult subsets. The baseline still changed 21 dictionary entries and made 255 wrong replacements in the additional compound subset. The separate 1,506 clean words, 255 texting terms and 1,062 lowercase terms stayed intact.

Alternating four runs of 3,722 mobile queries gave 95th-percentile Space times of 0.47–0.77 ms before and 0.52–0.57 ms after. These measure the editor in a simulator under varying host load. Physical keyboard latency, rendering and host text proxy calls are outside this measurement.

The full suite, simulator Release build, signed iPhone build and two host tests passed. In the installed keyboard, **hopefylly** became **Hopefully** at sentence start and **were expecred** became **were expected**. Choosing the quoted spelling for a later occurrence blocked the same correction in a fresh field. This fixes a case where confirming a temporary draft spelling could swallow a rejection. The previous context model already repairs **the movemdnt** while abstaining on the isolated input. The test checks contextual behavior separately from **the purpoees**, where the intended ending is ambiguous.

## Build 87 · Learning repeated corrections

[Scripted selection replay](Human/README.md#repeated-correction-choices) against 05cb52e in the iOS 27.3 simulator. The editor saw two taps on the same visible alternative in separate fields, followed by a third attempt with Space. The script used the previous version's center suggestion without consulting the target. These counts describe distinct Typing37k-clean spelling and context pairs, with no frequency weighting.

| Applied the selected word on the third attempt | Build 86 | Build 87 |
|---|---:|---:|
| Selection matched the intended repair in 3,202 cases | 566 (17.7%) | 2,153 (67.2%) |
| Original spelling was valid in 2,445 cases | 0 | 0 |
| Selection disagreed with the target or intent varied in 1,742 cases | 32 | 165 |

A broader two-edit prototype changed 32 valid inputs after two wrong picks. Restricting the new rule to a single typing slip or a unique three-letter rearrangement removed these changes. No previously learned fix was lost in this replay. Delete restored the spelling and Space respected the rejection after every automatic change.

Repeated wrong selections can teach the wrong preference. For instance, selecting **toward** twice for **foward** can teach **toward** even when the recorded target was **forward**. Real users' selection accuracy is unknown.

With no selections, all 18,607 contextual queries matched Build 86 byte for byte, including highlights, suggestions and undo. Weighted by recorded frequency, 2,821 of 12,899 typos were fixed, 69 received a wrong edit, and 260,639 valid tokens stayed intact. Space still left 4,294 correct highlights uncommitted.

Both host UI tests passed on a fresh simulator clone. Selecting **fuchsia** for **fuschia** twice triggered the automatic correction on the third attempt. Delete restored the input and a fresh field respected the rejection. The existing first-use checks for **tommorow** and **seperate** also passed.

## Build 86 · Correcting the visible suggestion on Space

[Paired iOS editor replays](Human/README.md#ios-spelling-agreement) against c571697. Both versions ran with UIKit's English spell checker in the iOS 27.3 simulator. Earlier Mac runs omitted that check, so the Build 85 baseline here differs from the one below.

A rare spelling in subtitle data used to block a correction even if the keyboard displayed the intended word. The new fallback requires a fully tapped word of 7–14 letters, a frequent visible alternative, a plausible internal spelling error and no close rival. It checks that iOS rejects the input and accepts the alternative. It never requests ranked guesses from UIKit. An offline editor without a system dictionary skips this step.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) replay | Build 85 | Build 86 |
|---|---:|---:|
| Corrected out of 12,899 typos after a preceding word | 2,671 | 2,821 |
| Wrong replacements of those typos | 69 | 69 |
| False changes to 260,639 correct words | 0 | 0 |
| Correct center suggestion left unchanged out of 7,721 | 5,057 | 4,907 |
| Correct active highlight left unchanged out of 6,989 | 4,325 | 4,294 |
| Corrected out of 4,352 automatically capitalized opening typos | 775 | 777 |
| Wrong replacements of those opening typos | 43 | 43 |
| False changes to 139,073 correct openings | 0 | 0 |

All 150 additional contextual repairs matched the center suggestion. Of these, 31 were actively highlighted and 119 were displayed beside the quoted spelling without a highlight. The latter group comprised recurring misspellings of tomorrow, separate and occurred. The gains cover 24 distinct misspellings across 49 distinct word and context pairs, weighted by occurrence. The test split accounted for 87 of the additional fixes. No previous fixes were lost. Five contextual cases with a correct highlight still received a different wrong replacement in both builds.

The new rule left the results unchanged on 590 screened dictionary entries, including 15 existing false corrections, and on 1,506 clean words, 255 texting terms and 1,062 lowercase terms. A broader trial had introduced false edits. Rechecking possible inflections prevented three errors on the development draw. Of 126,452 generated rows from two additional seeds, 655 passed the initial pattern screen. Replaying those rows produced no changed words. These simulations are a check on regressions, with no measured benefit on that sample.

Across alternating runs of 3,722 mobile inputs, Space took 0.79–0.90 ms at the 95th percentile in Build 85 and 0.85–0.86 ms in Build 86. Cold starts and machine load varied. These are warm simulator editor measurements and exclude rendering, the proxy to a host app and physical hardware.

The signed iPhone build, simulator build and Swift suite passed. The Release keyboard in a separate simulator host corrected “tommorow” at the beginning of a sentence and “seperate” after a preceding word. Delete restored the exact original, and a second Space kept the rejected spelling. The double-consonant host test passed in the same run.

## Build 85 · Double letters and suggestions left unchanged

[Paired editor replays](Human/README.md#double-consonants-and-highlighted-suggestions) against 7abe90d. Ducking can now accept the highlighted suggestion on Space when a frequent word's internal double consonant got one or three taps. This path requires at least two letters on each side, a complete run of verified taps and no competing spelling within one edit. It leaves manual capitals, protected spellings, stretched vowels and longer runs alone.

| Replay | Fixed, 84 → 85 | Wrong replacements, 84 → 85 |
|---|---:|---:|
| 12,899 contextual mobile typos | 2,666 → 2,690 | 70 → 70 |
| 4,352 mobile opening typos | 848 → 850 | 53 → 53 |
| 4,859 simulated extra taps | 0 → 201 | 0 → 0 |
| 4,859 simulated missing taps | 312 → 333 | 49 → 49 |
| Same extra taps with automatic Shift | 0 → 201 | 0 → 0 |
| Same missing taps with automatic Shift | 16 → 58 | 30 → 30 |

On [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean), 19 of the 24 additional contextual repairs were in the test split. No fixes were lost. Both builds kept all 260,639 correctly typed contextual words and 139,073 correct openings. These are frequency-weighted text samples replayed with simulated center taps. The mobile subset includes real words that differ from the intended word.

The new highlight audit found 6,989 contextual typos with the right option highlighted before Space. Build 85 left 4,306 of them unchanged and made five different wrong replacements. The highlight can represent a completion or a competing spelling of a valid word. Applying every highlight would also alter correct input.

The two double-letter runs left 1,673 emphasis controls and 4,859 four-letter repeats unchanged apiece. On 6,191 clean words the same four false edits remained with context and the same one with automatic Shift. Every new simulated fix matched the central preview and passed Delete and re-Space. Manual Shift output stayed identical on 5,746 earlier cases. All 255 texting controls and 1,062 lowercase terms stayed intact.

The signed iPhone and simulator Release builds passed. In the simulator host the extension repaired an extra tap at a sentence opening and a missing tap after a preceding word. Delete restored the original spelling and the next Space respected the rejection.

## Build 84 · Adaptive tap areas and two-error words

### How much do adaptive tap areas help?

[Same-build comparison](Human/README.md#adaptive-tap-areas) with the setting off and on. Both runs use the same three seeds and key positions. Only the shared hit boundaries move. Automatic corrections remain enabled in both committing runs.

| Simulation | Fixed | Adaptive | Improved | Regressed |
|---|---:|---:|---:|---:|
| Wrong letters in 70,127 taps before Space | 1,039 | 788 | 268 | 17 |
| Wrong words in 12,600 separate trials with Space | 419 | 337 | 84 | 2 |
| Wrong words with consistent directional drift, 2,100 trials | 157 | 95 | 63 | 1 |
| Wrong texting abbreviations, 2,100 trials | 38 | 35 | 3 | 0 |

The final two rows are subsets of the second. Both settings got all 12,540 centered taps right. Adaptation introduced 14 errors on otherwise correctly tapped words before Space. In the separate committing runs both settings lost the same three of 11,632 words whose raw taps spelled the intended word. These simulations test the tradeoff at shared boundaries. They do not measure a specific person's improvement.

On the iOS 27.3 simulator, the installed extension initially gave M for a tap 2.25 points inside M after “good mor”. After four repetitions of “good morning”, the same tap gave N. A center tap still gave M.

### When one of two errors is at the start or end

[Editor replays](Human/README.md#first-and-last-letter-errors) against 2b2e23e. After existing corrections abstain, a complete run of 7–14 tapped letters can use the highlighted candidate if just one end changed. Ducking checks for unusual letter sequences, two plausible typing slips and competing spellings in the vocabulary and personal dictionary. This runs at a word boundary and adds no model data.

| Input | Correct, 83 → 84 | Wrong replacements, 83 → 84 |
|---|---:|---:|
| 15,798 simulated two-error words, seed 845513 | 545 → 1,266 | 238 → 238 |
| 15,798 fresh simulated two-error words, seed 846187 | 478 → 1,196 | 271 → 271 |
| 31,596 paired correctly spelled controls | 31,593 → 31,593 | 3 → 3 |
| 6,452 mixed opening errors with a changed first or last letter, seed 835891 | 14 → 340 | 70 → 70 |
| 12,899 [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) typos with preceding context | 2,663 → 2,666 | 70 → 70 |
| 260,639 correct mobile words with preceding context | 260,639 → 260,639 | 0 → 0 |

Wrong replacements count changes from the actual text immediately before Space to an incorrect word. Unchanged typos are misses. On the fresh draw, adaptive touch areas changed the literal input on 257 trials before Space, identically in both builds. The extra 433 first-letter fixes and 285 last-letter fixes all matched the preview and passed Delete and re-Space. No prior fixes were lost. Most simulated two-error words still went unfixed.

The mobile replay weighted 18,607 distinct word and context pairs by occurrence count. All three additional fixes were in the test split. This is a small gain on recorded text with simulated center taps. The generated errors deliberately concentrate on the new behavior.

Both builds retained 1,506 clean openings, 255 informal spellings and 1,062 terms. Manual Shift results matched byte for byte on 5,746 trials. On the 1,432 compound opening trials, fixes went from 169 to 172 with the same 13 wrong replacements. All 22,793 unusual dictionary controls stayed identical across versions, including the same four false changes on centered taps and five on scattered taps. Neither version changed any of the 1,301 names.

In two optimized Mac runs per version, the Space handler's 95th percentile on 3,722 sampled mobile inputs was 0.54–0.57 ms before and 0.54 ms after. On 3,739 inputs preselected to exercise the extra search it was 0.63–0.93 ms before and 0.98–0.99 ms after. Machine load varied. These measurements exclude UI rendering and iPhone hardware.

## Build 83 · Autocorrect at the start of a sentence

[Editor replays](Human/README.md#automatic-sentence-capitalization) against c62106c. Build 82 skipped the extended search when automatic Shift capitalized the first letter. Ducking now checks whether it supplied that capital for a complete tapped word. A second pass on unknown words of 6–14 letters requires an unusual spelling sequence, agreement with the highlighted suggestion and a check for competing spellings, including words with a different first letter. The search reuses the existing vocabulary and models.

| Automatically capitalized first words | Fixed, 82 → 83 | Wrong replacements, 82 → 83 |
|---|---:|---:|
| 1,491 one-error simulations | 369 → 443 | 11 → 11 |
| 1,432 compound simulations | 6 → 169 | 13 → 13 |
| 15,829 mixed-error simulations, seed 823079 | 52 → 563 | 73 → 73 |
| 15,797 mixed-error simulations, seed 831239 | 67 → 576 | 110 → 110 |
| 15,794 fresh mixed-error simulations, seed 835891 | 54 → 553 | 90 → 90 |
| 4,352 opening-word typos in [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) | 843 → 848 | 53 → 53 |

The standard simulations replayed the same letters without any preceding text. All 237 new fixes matched the center suggestion, immediate Delete restored the typed capital and spelling, and the next Space kept them. Both builds preserved 1,506 clean words, 255 informal spellings and 1,062 lowercase terms. Outputs matched byte for byte on all 5,746 manual Shift trials. Outputs also matched byte for byte on the 1,432 lowercase compound inputs with their original contexts.

The first two mixed draws informed development. The second exposed a competing spelling when the intended first letter was missing. The final check looks up alternatives using three-letter prefixes that could result from a first-key error. This can veto a replacement without introducing a new candidate. The last draw was generated after freezing the code. Its 499 additional repairs all preserved the first and last letters of the intended word. No previous fixes were lost. All new fixes matched the preview and undid correctly. Both versions fixed just 14 of the 6,452 inputs with a changed endpoint.

The added path requires an unseen four-letter window. Among dictionary entries meeting that prerequisite, both versions kept all 1,301 capitalized entries intact. Both made four false edits across 10,746 ordinary words tapped at key centers and five across the same words with simulated movement. None of the 22,793 committed results changed.

The mobile subset replays title-cased ASCII first words with simulated centered taps and weights them by frequency. Neither version changed any of the 139,073 correct openings. The substantially larger gains on generated errors do not predict an individual user’s results.

The full regression suite and both Release builds passed. On a local iOS simulator, the installed keyboard corrected “Confidebxe” at the start of a field and “new tehcnolpgy” mid-sentence. Delete and a second Space kept each original. The tests use distinct words because the first test's rejection is remembered across host launches. Physical-device latency and accuracy were not measured.

## Build 82 · Compound typing errors

[Replay instructions](Human/README.md#two-errors-in-one-word) for comparison with db6121a. The new search runs when simpler repairs fail. It tests combinations of two tap errors, including swaps, nearby substitutions, missed letters and duplicate taps. It checks competing spellings and inflections outside the suggestion bar before allowing a replacement. No new word lists, typo mappings or model weights shipped.

| Typing replay | Correct repairs, 81 → 82 | Wrong replacements, 81 → 82 |
|---|---:|---:|
| Editor, 1,432 compound typos | 325 → 379 | 17 → 17 |
| Predictor, 1,491 single errors | 849 → 849 | 12 → 12 |
| Compound stress, 16,440 inputs | 3,751 → 4,526 | 168 → 168 |
| Second stress draw, 16,481 inputs | 3,708 → 4,486 | 149 → 149 |
| Fresh mixed errors, 9,284 internal | 759 → 1,134 | 25 → 25 |
| Fresh mixed errors, 6,545 affecting either endpoint | 26 → 108 | 73 → 73 |
| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean), 39,643 typos | 7,858 → 7,886 | 359 → 359 |

All 396 changes in the editor replay matched the center suggestion. Delete restored the original and the next Space kept it in all 396 cases. Build 81 had one preview mismatch. The new search still leaves most compound errors alone, especially when an endpoint changes. The ten hand-written compound prompts stayed at five repairs.

The fresh draw (seed 823079) added 457 fixes across 15,829 two-error simulations without losing any old fixes. Both builds incorrectly changed one of the 15,829 matched clean controls. The draw used the same public sentence pool after the code was frozen. Words can recur and two simulated mistakes can collapse into a single edit. Individual typing accuracy can differ from these replay results.

Both builds left all 3,347 standard controls intact, including 255 texting terms and 320 acronyms. Neither changed any of the 1,465,887 correct mobile tokens. The broader 190,088-word dictionary replay still had 327 false edits on centered taps and 377 with simulated movement. No new errors appeared in either run. On mobile typos the first suggested alternative improved from 21,042 to 21,049 and either alternative from 24,101 to 24,108. First and either completion counts stayed at 1,882,262 and 2,542,947 across 4,459,062 prefixes.

The [adaptive tap replay](Human/README.md#adaptive-tap-areas) gave identical targets on 70,127 taps. Wrong words after Space fell from 343 to 337 out of 12,600 with six gains and no losses.

Three host-app tests passed on a local simulator with the Release keyboard. They covered contextual repairs, compound correction and undo, and the adaptive N/M boundary. After typing “good morning ” four times, the same borderline tap following “good mor” changed from M to N. A centered M still typed M.

Predictor-only timings on a heavily loaded Mac varied between runs. Sampling every tenth query with two runs per build in each order (ABBA and BAAB), mobile correction p95 measured 0.62 → 0.62 ms and 0.56 → 0.55 ms. Mobile suggestion p95 was 0.70 → 0.63 ms and 0.74 → 0.74 ms, with p99 rising from 1.20 → 1.72 ms and 1.70 → 2.16 ms. The compound stress sample cost more. Suggestion p95 went from 0.78 → 1.07 ms and 0.33 → 0.62 ms. Correction p95 went from 1.18 → 2.06 ms and 1.08 → 1.05 ms. These times exclude loading, UI rendering and other keyboard work. Device latency remains unmeasured.

## Build 81 · Two-letter suggestions

[Paired replays](Human/README.md#two-key-suggestions) against 6ede160. The keyboard compares up to six completions with common words one neighboring key, reversal or missed letter away. At most one such alternative can displace a completion. An exact input remains available. Picking a repair twice after the same typed word can promote that choice. Immediate Delete restores the original and vetoes the choice in that context.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) | Build 80 | Build 81 |
|---|---:|---:|
| First alternative correct on 4,259 two-letter typos | 813 | 1,522 |
| Either alternative correct on two-letter typos | 982 | 1,772 |
| First completion correct on 1,079,231 two-letter prefixes | 371,775 | 383,101 |
| Either completion correct on two-letter prefixes | 522,013 | 538,525 |
| First alternative correct on all 39,643 typos | 20,333 | 21,042 |
| Either alternative correct on all typos | 23,311 | 24,101 |
| First completion correct on all 4,459,062 prefixes | 1,870,936 | 1,882,262 |
| Either completion correct on all prefixes | 2,526,435 | 2,542,947 |

Counting repeated observations, 800 typo targets became available and 10 disappeared. The two alternatives gained 27,602 prefix targets and lost 11,090. This replay measures predictor output with one preceding word and an empty profile. Both splits informed development. It excludes final editor formatting, iOS vocabulary, learned preferences and emoji. The mobile data supplied no training labels.

| Synthetic prompts | Target in either alternative before → after |
|---|---:|
| Neighboring tap, 1,096 | 315 → 746 |
| Omitted key, 722 | 48 → 462 |
| Reversed letters, 495 | 0 → 307 |
| Two-letter prefixes, 9,687 | 4,051 → 4,233 |

Automatic edits were unchanged on the mobile replay, with 7,858 fixes, 359 wrong replacements on typos and zero false edits across 1,465,887 valid inputs. The original typo suites, 3,347 clean controls, 64 informal controls, both compound stress seeds and the 9,820 simulated contact cases were also unchanged. In the adaptive keyboard replay the new suggestions left the 788 letter errors across 70,127 taps and 343 word errors across 12,600 attempts unchanged. These simulations cannot establish an individual user's improvement.

The scorer trained on 217,530 candidate rows. Rebuilding it reproduced the checked-in model byte for byte. The context file grew by 5,509 bytes. Both host tests passed on a separate simulator. The new test selected “on” from the right-hand slot after typing “depends in”, verified “depends on ”, then pressed Delete and Space to keep “depends in ”.

On the development Mac, sampling every tenth distinct mobile query, median / p95 suggestion time changed from 80.8 / 158.5 to 82.8 / 159.7 µs. Across just the two-byte inputs, those times rose from 33.2 / 67.8 to 38.3 / 75.6 µs. Both measurements ran before, after, after, before, excluding the first call of each pass. They measure predictor time alone.

## Build 80 · Short tapped words and adaptive key boundaries

[Paired replays](Human/README.md#short-tapped-words) against d3631ae. For an unfamiliar three to five letter input, a small on-device model compares single edits using tap positions, learned key centers, spelling frequency, the preceding word and the gap to other candidates. New automatic replacements require independent language evidence. Evidence of a less common spelling can veto an edit. The bundled context file grew by 21,707 bytes. Rebuilding the new scorer and spelling tables reproduced the checked-in bytes.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) | Build 79 | Build 80 |
|---|---:|---:|
| Automatic repairs out of 39,643 typos | 7,785 | 7,858 |
| Wrong replacements of typos | 459 | 359 |
| False edits out of 1,465,887 valid inputs | 0 | 0 |
| First alternative correct for a typo | 20,332 | 20,333 |
| Either alternative correct for a typo | 23,310 | 23,311 |
| Either completion correct out of 4,459,062 prefixes | 2,526,435 | 2,526,435 |

The mobile replay gained 92 fixes, lost 19 and added no new wrong replacements. It weights repeated inputs, assumes centered taps, starts with a blank profile and supplies one preceding word. This is a regression comparison using development data. No mobile rows trained the new scorer.

| Synthetic input | Correct before → after | Wrong replacements before → after |
|---|---:|---:|
| Neighboring key, centered, 2,682 | 1,254 → 1,316 | 53 → 31 |
| Neighboring key, off-center, 2,682 | 1,772 → 1,794 | 17 → 13 |
| Mixed short errors, 4,225 | 232 → 228 | 308 → 262 |
| Mixed short errors, second draw, 4,200 | 216 → 216 | 325 → 270 |
| Original single errors, 1,491 | 852 → 849 | 16 → 12 |
| Original compound errors, 1,432 | 325 → 325 | 19 → 17 |
| Compound errors with motion, 9,820 | 7,332 → 7,332 | 8 → 8 |
| Compound stress, seed 418529, 16,440 | 3,752 → 3,751 | 192 → 168 |
| Compound stress, seed 569213, 16,481 | 3,710 → 3,708 | 164 → 149 |

On the second draw the scorer introduced one new wrong replacement of an already mistyped word. After “wrote”, it changed “obut” to “out” when “about” was intended. The two clean short-word simulations retained their two and one errors respectively. Both repeated-final-key stress runs were unchanged.

All 3,347 original clean controls, including 255 slang and 320 acronym inputs, and 64 informal controls stayed intact. On 14,008 three-to-five-letter dictionary entries, false edits fell from 504 to 448 at key centers and 553 to 489 with jitter. No previously preserved entry changed. The 190,088 longer dictionary entries stayed at 327 and 377 false edits respectively.

### Adaptive areas on and off in Build 80

The [same-build replay](Human/README.md#adaptive-tap-areas) uses identical synthetic taps and changes only the adaptive setting. This comparison differs from the Build 77 comparison with an earlier algorithm.

| Metric | Fixed | Adaptive |
|---|---:|---:|
| Wrong letters in 70,127 taps | 1,039 | 788 |
| Wrong letters with a consistent offset in 12,571 taps | 419 | 239 |
| Wrong letters in 12,540 centered taps | 0 | 0 |
| Wrong words after Space in 12,600 attempts | 425 | 343 |
| Wrong words after Space among 11,632 correctly aimed inputs | 3 | 3 |

Adaptive edges fixed 268 letters and introduced 17 wrong ones. On a separate pass with Space, 84 words improved and two regressed. Neither regression began as a correctly aimed word. Simulated errors include deliberate offsets, so the percentages cannot predict an individual user's results.

Both simulator tests passed in a separate host app. After four repetitions of “good morning”, the same tap just inside M after “good mor” produced N. The center of M still produced M. Space changed “if theu” to “if they”, Delete restored the spelling, and a second Space kept it.

Sampling every tenth distinct mobile query on the development Mac, p95 predictor time for corrections was 188.7 → 183.3 µs and for suggestions was 150.1 → 155.0 µs. Two passes per version ran in before, after, after, before order, excluding the first call per pass. These timings exclude display updates and iPhone hardware.

## Build 79 · Contractions and letter order

[Paired replays](Human/README.md#partial-words-and-optional-contractions) against 9f04147 using the same [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) prompts. Replays start without personal history and see only the preceding typed word. Both splits informed development. Counts include repeated messages, so these changes measure regression performance on this corpus.

| Outcome | Build 78 | Build 79 |
|---|---:|---:|
| Automatic repairs out of 39,643 typos | 7,745 | 7,785 |
| Wrong replacements of typos | 459 | 459 |
| False edits out of 1,465,887 valid inputs | 0 | 0 |
| First alternative correct for a typo | 19,209 | 20,332 |
| Either alternative correct for a typo | 21,835 | 23,310 |
| First completion correct out of 4,459,062 prefixes | 1,870,951 | 1,870,936 |
| Either completion correct | 2,525,481 | 2,526,435 |

The two alternatives gained 1,486 typo hits and lost 11. An omitted apostrophe sometimes competes with both a shorter word and a name. With only two slots, Ducking prefers a matching completion beside the contraction. Prefix coverage gained 954 hits and lost none, though first-choice completions fell by 15 overall. Automatic edits gained 40 repairs without losing a previous fix or adding a wrong replacement.

Longer transpositions now remain candidates when every local spelling pattern looks ordinary. A unique three-letter rearrangement can fill a spare suggestion slot. Optional contractions and three-letter rearrangements alone cannot trigger a change on Space. The original single and compound error suites, both simulated contact groups, stress seeds 418529 and 569213, 3,347 clean controls, 64 informal controls and both dictionary runs had unchanged automatic outcomes. The dictionary still has 327 false edits at key centers and 377 with jitter.

With Xcode builds finished, sampling every tenth distinct mobile query in order and timing suggestions on the development Mac gave median / p95 / p99 of 78.5 / 153.0 / 188.2 µs before and 77.7 / 151.0 / 188.5 µs afterward. The run used two passes per version in before, after, after, before order, excluding the first call of each pass. This measures only the predictor. The simulator host test confirmed selection of “I’m” and Delete to restore “im”. After refining completion ranking, a second host test confirmed selection of “Theresa” from the right-hand slot.

## Build 78 · Typed spelling recovery

[Paired replays](Human/README.md#spelling-search-and-two-suggested-alternatives) against 2cb3f75. The new search checks unusual four-letter sequences for a single neighboring tap, repeated or missed key, or reversal. When another plausible word is within two edits in the tap index, the new search can offer a candidate without applying it. The original scorer still runs first for automatic edits.

| [Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) with centered taps | Build 77 | Build 78 |
|---|---:|---:|
| Automatic fixes out of 39,643 typos | 7,663 | 7,745 |
| Wrong replacements of typos | 461 | 459 |
| False edits out of 1,465,887 valid inputs | 602 | 0 |
| First suggested alternative correct | 19,081 | 19,209 |
| Either of two alternatives correct | 21,549 | 21,835 |

There were 92 new automatic fixes, 10 previous fixes left unchanged as typed and no newly wrong automatic replacements. The two alternatives gained 288 hits and lost two. All 602 earlier false edits came from just five spellings when counting case variants separately. Repetition and inspection of both splits make this a regression check. Real-world false corrections remain possible.

| Additional tests | Trials | Correct before → after | Wrong replacements before → after |
|---|---:|---:|---:|
| Single error | 1,491 | 837 → 852 | 17 → 16 |
| Compound | 1,432 | 321 → 325 | 19 → 19 |
| Clean, slang, acronyms, terms and names | 3,347 | 3,347 → 3,347 | 0 → 0 |
| Neighbor plus internal repeat or swap, simulated contacts | 9,820 | 7,332 → 7,332 | 8 → 8 |
| Random pair, seed 418529 | 16,440 | 3,741 → 3,752 | 192 → 192 |
| Error plus repeated final letter, same seed | 14,259 | 7,346 → 7,351 | 24 → 24 |
| Random pair, fresh seed 569213 | 16,481 | 3,703 → 3,710 | 165 → 164 |
| Error plus repeated final letter, fresh seed | 14,261 | 7,321 → 7,324 | 24 → 24 |
| macOS dictionary, centered | 190,088 | 189,741 → 189,761 | 347 → 327 |
| macOS dictionary, jittered | 190,088 | 189,681 → 189,711 | 407 → 377 |

The extra 64 informal controls were preserved. The fresh seed generated new errors over the same target vocabulary after the rules were frozen. One previous automatic fix became an abstention. On that batch, median and 95th percentile correction times on the development Mac were 165 and 283 µs before, 180 and 300 µs after. Other builds were active. These numbers exclude the editor and UI. The bundled model grew by 112,049 bytes. Regeneration produced a byte-identical file.

The independent iOS simulator host test typed “oct is neatest tonigjt” with the keyboard extension. Space corrected the last word to “tonight” and Delete restored the typed spelling. The same test exercised “ig”, “idk”, a compound typo and rejection of an apostrophe repair.

## Build 77 · Adaptive tap areas

[Paired simulation](Human/README.md#adaptive-tap-areas) against ad12f5c. The first two motion seeds helped evaluate the boundary policy. The third used a new draw. The visible layout and sampled points are identical in both builds.

| Simulated input | Letter taps | Wrong letters before → after | Wrong words after Space, before → after |
|---|---:|---:|---:|
| Centered | 12,540 | 0 → 0 | 0 → 0 |
| Neutral scatter | 12,677 | 71 → 65 | 24 → 23 |
| Consistent offset | 12,571 | 401 → 239 | 157 → 100 |
| Different spread by letter | 12,616 | 426 → 372 | 181 → 163 |
| No initial calibration | 12,532 | 80 → 73 | 34 → 33 |
| Texting shorthand | 7,191 | 42 → 39 | 38 → 35 |
| **Total** | **70,127** | **1,020 → 788** | **434 → 354** |

Before Space there were 257 newly correct letters and 25 newly wrong ones. On the separate 12,600-word committing run, 86 words improved and six regressed. Of 11,632 words typed correctly according to the fixed grid, three ended up wrong after Space in each build, with no new losses. Synthetic scatter is useful for comparing boundary policies. It cannot predict a particular person's improvement.

The iOS 27.3 simulator host test tapped the N/M boundary 2.25 points inside M after “good mor”. It got M initially. After typing “good morning” four times, the same tap gave N. A center tap on M still gave M.

## Build 76 · Typed repairs

[Paired replays](Human/README.md#compound-taps-and-mobile-typing) against 244f7e7. A repeated key or reversed pair can now coincide with a missed neighbor. Internal errors require directional touch evidence from the calibrated keyboard. A repeated last key can qualify without that evidence when the shortened stem has a unique one-edit repair. A supplemental spelling can block a change. A separate rule restores missing apostrophes in dictionary-backed contractions.

| Input | Trials | Correct before → after | Wrong edits before → after |
|---|---:|---:|---:|
| Neighbor plus internal repeat, simulated contacts | 4,910 | 2,779 → 3,325 | 4 → 4 |
| Neighbor plus reversal, simulated contacts | 4,910 | 3,951 → 4,007 | 4 → 4 |
| Random pair, centered taps | 16,440 | 3,739 → 3,741 | 193 → 192 |
| Error plus repeated last key, centered taps | 14,259 | 4,608 → 7,346 | 24 → 24 |
| Original compound set | 1,432 | 321 → 321 | 19 → 19 |
| Original single-error set | 1,491 | 837 → 837 | 17 → 17 |
| Clean words, slang, acronyms, terms and names | 3,347 | 3,347 → 3,347 | 0 → 0 |
| macOS dictionary, centered | 190,088 | 189,698 → 189,741 | 390 → 347 |
| macOS dictionary, jittered | 190,088 | 189,625 → 189,681 | 463 → 407 |

No newly wrong replacements on either generated error replay. One prior fix on the random-pair run became an abstention on a competing spelling. The 64 additional informal controls passed. The dictionary runs count eight new apostrophe insertions as unwanted changes, including “theyre” → “they're”. An earlier rule had 14 new dictionary errors, including “deterrence” → “deference”. The dictionary therefore serves as a regression set. Optimized Mac p95 on the centered stress run went from 243 to 250 µs. On test contacts it went from 240 to 233 µs. Neither measures the user interface.

### Recorded mobile text

[Typing37k-clean](https://huggingface.co/datasets/MostLime/typing37k-clean) has 1,505,530 weighted word slots, including 39,643 typos. This is a replay of immediate single-word decisions using typed left context. There are no touch coordinates, per-user calibration, iOS spelling checks or follow-up actions. The corpus is used solely for evaluation.

| Metric | Before | After |
|---|---:|---:|
| Typos fixed | 7,028 (17.73%) | 7,663 (19.33%) |
| Correct words changed incorrectly | 696 (0.0475%) | 602 (0.0411%) |
| Typos changed to another wrong spelling | 464 | 461 |

Apostrophes account for all 658 newly fixed slots. Two new misfixes also involved contractions. The supplemental spelling guard skipped 23 earlier fixes and prevented five earlier misfixes. All 94 avoided false corrections were repetitions of “reiterated”. The measured benefit on this dataset comes from punctuation and spelling protection. Evidence for the mixed motor rule comes from simulated contacts. This leaves substantial room to improve everyday typing.

The iOS 27.3 simulator test used a separate host application and the installed keyboard extension. It verified that Space restored the apostrophe in “didnt”, Delete restored the literal word, a second Space respected the rejection, and “ig” and “idk” stayed literal. It also checked a neighbor plus final repeat and a single Delete to restore both mistakes.

## Repeated names in the same draft

[Editor replay](Human/README.md#repeated-names-in-the-same-draft) against c6668cd. The keyboard received two manually tapped copies with a space after each, then a swipe. Neither spelling was selected. Each trial used a clean field.

| Target | Trials | First before → after | In suggestions before → after |
|---|---:|---:|---:|
| Invented names | 768 | 0 → 596 | 0 → 766 |
| Same names, second motion seed | 768 | 0 → 568 | 0 → 763 |
| Near-spelling names | 1,024 | 5 → 389 | 20 → 820 |
| Similar familiar words | 2,560 | 2,139 → 2,139 | 2,339 → 2,339 |
| Short words | 2,304 | 2,070 → 2,070 | 2,223 → 2,223 |
| Recorded public swipes after a synthetic distractor | 5,929 | 4,999 → 4,999 | 5,249 → 5,249 |

No previously correct first choice or correct suggestion was lost. Some already incorrect guesses changed, including five in the recorded set. All 2,688 one-use controls on the first motion seed matched exactly. Early rules stole familiar words, so the first seed, near-spelling set and first block of recordings were used for development. New motion seeds reuse the same words. The recorded gestures test interference only. We have no real-user name accuracy measurement.

## Build 74 · Later sentence context

The [paired sentence replay](Human/README.md#later-sentence-context) compares the two-word lookahead from 18eb8f3 with one additional suggestion opportunity after a third following word. A 5-position, 48-hidden-unit model scores the actual swipe alternatives with and without the newest word. A phrase appears only for a strong new reading. Acceptance is manual.

| Replay | Ambiguous swipes | Previous correct / wrong offers | Additional correct / wrong offers |
|---|---:|---:|---:|
| Development | 6,379 | 88 / 6 | 21 / 0 |
| Test | 6,535 | 85 / 8 | 15 / 0 |
| Fresh gestures on test sentences | 6,545 | 120 / 4 | 12 / 0 |

An initial rule proposed “must” for “just” in “they just happen to be” on the test split. The final rule protects plausible originals unless both spellings share a learned gesture. The test split therefore serves as a regression set. The fresh draw tests movement variation on the same sentences. Most gains were contractions. The numbers describe offers with correct neighbors, including examples where a close candidate was wrong. The classifier still abstained on most misses.

The new model trained on 305,109 examples. The quantized asset added 182,437 bytes. On the optimized Mac replay, 6,442 eligible calls took a median 2.75 µs and p95 6.38 µs including early abstentions. These timings exclude the gesture decoder, prior reviewer and UI. Keyboard tests cover accepting and undoing “we’re going to be”, rejection, stale host text, case and slang.

## Build 73 · Touch intent at lift

Compared with 534d2e0 using [timestamped replay](Human/README.md#compact-turns-and-fast-release-slips). The model was fitted on 78,362 synthetic contacts. These numbers isolate the timing change. The earlier ranking and vocabulary changes are present on both sides.

| Group | Cases | Before | After |
|---|---:|---:|---:|
| Compressed three-key turns, correct first word | 2,000 | 1,364 | 1,483 |
| Original short-word replay, correct first word | 1,536 | 1,461 | 1,470 |
| Fresh short-word replay, correct first word | 1,536 | 1,476 | 1,482 |
| Fresh fast swipes, correct first word | 3,200 | 2,873 | 2,873 |
| Fresh matched slips mistaken for swipes | 3,200 | 424 | 384 |
| Overlapping or mid-word taps mistaken for swipes | 4,000 | 0 | 0 |

Of 133 newly accepted three-key turns, 119 produced the requested word and 14 produced a wrong word instead of remaining a tap. No previously correct swipes were lost in these comparisons. The original short replay still rejected 15 gestures. On public FUTO dev and test contacts the final decisions matched the baseline row for row. The test set influenced guard design, so this demonstrates regression safety on those inputs, not an independent accuracy improvement.

On the synthetic check split the median of three optimized Mac timing runs rose from 379 to 425 ns per decision. This measures tracking and acceptance only. Real device latency and false triggers during daily typing remain unmeasured.

## Swipe specificity

Run `swiftc -O Engine/*.swift Benchmarks/{ThumbReplay,Specificity}.swift -o /tmp/specificity` from the project root with MACOSX_DEPLOYMENT_TARGET=26.0. Pass seeds 7393 and 58217 separately. Each group has 24 traces per phrase per seed. The synthetic offset is shared across each stroke. Compare the first comma-delimited output with the target ignoring case. Blank guesses count as misses. Add --motion to emit timestamps for Human/Intent.swift instead.

Against 13ad05c with the same harness, short words improved from 1,459 to 1,461 of 1,536. Medium words stayed at 562/576 and longer specific words at 547/576. Recent terms went from 236 to 473 of 480, mainly through vocabulary coverage. The offset replay uses untimed activation. A separate paired check on 17,448 existing synthetic short and neighboring gestures gained two first choices with no previously correct answers lost. These are development checks, not estimates of accuracy on new users.

## Compound correction after Build 72

Compared with 91d48bf on identical TSV inputs. The scorer weights are unchanged. When the model abstains, the new path looks for two omissions, extra repeated taps, adjacent swaps or combinations. It requires agreement with the top suggestion and checks for competing dictionary entries. No probe-specific spellings or replacements were added.

| Set | Cases | Correct before | Correct after | Wrong edits before / after |
|---|---:|---:|---:|---:|
| Original compound | 1,432 | 223 | 321 | 19 / 19 |
| Original single | 1,491 | 837 | 837 | 17 / 17 |
| Original preservation controls | 3,342 | 3,342 | 3,342 | 0 / 0 |
| Hand-written compound | 10 | 0 | 5 | 0 / 0 |
| Stress, random pair | 16,518 | 2,569 | 3,756 | 185 / 185 |
| Stress, error plus repeated last letter | 14,337 | 390 | 4,633 | 21 / 21 |
| Fresh draw, random pair | 16,461 | 2,587 | 3,696 | 185 / 185 |
| Fresh draw, error plus repeated last letter | 14,212 | 356 | 4,574 | 24 / 24 |

An earlier version added one wrong edit in the stress run. That run became a regression check after expanding the competing-word check on the shortened stem. Generate the last two rows with `python3 Training/autocorrect.py test stress 723701` and omit the seed for the first stress run. Both use the same target vocabulary and can overlap. All 64 informal control rows in each remained unchanged. No previously correct answers were lost. The fresh draw gained 5,327 correct responses, primarily on repeated final letters. Mac p95 went from 234 to 246 microseconds on that draw. The original benchmark protocol and limitations below still apply.

## Build 72 · English tap autocorrect

The held-out run compared Build 71 (e868b26) with the new scorer at a threshold of 6 and a winning margin of 1.5, chosen on development data. The new pass runs only after the existing corrector abstains.

| Input | Rows | Correct before | Correct after | Wrong replacements before / after |
|---|---:|---:|---:|---:|
| One synthetic mutation | 1,491 | 531 | 837 | 17 / 17 |
| Two successive mutations | 1,432 | 31 | 223 | 19 / 19 |
| Clean vocabulary | 1,506 | 1,506 | 1,506 | 0 / 0 |
| Slang | 255 | 255 | 255 | 0 / 0 |
| Acronyms and mixed case | 320 | 320 | 320 | 0 / 0 |
| Other terms | 1,237 | 1,237 | 1,237 | 0 / 0 |
| Names | 24 | 24 | 24 | 0 / 0 |

The 2,923 typo rows gained 498 correct edits with no previously correct result lost. Unchanged typos count as misses. Two mutations can reduce to a simpler edit. Target words for generated typos split 60/20/20 by vocabulary entry. The base dictionary already contains them. Controls reuse known protection lists across splits and are case counts, not distinct unseen vocabulary. These results do not establish zero risk on new slang or names.

The separate [hand-written probe](probe.tsv) stayed at 9/10 single errors, 0/10 compound errors and 10/10 preserved spellings. Examples still missed include tmorow and keybordd.

This measures Predictor.correction with key centers and occasional preceding context, without host spellchecking, learned preferences, or subsequent words. Mac median/p95 time across all rows went from 1.4/64 to 1.7/215 microseconds in one optimized run. It does not measure phone latency.

Run from the project root with Swift and Python 3.10+ with NumPy. For a baseline, compile against the earlier Engine in its own checkout using this same benchmark file without EXPORT_TYPING and replay the identical TSV from that checkout.

```sh
export MACOSX_DEPLOYMENT_TARGET=26.0
python3 Training/autocorrect.py test > /tmp/duck-test.tsv
swiftc -O Engine/*.swift Benchmarks/Autocorrect.swift -o /tmp/duck-score
/tmp/duck-score < /tmp/duck-test.tsv > /tmp/duck-new.tsv
python3 Benchmarks/compare_autocorrect.py /tmp/duck-base.tsv /tmp/duck-new.tsv
# Optional retraining to a separate file
swiftc -O -D EXPORT_TYPING Engine/*.swift Benchmarks/Autocorrect.swift -o /tmp/duck-export
python3 Training/autocorrect.py train | /tmp/duck-export | python3 Training/autocorrect.py fit /tmp/duck-context.txt
```

For Gboard, preview with `python3 Benchmarks/android.py`. Live replay requires an isolated, empty, focused Android EditText with no hint, auto-capitalization off, English QWERTY and a stable layout. Supply --run, --serial, --field and --rows as described by --help. It taps keys through ADB, checks pre-space spelling, reads the result and clears the field. Use a disposable screen only. Android timing is a placeholder. No Gboard results yet.

## Build 70 · iPhone keyboard behavior

The [paired UI replay](KeyboardParity.swift) drives the same independent text field on a disposable iPhone 18 Pro simulator, using the same tap coordinates and drag velocities for Apple English and Ducking. It reads the exact field contents, including trailing spaces. These are individual observations. Repeat thresholds vary with simulator load.

| Gesture | Apple | Ducking |
| --- | --- | --- |
| Double-tap Space after Hi | `Hi. ` | `Hi. ` |
| Tap Delete after that period | `Hi.` | `Hi.` |
| Swipe T to O | `To` | `To` |
| Tap H then I after that swipe | `To hi` | `To hi` |
| Press Space instead | `To ` | `To ` |
| Swipe twice and tap Delete | `To ` | `To ` |
| Swipe then type a period | `To.` | `To.` |
| Type Hi, period, Space, A | `Hi. A` | `Hi. A` |
| Hold Delete on `Hello ` for 400 or 550 ms | `Hello` | `Hello` |
| Hold for 600 ms | `Hell` | `Hell` |
| Hold for 900 ms | `H` | `H` |

Ducking intentionally restores the pre-correction spelling on the first Delete. On first exposure to “Teh ” both corrected to “The ”. Apple's Delete gave “The” and Ducking restored “Teh”. Ducking also remembers the rejected correction. The later symbol-layer probe depends on locale and layout. Both keyboards stayed on symbols after a period followed by clearing the text field.

The 1206 × 2622 phone reference and the new simulator keyboard begin at y = 1638. The four keycap tops match at 1794, 1956, 2118 and 2280 pixels. Horizontal bounds matched on all four rows. The iOS host clips the extension at 2397 px, 12 px above the bottom of Apple’s last keycaps. Ducking keeps those corners within the available area. The earlier overlap between translucent hit surfaces was removed.

Ducking requests a light UIKit impact at touch-down and one per repeat or drag deletion step. The user-selected percentage sets the intensity parameter. The extension passes touch coordinates to UIKit. Holding Space and choosing accented characters use UIKit selection feedback. Simulator tests check settings and repeat requests. They cannot measure actuator output or establish Apple’s private intensity values.

## Build 69 · Off-center short swipes

The same imprecise swipe can now give “bread and” or “ask anne”. Ducking compares up to two nearby common words with the original leader. The model measures how closely the shape matches after subtracting the average offset. It also checks the unadjusted path, motion, word frequency and preceding phrase. A strongly conflicting motion keeps the challenger out of first place. The original leader stays on the bar when the new model promotes an alternative.

The [paired replay](Human/README.md#off-center-short-swipes) compares Build 68 with Build 69 on the same gestures with Balanced activation and no personal history. First choices ignore case. The last two columns count cases with a correct word anywhere in the bar.

| Input | Attempts | First before | First after | Fixed | Lost | Top 3 before | Top 3 after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Recorded development | 52,565 | 46,857 | 46,868 | 11 | 0 | 48,621 | 48,636 |
| Recorded test | 48,401 | 42,990 | 43,011 | 22 | 1 | 44,732 | 44,751 |
| Simulated pairs, additional seed | 4,320 | 3,756 | 3,757 | 1 | 0 | 4,149 | 4,149 |
| Off-center pairs, additional seed | 4,320 | 3,307 | 3,312 | 5 | 0 | 3,725 | 3,732 |
| Messaging checks | 4,200 | 3,274 | 3,274 | 0 | 0 | 3,951 | 3,951 |
| Modern vocabulary | 5,376 | 4,611 | 4,611 | 0 | 0 | 5,010 | 5,010 |

The recorded test gained 21 first choices overall, about 0.043 percentage points. “See tmr” became the intended “see the” in one recording. In another, “have found new” became “have found me” with “new” still second. Both recorded splits have been replayed during development. Neither contributed examples to the fitted weights. The additional simulated seeds were run after freezing the decision rules. On the wide set eight targets entered the bar and one dropped out (“time for”). The messaging and modern vocabulary checks were used during development.

The new weights add 12,733 bytes. In three alternating optimized Mac replays of 4,320 off-center gestures (seed 4097129), median process CPU time per attempt went from 0.611 to 0.634 ms. Median peak process footprint was 24.4 MB before and 24.1 MB after. These include loading and printing and can vary with other builds on the Mac. They do not measure iPhone keyboard latency.

## Build 68 · Swiping into a sentence

In an independent iOS text field the same T-to-O swipe inserted “too” between “go” and “far” and “to” between “go” and “work”. Ducking uses its existing local phrase model and spelling tables, which usually need to wait for the next word. During an insertion the next word is already available. Only short alternatives or spellings with indistinguishable paths can move ahead. The original reading stays on the bar.

The [insertion replay](Human/README.md#inserting-a-swipe-into-existing-text) compares the same editor and motion with and without a visible following word. The counts measure correct first choices, ignoring capitalization. Rejections and single-tap fallbacks count as misses. No user history was supplied.

| Input | Attempts | Left only | Both sides | Fixed | Lost |
| --- | ---: | ---: | ---: | ---: | ---: |
| Simulated “are” and “ate”, second seed | 960 | 476 | 907 | 431 | 0 |
| Other simulated phrases, second seed | 3,200 | 2,854 | 2,949 | 95 | 0 |
| Paired apostrophe examples, transfer set | 1,344 | 599 | 922 | 323 | 0 |
| Recorded development gestures | 27,038 | 24,698 | 24,711 | 15 | 2 |
| Recorded test gestures | 24,636 | 22,437 | 22,449 | 20 | 8 |

The simulations target ambiguous phrases and use previously studied generators. In the apostrophe set one motion produced both intended results for 378 of 672 pairs. In the recorded test split the net improvement was 12 words, about 0.05 percentage points. “Were” became “we’re” twice with an empty supplied prefix, and “if the” became “of the” once. These replays use gestures for targets up to six characters with a verified adjacent prompt. They simulate an edit using the following prompt word. They do not measure real editing frequency or change end-of-message predictions.

Across both recorded splits, all 51,619 decoded swipes gave the same word, spacing and options whether a space already followed the cursor or the editor supplied it. That check excludes 44 activation rejections and 11 fallback taps. The keyboard reads at most one 32-character prefix of the following text per eligible swipe and does not save it or send it to a service.

## Build 67 · Completing names from iOS

The [vocabulary replay](Human/README.md#ios-vocabulary-lookup) uses 12,000 synthetic spellings and 200 shortcuts. Across five optimized Mac runs, the median index build took 33.81 ms on a background task. The previous exact-match index took 10.53 ms in the Build 65 test. The new index also folds accents and sorts spellings for prefix matching.

| Index | Taps per run | Median per tap | 95th percentile |
| --- | ---: | ---: | ---: |
| Empty | 1,134 | 63.46 µs | 128.46 µs |
| 12,200 entries | 1,134 | 64.54 µs | 130.92 µs |

Times are medians of five runs within this build. All 200 shortcuts inserted and reversed in each run. The unrelated phrases kept identical predictions. The timing excludes fetching iOS entries, decoding imports from disk, host communication and rendering. Separate functional tests cover ambiguous prefixes, accent folding, manual imports, common-word casing, deletion and credential fields.

## Build 66 · Keeping a slipping tap from becoming a swipe

A quick press on T can finish over O. In Balanced mode, Ducking now checks whether most of the motion happened near lift. A straight, accelerating drag across several keys can stay a tap if the timing model also rates it a slip. The same 60 ms contact braking toward O still swipes “to”. The change reuses the existing model and motion samples.

The [matched gesture replay](Human/README.md#wide-slips-at-lift) uses the same endpoints and duration for both intentions. Each row uses a fresh seed after tuning. The stationary variant repeats the deliberate movements, so its successes overlap with the preceding row.

| Simulated motion | Pairs | Accidental swipes, 65 → 66 | Correct intentional first words, both |
| --- | ---: | ---: | ---: |
| Fast | 3,200 | 457 → 422 | 2,903 |
| Fast without idle jitter | 3,200 | 825 → 652 | 2,903 |
| Longer | 2,000 | 14 → 13 | 2,000 |
| Longer without idle jitter | 2,000 | 73 → 72 | 2,000 |
| Varying acceleration and sample times | 9,600 | 1,634 → 1,371 | 8,720 |

All changed rows were simulated releases. The recorded replay of 12,188 word gestures and 1,039 single-letter prompts and the 5,376 modern vocabulary attempts produced identical rows. The recorded motions informed tuning. The simulation deliberately makes slips travel to plausible second letters, so its error rates do not estimate everyday typing errors. Very short adjacent drags like W → E remain difficult. No new physical iPhone measurements were taken.

## Build 65 · iOS spellings and shortcut lookup

The [synthetic vocabulary replay](Human/README.md#ios-vocabulary-lookup) compares an empty index with a populated one in the same keyboard engine. In five optimized Mac runs, the median time to build the 12,200-entry index was 10.53 ms. Ducking builds it off the main actor.

| Index | Taps per run | Median per tap | 95th percentile |
| --- | ---: | ---: | ---: |
| Empty | 1,134 | 63.21 µs | 150.71 µs |
| 12,000 spellings and 200 shortcuts | 1,134 | 63.13 µs | 150.29 µs |

Each column reports the median of five runs. The small differences are within timing noise. All unrelated messages kept identical text, choices, highlights and literal spellings. Each of the 200 synthetic substitutions inserted and reversed correctly in every run. This measures lookup and prediction in memory. It excludes iOS delivery of the lexicon, host app communication, rendering and haptics.

## Build 63 · Recognizing new phrases from related constructions

Ducking can learn that “decide” follows “could” and transfer that evidence to “we’ll decide”. A second classifier compares likely predicates with noun phrases. Both learn from CC0 text and the existing word embeddings. Training exports four small sets, adding 17,905 bytes to the context file. On the keyboard a new role-based repair waits for the next word to finish. It needs a tap to change text. A clear determiner and singular subject can instead choose “lets” at swipe release, as in “my phone lets anyone”.

[Reproduction instructions](Human/README.md#transferring-evidence-between-grammatical-constructions) describe the comparisons with Build 62. Immediate successes require the complete phrase. The extra column counts a successful one-tap repair, verified in the editor. All attempts include rejections.

| Input | Attempts | Immediate before | Immediate after | Extra before | Extra after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Earlier challenge, swipe then type | 1,344 | 581 | 641 | 76 | 361 |
| Earlier challenge, two swipes | 1,344 | 520 | 579 | 54 | 327 |
| Fresh phrases, swipe then type | 1,344 | 544 | 599 | 59 | 323 |
| Fresh phrases, two swipes | 1,344 | 497 | 551 | 58 | 315 |
| Recorded strokes with changed messages | 1,326 | 601 | 603 | 103 | 397 |
| Recorded strokes with original messages | 663 | 613 | 613 | 2 | 2 |
| Training sentences with simulated swipes | 4,028 | 2,469 | 2,470 | 552 | 633 |

The recorded comparison uses each stroke twice with opposite intended spellings. Both messages succeeded within one tap for 399 of 663 motions, up from 103. Most of that improvement required selecting the suggestion. The gestures are real and the paired messages are invented. The 663 source prompts only target plain spellings. They include 368 “were” and 248 “its” strokes, with just three for “lets”.

On those original prompts, conflicts with correct text increased from six to nine. The five new conflicts all had an empty supplied prefix, including “were raised” and “its likely”. Two previous conflicts disappeared. The model can still miss a T in “its” and read “is”. An extra comma check protects plural subjects in sentences like “the guests, however, were seated”. The CC0 rows were used in training and serve only as an interference check.

On the fresh simulated pairs, both messages were correct within one tap for 378 of 672 paired motions with typed continuations, up from 59. With two swipes it was 346 of 672, up from 58. The full 100,966-gesture cold replay produced identical ranked lists to Build 62. It measures initial choices, before the next word is available.

On the Mac, four alternating runs per build of the paired recording test with `/usr/bin/time -l` gave median process peak footprints of 24.47 MB before and 24.70 MB after. Median per-run p95 time inside the editor's letter tap handler went from 0.189 to 0.198 ms. This excludes space, rendering, haptic delivery and host updates. Xcode and simulator tests were running concurrently. These are local estimates for the Swift replay process. The iPhone extension still needs device profiling.

## Build 62 · When the same motion needs an apostrophe

“Were” and “we’re” trace the same keys. So do “its” and “it’s”, “well” and “we’ll”, “ill” and “I’ll”, and “lets” and “let’s”. Ducking uses the preceding word to choose between those spellings on a swipe. It can offer a correction once the next word supplies more evidence. This second step always needs a tap. A typed phrase can also get a suggestion. The learned spelling tables add 7,198 bytes to the context file.

Each row below covers 1,344 attempts. The two spellings in a pair get identical initial motions. The first two columns of results count complete phrases entered correctly without intervention. The last two count additional correct phrases after choosing an offered repair. Rejected motions count as misses. The baseline is Build 61.

| Synthetic input | Immediate before | Immediate after | Extra with one tap before | Extra with one tap after |
| --- | ---: | ---: | ---: | ---: |
| Swipe then type, development | 631 | 807 | 21 | 240 |
| Swipe then type, second set | 618 | 758 | 6 | 262 |
| Swipe twice, development | 566 | 725 | 73 | 226 |
| Swipe twice, second set | 579 | 715 | 7 | 228 |
| Swipe then type, new challenge | 564 | 581 | 0 | 76 |
| Swipe twice, new challenge | 503 | 520 | 0 | 54 |

On the second set, typing the next word gave the intended phrase within one tap in 1,020 of 1,344 cases, up from 624. Swiping both words gave 943, up from 586. No correct phrase received a conflicting two-word suggestion at the end of the first four runs. The check counts offers that keep the intended final word. Incorrect first words can still receive unrelated suggestions. A missed turn can yield “is” instead of “its”, which an apostrophe alone cannot repair.

I wrote the challenge set after freezing Build 62. It uses the same gesture generator with new seeds and phrases, including “the tickets were sold” and “we’re sold”. Gains were smaller. On this set 18 unwanted suggestions remained in each mode, all for “its only”. The model still missed phrases such as “we’ll decide” and “the site lets visitors”.

These are targeted synthetic checks with overlapping training vocabulary. [Replay instructions](Human/README.md#identical-swipes-with-and-without-an-apostrophe) describe the prompts, selection criteria and baseline.

The 663 qualifying recorded FUTO controls all target plain spellings. With the next word entered as taps, immediate successes rose from 612 to 613. One-tap recoveries rose from one to two. Six conflicting suggestions remained on already correct phrases across the two splits. The full cold replay of 100,966 recorded gestures changed one result from “Henry fell I’ll” to “Henry fell ill” compared with the stored Build 55 replay. Development scored 46,853 first and 48,621 top three out of 52,565. Test remained 43,041 first and 44,756 top three out of 48,401. The recorded results provide little evidence about how often people intend contractions.

## Build 61 · Swipe a new name after typing it once

After you tap the quoted spelling of a new name, Ducking can recognize its first swipe. It compares the name with the ordinary first choice using the existing shape and timing networks. A small logistic model weighs those readings alongside the path fit and spelling differences. The model was fitted on 15,310 comparisons from generated swipes and the public training split. The ten coefficients are compiled into the keyboard. [Training and replay instructions](Human/README.md#first-swipe-after-a-typed-name) cover both the positive and misleading examples.

The name must have 5–24 ASCII letters and at least four distinct letters. Pressing Space after typing an unfamiliar word normally does not register a new name. A confirmed name shares the six-entry draft limit with corrected swipes. Typed entries cannot evict real swipe examples. If the spelling and the familiar word use the same key sequence, the familiar word stays first until you explicitly correct the swipe.

| Synthetic gestures | Attempts | First without | First with | Top three without | Top three with |
| --- | ---: | ---: | ---: | ---: | ---: |
| 32 invented names, development paths | 1,536 | 0 | 1,299 | 0 | 1,526 |
| Same names, fresh paths | 768 | 0 | 651 | 0 | 768 |
| Similar familiar words, all seeds | 2,304 | 1,948 | 1,948 | 2,115 | 2,115 |
| Short controls, all seeds | 3,456 | 3,118 | 3,118 | 3,350 | 3,350 |
| Harder spellings, fresh paths | 992 | 2 | 419 | 14 | 950 |
| Corresponding familiar words | 992 | 840 | 840 | 910 | 909 |

The invented names were selected outside the vocabulary. The zero baseline is specific to that sample. The harder set includes identical paths, one-key changes, and additional syllables. One group was already recognized and skipped. One had too few distinct letters to learn and still counts. On the development paths for the harder set, first choices went from 1 to 430 of 992 and from 836 to 836 on the corresponding controls.

| Public human gestures | Attempts | First without | First with | Top three without | Top three with |
| --- | ---: | ---: | ---: | ---: | ---: |
| Repeated unfamiliar spelling, dev | 145 | 84 | 112 | 91 | 135 |
| Repeated unfamiliar spelling, test | 99 | 59 | 81 | 63 | 97 |
| Misleading name, dev | 17,580 | 16,072 | 16,072 | 16,650 | 16,638 |
| Misleading name, test | 16,192 | 14,746 | 14,745 | 15,313 | 15,307 |

The first occurrence of each repeated spelling supplies a hypothetical typed confirmation. No motion from that first occurrence enters the ranking. Later recordings can come from different users. In the stress test every new draft contains a misleading invented name with the same first and last letters as the target. The sole test first-choice loss was “censorship” becoming “censhirdip”. The original remained available. The public splits have been used for other keyboard tests. These are controlled comparisons, not estimates of improvement for a particular person.

Retraining from the documented inputs reproduced all ten coefficients. The added ranking work for a single typed name took 0.041 ms at the 95th percentile on the first simulated run and 0.103 ms on the third, during concurrent builds. These timings on a Mac exclude ordinary decoding, insertion and rendering. All five simulator tests passed, including the 32 existing typing checks and a new typing test that confirmed “Patchpilot” then accepted it after “pat”. Swift editor tests cover the first swipe, a subsequent correction, disabled learning and rejected insertions. The signed iOS builds and Mac preview passed verification. Physical iPhone behavior is unverified.

## Build 56 · Learning a spelling from one corrected swipe

For an unfamiliar spelling like “PatchPilot”, the keyboard can use the gesture the user rejected as a first example. After a full deletion and verified literal correction, it compares the next path against both that example and the intended key sequence. For a close call it can compare the spelling with the decoder’s first choice using the existing geometric and temporal neural networks. The draft holds at most six examples in memory. It adds no model download or vocabulary file.

The [draft replay](Human/README.md#learning-a-new-spelling-within-a-draft) simulates a correction on the first gesture. It compares subsequent swipes with and without the draft ranking, holding the underlying decoder and gestures constant. The first two motion seeds informed development. The third used fresh paths for the same 32 names and control prompts.

| Synthetic swipes | Attempts | First without | First with | Top three without | Top three with |
| --- | ---: | ---: | ---: | ---: | ---: |
| New spellings, first two runs | 1,536 | 0 | 1,406 | 0 | 1,533 |
| Similar words, first two runs | 1,536 | 1,309 | 1,309 | 1,409 | 1,409 |
| Short words, first two runs | 2,304 | 2,075 | 2,075 | 2,228 | 2,228 |
| New spellings, third run | 768 | 0 | 705 | 0 | 768 |
| Similar words, third run | 768 | 639 | 638 | 706 | 706 |
| Short words, third run | 1,152 | 1,043 | 1,043 | 1,122 | 1,122 |

The names were deliberately chosen outside the usual vocabulary. The zero baseline reflects that selection. The third run changed one correct “reveal” into “reveelo”. The familiar spelling remained available. The 95th percentile additional ranking cost was below 0.04 ms on this Mac with one learned name. This excludes ordinary decoding, rendering and event handling.

| Repeated recorded targets outside the tap dictionary | Later attempts | First without | First with | Top three without | Top three with |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 145 | 84 | 112 | 91 | 129 |
| Test | 99 | 59 | 81 | 63 | 92 |

The public replay includes all later gestures even when the first one was already right or unsuitable for learning. The first attempt yielded an example for 43 of 119 development spellings and 34 of 85 test spellings. Among the 39 later test gestures for those 34 words, first choices went from 7 to 29 correct and all 39 appeared in the top three. Repeated recordings may come from different people. The test neither establishes same-user gains nor measures how often people will actually correct unfamiliar words.

The independent simulator app passed all 32 text checks. A straight W-to-Y gesture produced an ordinary word. After deleting it, typing “Werty” and choosing the quoted spelling, the next identical swipe inserted “Werty”. Clearing the field removed the learned reading. Both iOS Release builds and the Mac preview passed signature checks. During concurrent builds the habit index exceeded the regression test’s ten-second deadline. The suite passed unchanged at that deadline after the builds finished. Physical device performance is unverified.

## Build 55 · Distinguishing neighboring keys on short swipes

The same diagonal from the I/O gap to N inserted “turn on” and “log in” in the independent simulator app. A separate regression test checks precise strokes for “turn in” and “log on”. Ducking also uses the turn at A to distinguish the final S and D in “has” and “had”. The new model can reorder two existing choices. It adds 4,917 bytes and was trained on 15,544 comparisons. [Training and replay instructions](Human/README.md#comparing-neighboring-keys) include the two simulation seeds.

| Recorded English gestures | Attempts | First in 54 | First in 55 | Top three in both |
| --- | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,849 | 46,852 | 48,620 |
| Test | 48,401 | 43,039 | 43,041 | 44,756 |
| First range sample | 11,222 | 10,021 | 10,021 | 10,368 |
| Third range sample | 9,871 | 9,002 | 9,002 | 9,270 |

On the repeatedly evaluated public test set, four first choices improved and two regressed. Both losses changed “has” to “had”. The overall gain is small. Top-three membership was identical across the recorded and simulated runs.

| Synthetic prompts across both seeds | Attempts | First in 54 | First in 55 |
| --- | ---: | ---: | ---: |
| Same subject, either tense | 2,304 | 1,796 | 1,807 |
| Usual subjects for has and had | 1,536 | 1,467 | 1,467 |
| Usual phrases for in and on | 2,304 | 2,158 | 2,169 |
| Competing subject for has and had | 1,536 | 648 | 662 |
| Competing phrase for in and on | 2,304 | 1,976 | 1,969 |

The last two rows reuse the motions with the other prompt. Some reversed phrases are unlikely. Others are valid alternatives. In the separate idiom replay, “come in” became “come on” once, leaving 1,725 of 2,048 first choices correct. The 5,376 modern vocabulary and 4,750 specific word cases had identical results to Build 54.

Across three runs of the same 4,000 development gestures on the Mac, median decoder time was 0.723 ms in Build 54 and 0.734 ms in Build 55. The corresponding 95th percentiles were 1.955 ms and 2.026 ms. Run-to-run timings overlap. These numbers exclude touch delivery and rendering.

The independent iOS simulator app passed all 31 text checks, including opening Keyboard tools during a word. In dark mode, the keyboard top edge to Q measured 52 pt in both an empty field and during completion. Only the unframed four-square tools button appeared alongside the three predictions in those captures. Both Release targets and the Mac preview passed signature checks. We have not measured this build on a physical iPhone.

## Build 54 · Recovering common words after a shifted start or lift

When a short swipe misses its first or last key, the ordinary search can lose the intended word completely. Ducking now compares up to two additional common words. A likely alternative gets the third slot. Changing the insertion requires stronger evidence. The same synthetic motion now produces “just as” or “please add” depending on the previous word. Another produces “salt and” or “ask anna”.

[Training and replay instructions](Human/README.md#short-swipes-with-a-shifted-start-or-lift) compare Build 53 with Build 54. The on-device model adds 22,131 bytes to the language resource. It learned from 128,985 comparisons, including 1,995 missing targets, from public training gestures and simulated motions. No personal history was used for these tests.

| Recorded English gestures | Attempts | First in 53 | First in 54 | Top three in 53 | Top three in 54 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,833 | 46,849 | 48,556 | 48,620 |
| Test | 48,401 | 43,026 | 43,039 | 44,709 | 44,756 |
| Test, 2–3 letters | 17,401 | 16,446 | 16,459 | 16,803 | 16,847 |
| Test, 4 letters | 6,794 | 5,879 | 5,879 | 6,236 | 6,239 |
| Test, 5+ letters | 24,206 | 20,701 | 20,701 | 21,670 | 21,670 |
| First range sample | 11,222 | 10,019 | 10,021 | 10,358 | 10,368 |
| Third range sample | 9,871 | 9,000 | 9,002 | 9,264 | 9,270 |

The public [FUTO swipe-1 recordings](https://huggingface.co/datasets/futo-org/swipe.futo.org) include up to two prior prompt words. Rejections count as misses. The three length rows partition the test set. All 13 changed first choices there were gains. The intended word entered the top three 49 times and dropped out twice (“to” and “shot”). The first range sample lost “on” to “in” and gained three first choices. We have evaluated these prompts repeatedly during development.

Among 942 remaining first-choice misses on two- and three-letter test prompts, 388 had the target elsewhere in the bar, 438 returned different words and 116 returned no swipe choice. Of the 388 near misses, 48 confused “has” and “had” and 26 confused “in” and “on”. The maximum distance from the starting point stayed below half a key unit in 83 of the 116 empty results. Simply lowering the activation threshold risks turning taps into swipes.

For the endpoint simulation, we chose the target first and ran each trajectory three ways. The two seeds gave the following combined results.

| Motion | Attempts | First in 53 | First in 54 | Top three in 53 | Top three in 54 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 3,072 | 2,877 | 2,877 | 2,983 | 2,983 |
| Shifted start | 3,072 | 2,143 | 2,157 | 2,627 | 2,656 |
| Shifted lift | 3,072 | 2,413 | 2,420 | 2,575 | 2,602 |

No previously correct first choice or top-three hit was lost in these simulations. An earlier version changed “my friend had” to “my friend has”. Protecting the closer shape when both readings fit fixed that case. Two further sets of 4,608 paired gestures went from 4,139 to 4,140 and 4,085 to 4,085 correct first choices. Across the specificity, current vocabulary, idiom and quick simulations, “subagent” came first on 221 of 226 attempts.

Three runs per version on the same 4,000 public rows gave median decoder times of 0.663 ms in Build 53 and 0.700 ms in Build 54 on the development Mac. The median of the 95th percentiles rose from 1.870 ms to 1.904 ms. Timing excludes activation, rendering and insertion.

The editing, prediction and audio suites passed. All 29 independent simulator text comparisons passed, including “hi”, “yeah ig”, “what if” and “merge the PR”. The signed iOS device and simulator builds and the Mac preview passed signature checks. Physical iPhone accuracy and typing latency remain unmeasured.

## Build 53 · Highlighting the best continuation

The middle slot now offers **morning** after “good mon” and **money** after “save mon”. The literal stays on the left and the other prediction stays available. This comparison runs locally and only changes the order of suggestions. Pressing Space still uses the existing correction rules.

[Replay and training steps](Human/README.md#choosing-the-highlighted-suggestion) compare fc06894 with Build 53 using simulated partial words from the public [FUTO swipe-1 prompts](https://huggingface.co/datasets/futo-org/swipe.futo.org). The target must be the highlighted suggestion. We verified that the same options stayed visible across these replays. Gains and losses count changes in whether the highlight matched the intended word. These prompts have been used repeatedly for development. The results measure neither physical taps nor real acceptance rates.

| Partial words | Examples | Highlighted in 52 | Highlighted in 53 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Missed key | 21,290 | 1,057 | 1,728 | 692 | 21 |
| Neighboring key | 21,290 | 3,693 | 4,340 | 733 | 86 |
| Swapped letters | 20,280 | 4,243 | 4,980 | 886 | 149 |
| Repeated key | 21,290 | 6,661 | 7,092 | 538 | 107 |
| All simulated slips | 84,150 | 15,654 (18.60%) | 18,140 (21.56%) | 2,849 | 363 |
| Clean prefixes | 21,290 | 10,332 | 10,822 | 611 | 121 |

With varied lengths and omission positions, the intended word was highlighted 3,229 times after a missed key, up from 2,670 in 21,290 cases. For complete words with a missing key the count rose from 9,086 to 9,099. Complete words with duplicate or adjacent taps had unchanged totals of 12,301 and 12,136. For 21,290 correctly spelled full words, 196 highlights changed, including two where there had been no highlight.

The 12-unit network adds 15,640 bytes to the model. It learned from 63,473 comparisons using simulated sentence fragments, common phrases and dictionary words. The replay of 105,440 partial words on the development Mac took 0.097 ms per refresh at the median and 0.170 ms at the 95th percentile. This measures prediction and formatting only.

All 29 checks in the independent simulator app passed, including accepting both contextual suggestions and opening Keyboard tools while typing. The keyboard top to Q measured 52 pt in the dark host and on the first light Practice launch after updating from Build 52. Both Release builds and the Mac preview passed signature verification. We have yet to verify these measurements on physical hardware.

The 48,401 recorded swipes produced the same choices as the earlier replay, including 43,026 correct first choices and 44,709 in the top three. The additional 2,048 vocabulary and 4,096 short gesture cases also produced identical results.

## Build 52 · Suggestion bar spacing

In the independent 440 × 956 pt simulator host, the top edge to the Q keycap measured 35 pt in Build 51 and 52 pt in Build 52, matching the stock keyboard screenshot from the same simulator size. The first keycap stayed at y = 661 pt. The four-square button has a plain icon and a 44 × 44 pt target on the right. Review remains in Keyboard tools. At the default setting, the three ordinary suggestion columns each gained about 15 pt of width when Review was previously visible.

All 28 simulator interactions passed, including choosing “morning” on the right, opening the tools panel from a nonempty field and continuing to type. We checked dark mode in Practice and the independent app. The first Practice launch after installing over the previous build showed an extra 17 pt of space above the labels. Reopening Practice restored the expected position. The signed device and simulator builds, Mac preview and regression suite passed. Physical phone spacing remains unverified.

## Build 51 · Context after a missed letter

Typing “good mon” keeps “mon” and “money” visible, and now offers **morning** in the last slot. Try the same three taps after “save”. The new model can also offer **knows** after “he knw” and **known** after “has been knw”. It runs on the device and does not change what Space accepts.

[Replay and training steps](Human/README.md#ranking-continuations-after-a-missed-key) compare Build 50 (e645de6) and 51. We simulated typing errors in the public [FUTO swipe-1 prompts](https://huggingface.co/datasets/futo-org/swipe.futo.org). A success means the target was available next to the literal, with up to two correct preceding words. The first suggestion stayed unchanged across both tests. We have used these sentences repeatedly for development. These results do not measure physical typing or suggestion acceptance.

| Test split | Examples | Visible in 50 | Visible in 51 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Missed key | 21,290 | 2,322 | 4,714 | 2,451 | 59 |
| Neighboring key | 21,290 | 7,545 | 9,421 | 2,112 | 236 |
| Swapped letters | 20,280 | 8,926 | 10,916 | 2,243 | 253 |
| Repeated key | 21,290 | 11,984 | 12,404 | 619 | 199 |
| All simulated slips | 84,150 | 30,777 (36.57%) | 37,455 (44.51%) | 7,425 | 747 |
| Clean prefixes | 21,290 | 15,077 | 15,429 | 438 | 86 |

On a second replay of the same prompts, we varied the number of taps and the position of the omitted key. With equal numbers of taps for each matched pair, missed-key recovery rose from 4,383 to 7,253 of 21,290. Clean prefixes improved from 11,034 to 11,473. Some plausible endings still compete. “Is the curren” lost “currently” to “currency”. On development prompts, the original slip test improved from 33,077 to 40,560 of 90,104.

The 12-unit decision network used 63,975 comparisons from 85,000 simulated public English examples. It adds 12,579 bytes to the existing model. In three runs per build on this Mac using the same 9,586 refreshes as in Build 50, median prediction refresh rose from 0.075 to 0.104 ms. The median 95th percentile rose from 0.149 to 0.199 ms. These timings exclude drawing, host callbacks and haptics.

The recorded swipe test returned the same choices for all 48,401 gestures, including 43,026 correct first choices and 44,709 correct top-three results. All outputs on the 2,048 recent vocabulary and control swipes and 4,096 quick swipes also matched Build 50. The Swift regressions passed, including 255 texting terms.

The independent simulator host passed all 27 checks. The keyboard left “Good mon” untouched until the right suggestion was tapped, then produced “Good morning”. The middle slot still highlights “money” in this example. The release simulator, signed iPhone app and Mac preview built successfully. Physical iPhone behavior remains unverified.

## Build 50 · Completing unfinished words after a slip

Type “vibe cdoi” to see **coding** or “parallel suabge” to see **subagents**. The keyboard keeps the literal and uses the existing local language model to rank continuations. You choose whether to finish the word. No new model weights or typing history are required.

[Replay steps](Human/README.md#finishing-a-word-after-a-typing-mistake) compare d349d28 and Build 50. We used only the text of the public [FUTO swipe-1 prompts](https://huggingface.co/datasets/futo-org/swipe.futo.org) here. For each English word of at least five letters with preceding context, we took roughly two thirds of the word, at least four letters, and simulated one mistake near the middle. We counted the intended word in either of the two slots beside the literal. We inspected failures on both splits during development. These are simulated mistakes with correct preceding text, and the numbers do not measure real tap accuracy or how often people would accept a suggestion.

| Public test prompts | Examples | Visible in 49 | Visible in 50 |
| --- | ---: | ---: | ---: |
| Neighboring key | 21,290 | 8 | 7,545 |
| Swapped letters | 20,280 | 0 | 8,926 |
| Repeated key | 21,290 | 1,809 | 11,984 |
| Missed key | 21,290 | 249 | 2,322 |
| All simulated slips | 84,150 | 2,066 (2.46%) | 30,777 (36.57%) |
| Correct prefixes | 21,290 | 15,077 | 15,077 |

No previously visible target disappeared in either split. Other suggestions changed on 267 clean test prefixes. Development improved from 2,179 to 33,077 of 90,104 simulated slips. A separate set of 53 hand-picked phrases and controls improved from 7 to 131 of 212 slips. Missed keys remain hard, especially when three letters leave many plausible words. The broader search needs four typed letters.

In three runs per build on this Mac, sampling every eleventh input from the first test row (9,586 refreshes), median refresh time rose from 0.074 to 0.083 ms. The median 95th percentile went from 0.153 to 0.171 ms. These timings include the simulated field and prediction update and exclude drawing and keyboard host latency.

Seven additions to the vocabulary recovered 365 first choices across 448 simulated swipes on those terms. No first choices changed on the 1,600 controls. The 48,401 recorded test gestures held at 43,026 first choices and 44,709 top three. Development held at 46,833 first choices out of 52,565. One development swipe for “pioneer” dropped out of the top three when “pinger” replaced “pointer” in first place.

The regression suite passed, including 255 texting terms. An independent simulator host app passed all 26 interaction checks. With “vibe cdoi” in the field, it confirmed the original text, tapped the middle suggestion and received “vibe coding”. The simulator, signed iPhone release and Mac preview built successfully. We did not run this release on a physical iPhone.

## Build 49 · Review after mixed input

In a replay of 9,614 uncertain swipes, local Review proposed the correct word 41 times, up from 19. Suggestions against an already correct word fell from 21 to four. Two other proposals changed one wrong word to another. For example, it can preserve a second reading of “to” until the user finishes “go to far away”. No change is applied without a tap.

[Replay steps](Human/README.md#revisiting-a-swipe-after-two-more-words) compare 5e46d5f and Build 49 on the same close candidates from public [FUTO swipe-1 gestures](https://huggingface.co/datasets/futo-org/swipe.futo.org). We used the splits repeatedly to inspect errors. Each case supplies one swipe and up to two correct prompt words on each side. The test counts suggestions that pass the local safety checks. It does not measure the optional Apple model, text entered with multiple errors, how often someone opens Review, or how many suggestions they accept.

| Close candidates | Cases | Correct proposals, 48 → 49 | Proposed changing a correct word | Wrong to wrong |
| --- | ---: | ---: | ---: | ---: |
| Development | 10,121 | 21 → 43 | 17 → 3 | 13 → 1 |
| Test | 9,614 | 19 → 41 | 21 → 4 | 4 → 2 |
| First range sample | 558 | 3 → 5 | 0 → 1 | 0 → 0 |
| Second range sample | 883 | 1 → 3 | 0 → 2 | 0 → 1 |
| Third range sample | 594 | 3 → 1 | 0 → 0 | 0 → 0 |

Build 49 also keeps alternate spellings with an identical path if they occur in the learned double-letter table. Including them adds 946 development cases and 793 test cases. It recovered one more development word, “too” in “they have too much”, with no change to the test proposals. On the test set, 41 of the 47 proposals matched the prompt. Only 41 of 782 available corrections were recovered. The remaining false suggestions against correct words changed “shores”, “week”, “toads” and “wheat”. The initial predictions matched Build 48 on every recorded development and test gesture. On the 48,401 test gestures, the first choice stayed at 43,026 correct.

The decision network adds 21,198 bytes. Across five Mac runs over the 10,407 expanded test cases, the median local scoring and validation cost was 0.011 ms per case. The median 95th percentile was 0.022 ms. These times exclude decoding the initial gesture, drawing the UI and any optional Apple model call.

The regression suite passed, including mixed tapping and swiping, punctuation, Undo, protected terms, a change of field and a cursor move. The keyboard passed all 25 checks in an independent iOS simulator host app. The final check left “Go to far away” in the field until a tap on “too far away” produced “Go too far away”. The signed iPhone build passed verification. We did not run this build on physical hardware.

## Build 48 · Choosing between familiar words

In 48,401 recorded English gestures the first choice improved from 88.85% to 88.89%. Of the 22 recovered words, 15 had at most three letters. “Airport” and “endeavor” also took first place again. The two new errors were “but” becoming “by” and “got” becoming “for”. The top three stayed at 92.37%. When we simulated faster motion by dropping samples, short words accounted for 35 of the 46 additional correct first choices.

[Replay steps](Human/README.md#ranking-close-swipes-with-learned-word-classes) compare 8c4c776 and Build 48 with the same [FUTO swipe-1](https://huggingface.co/datasets/futo-org/swipe.futo.org) paths, up to two preceding words and no personal history. Rejections count as misses. These are prompted sentences. We have used the splits repeatedly, including inspecting errors to design the safeguards. Results on new conversational swipes may differ.

| Recorded gestures | Attempts | First, 47 → 48 | Top three, 47 → 48 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,823 → 46,833 | 48,557 → 48,557 | 13 | 3 |
| Test | 48,401 | 43,006 → 43,026 | 44,709 → 44,709 | 22 | 2 |
| First range sample | 11,222 | 10,015 → 10,019 | 10,358 → 10,358 | 6 | 2 |
| Second range sample | 11,604 | 10,208 → 10,213 | 10,587 → 10,587 | 5 | 0 |
| Third range sample | 9,871 | 8,999 → 9,000 | 9,264 → 9,264 | 1 | 0 |
| Faster development replay | 52,472 | 45,704 → 45,737 | 47,684 → 47,684 | 38 | 5 |
| Faster test replay | 48,355 | 41,850 → 41,896 | 43,824 → 43,824 | 49 | 3 |

| Test word length | Attempts | First, 47 → 48 | Build 48 |
| --- | ---: | ---: | ---: |
| 2–3 letters | 17,401 | 16,433 → 16,446 | 94.51% |
| 4–6 letters | 17,326 | 14,780 → 14,785 | 85.33% |
| 7 or more letters | 13,674 | 11,793 → 11,795 | 86.26% |

The model uses 16 learned groups of words that tend to follow similar cues. It shares the existing 4,096-word input vocabulary. The original next-word network has 512 named outputs. For short uncertain swipes, a second network trained on 126,215 comparisons weighs those signals with motion and spelling evidence. For a longer word from the extended vocabulary, a poor final key match or a strong contextual cue for the current word can keep a rare name out of first place.

| Simulated swipes | Attempts | First, 47 → 48 | Top three, 47 → 48 |
| --- | ---: | ---: | ---: |
| New prompts, first seed | 6,144 | 5,358 → 5,365 | 5,754 → 5,754 |
| New prompts, second seed | 6,144 | 5,384 → 5,388 | 5,763 → 5,763 |
| Two-key contexts | 3,840 | 3,482 → 3,494 | 3,695 → 3,695 |
| Short turns, first seed | 4,608 | 4,135 → 4,139 | 4,468 → 4,468 |
| Short turns, second seed | 4,608 | 4,084 → 4,085 | 4,456 → 4,456 |

The two new sets repeat the same 96 prompts with different motions. They gained 12 first choices and lost one, “we all had” becoming “we all her”. “Subagent” was first 121 times and in the top three 127 times across 128 attempts on both builds. The short context tests also show the risk of a plausible phrase overriding intent. “Turn in” became “turn on” once and “now or” became “now it” twice.

After evaluation we selected ten synthetic traces and tested each with two prefixes. With identical input, the new model returned “please add” and “so sad”, “we had” and “she has”, “what if” and “yeah ig”. All 20 selected checks passed, up from ten. The full regression suite and 24 input checks in a separate simulator host app passed. In the short-word challenge, “hi”, “ig” and “idk” each came first on 50 of 50 swipes. “Ilk” still failed all 50 attempts.

The two new tables and weights add 204,105 bytes to the bundled model. Six interleaved runs per version on the same 4,000 development gestures measured 0.669 → 0.693 ms median decoding time, 1.880 → 1.965 ms at the 95th percentile and 22.5 → 22.7 MiB median peak process footprint on the Mac. The timings exclude UI work and device haptics. The signed iPhone build passed verification. We did not run it on physical hardware.

## Build 47 · Keeping the turns that distinguish longer words

On 48,401 recorded test gestures, Ducking recovered 117 correct first choices and lost three, raising accuracy from 88.62% to 88.85%. Words with at least seven letters accounted for 90 of the 114 additional correct results. The top three gained 115. First-choice accuracy on words up to three letters stayed unchanged. The regressions were “airport” becoming “alleppey”, “endeavor” becoming “endecott” and “unlike” becoming “unless”.

[Replay steps](Human/README.md#matching-individual-turns) compare f59f968 with Build 47. Each uses the same [FUTO swipe-1 recordings](https://huggingface.co/datasets/futo-org/swipe.futo.org), up to two preceding words and no personal history. Rejected gestures count as misses. The faster versions use fewer samples from the same recordings. The splits have been used on previous builds.

| Recorded gestures | Attempts | First, 46 → 47 | Top three, 46 → 47 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,717 → 46,823 | 48,441 → 48,557 | 108 | 2 |
| Test | 48,401 | 42,892 → 43,006 | 44,594 → 44,709 | 117 | 3 |
| First range sample | 11,222 | 9,995 → 10,015 | 10,338 → 10,358 | 21 | 1 |
| Second range sample | 11,604 | 10,175 → 10,208 | 10,556 → 10,587 | 34 | 1 |
| Third range sample | 9,871 | 8,980 → 8,999 | 9,242 → 9,264 | 19 | 0 |
| Faster development replay | 52,472 | 45,610 → 45,704 | 47,596 → 47,684 | 96 | 2 |
| Faster test replay | 48,355 | 41,736 → 41,850 | 43,729 → 43,824 | 119 | 5 |

The new model checks whether the swipe visits each key in order. A turn can be rounded even when the next key is hit directly. Direction matters at each turn. Ducking consults the extended word list only for sufficiently long, uncertain swipes. The search uses the existing file-backed index and stops after 48 possible matches. When a shorter specialist word misses an important turn, it can still be offered as an alternative. Withholding the strongest replacement keeps the original word instead of automatically moving a weaker candidate into first place.

| Simulated gestures | Attempts | First, 46 → 47 | Top three, 46 → 47 |
| --- | ---: | ---: | ---: |
| First set of turns | 5,120 | 4,000 → 4,053 | 4,285 → 4,332 |
| Second set of turns | 5,120 | 3,997 → 4,049 | 4,318 → 4,372 |
| Extended vocabulary across both | 2,048 | 1,007 → 1,104 | 1,059 → 1,157 |
| Short controls across both | 2,048 | 1,672 → 1,672 | 1,845 → 1,845 |

The last two rows are subsets of the first two. Both sets informed the safeguards and use the same words with different motions. First choices improved on 105 swipes without a new first-choice error. Most gains came from the extended vocabulary, which still missed nearly half its targets. Separate regression cases check the original “keyword” swipes that became “letter” and “jerries”, “battery” becoming “barrett” and “keyboard” becoming “lesser”. In the first off-center simulation, “invitation” became “omission” and “mirror” became “motor”, with no change to top-three accuracy. The second seed gained five correct first choices but lost one top-three result.

The new weights add 25,859 bytes to the bundled model. Six interleaved runs per version on the same 4,000 development gestures measured 0.659 → 0.700 ms median decoding time, 1.828 → 1.976 ms at the 95th percentile and 22.6 → 22.5 MiB median peak process footprint on the Mac. The first runs were slower after the simulator booted. In the second series alone the medians were 0.655 and 0.685 ms. These timings exclude UI rendering and do not measure iPhone latency.

The regression suite passed, including eight fixed long swipes. The Release keyboard passed all 24 checks in a separate host app on a simulator. The signed iPhone build passed signature verification. We did not run this build on physical hardware.

## Build 46 · Finding words missing from all three suggestions

On 48,401 [FUTO swipe-1](https://huggingface.co/datasets/futo-org/swipe.futo.org) test gestures, the first choice improved by 296 words. The top three improved by 340. Words of seven or more letters accounted for 196 of the net first-choice gains. The new search recovered “connectivity” from “coercivity”, “spring” from “sorting” and “consecutive” from “conceptions”. The nine regressions included “boundary” becoming “bounty” and “international” becoming “intentional”.

[Replay steps](Human/README.md#recovering-missing-words-from-key-order) compare 27a36f5 against the new decoder using each build's vocabulary. Both use an empty personal history and the same preceding words. Rejections count as misses. The original recordings and the faster simulations share prompts and paths. The faster variants keep fewer samples and exclude single letters and invalid timing.

| Recorded gestures | Attempts | First, 45 → 46 | Top three, 45 → 46 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,402 → 46,717 | 48,086 → 48,441 | 321 | 6 |
| Test | 48,401 | 42,596 → 42,892 | 44,254 → 44,594 | 305 | 9 |
| First range sample | 11,222 | 9,928 → 9,995 | 10,263 → 10,338 | 67 | 0 |
| Second range sample | 11,604 | 10,118 → 10,175 | 10,490 → 10,556 | 58 | 1 |
| Third range sample | 9,871 | 8,935 → 8,980 | 9,188 → 9,242 | 47 | 2 |
| Faster development replay | 52,472 | 45,372 → 45,610 | 47,316 → 47,596 | 239 | 1 |
| Faster test replay | 48,355 | 41,521 → 41,736 | 43,478 → 43,729 | 219 | 4 |

The search uses the temporal network's 32 frames to identify the keys the thumb may have visited, in order. It tests possible starting and ending keys against the existing dictionary buckets and scores at most 72 matching paths. Both key sequence networks then evaluate the most promising words. A small learned model checks these against the original result, taking the preceding words and sampling density into account. Uncertain alternatives can go into the third slot. A strong match can take first place and leave the original in second. A clipped “developer” gesture that had offered “door”, “supper” and “despite” now offers “developer”, “door” and “supper”.

[Merriam-Webster's September 2026 additions](https://www.globenewswire.com/news-release/2026/09/15/3361828/0/en/1-400-new-words-and-definitions-added-to-merriam-webster.html/) informed 18 supplemental spellings including FAFO, promposal, shishito, rickrolling and memecoin. Several spellings are common informal variants or inflections. The date is the dictionary update. Many of the words have been in use for years.

| Off-center simulation | Attempts | First, 45 → 46 | Top three, 45 → 46 |
| --- | ---: | ---: | ---: |
| Vocabulary group, first seed | 768 | 44 → 685 | 46 → 724 |
| Vocabulary group, second seed | 768 | 44 → 681 | 47 → 718 |
| Other groups, first seed | 5,376 | 4,650 → 4,651 | 4,941 → 4,943 |
| Other groups, second seed | 5,376 | 4,568 → 4,572 | 4,886 → 4,895 |

Most of the improvement on these simulations came from vocabulary coverage. The second seed also produced three new misses including “proposals” becoming “promposals”. Both short-word groups were unchanged. The original rapid-swipe and rounded-turn checks retained their first-choice scores. On a separate run of the short-word benchmark, two long control strokes for “keyword” became “letter” and “jerries”. One “battery” became “barrett” on the drift benchmark.

The new weights add 16,895 bytes to the bundled model. After the other replays finished, three interleaved runs per version on the same 4,000 development gestures measured 0.646 → 0.653 ms median decoding time, 1.764 → 1.840 ms at the 95th percentile and 22.3 → 22.6 MiB median peak process footprint on the Mac. An earlier measurement during concurrent work varied substantially. These timings exclude UI rendering and do not measure iPhone latency.

The release passed 24 typing checks in an independent simulator app. The signed iPhone build, simulator build, Mac preview, audio conversion and regression tests passed. On the first run under concurrent build load, a vocabulary preparation check timed out and its dependent prediction check failed. Both passed on rerun with the same ten-second timeout. No physical phone was connected.

## Build 45 · Close calls on short swipes

[Replay instructions](Human/README.md#short-swipe-alternatives) compare Build 44 (4a84d98) and Build 45 with no personal history. The [FUTO swipe-1 recordings](https://huggingface.co/datasets/futo-org/swipe.futo.org) include up to two preceding words from the prompt. Rejected swipes count as misses. The range samples were also evaluated on earlier builds.

| Recorded gestures | Attempts | First, 44 → 45 | Top three, 44 → 45 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,387 → 46,402 | 48,086 → 48,086 | 31 | 16 |
| Test | 48,401 | 42,578 → 42,596 | 44,255 → 44,254 | 26 | 8 |
| First range sample | 11,222 | 9,929 → 9,928 | 10,263 → 10,263 | 4 | 5 |
| Second range sample | 11,604 | 10,106 → 10,118 | 10,490 → 10,490 | 13 | 1 |
| Third range sample | 9,871 | 8,931 → 8,935 | 9,188 → 9,188 | 5 | 1 |

On the recorded test split, the first choice improved by 18 words out of 48,401. Four “had” swipes previously read as “has” improved. Three “thus” swipes became “this”. One fewer target appeared in the top three.

The on-device model compares a close alternative with the original winner. It considers the time spent near keys, how closely the motion follows each spelling, and the preceding words. It shares the two sequence readings with existing passes. Separate rules handle subject agreement, requests like “please add” and repeated vowels in “our son” and “sometime soon”. The results include those rules. An early candidate changed “I ate dinner” to “I are dinner”. The release preserves the existing subject-aware decision.

| Simulation | Attempts | First, 44 → 45 | Top three, 44 → 45 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Short words, first seed | 4,608 | 4,005 → 4,135 | 4,467 → 4,468 | 141 | 11 |
| Short words, second seed | 4,608 | 3,982 → 4,084 | 4,451 → 4,456 | 123 | 21 |
| Quick swipes | 4,096 | 3,727 → 3,751 | 3,990 → 3,990 | 27 | 3 |
| Compact strokes | 5,600 | 5,065 → 5,080 | 5,363 → 5,364 | 17 | 2 |
| Two-letter context | 3,840 | 3,482 → 3,482 | 3,695 → 3,695 | 0 | 0 |

The two short-word runs use the same prompts with different gestures. Overall, 264 first choices improved and 32 regressed. “Add” went from 73 to 137 correct out of 192, while “as” stayed at 150. “Soon” improved from 137 to 179 and “son” from 175 to 178. The biggest tradeoff was tense. “Had” improved from 1,100 to 1,210 while “has” fell from 1,432 to 1,410, each out of 1,536. The protected texting and longer-word groups were unchanged, including 94 of 96 correct “subagent” swipes. These are targeted simulations, so the size of this gain is specific to these prompts.

The 5,376 current-vocabulary checks held at 4,665 correct first choices. On 4,750 specificity checks, one “pod” changed to “loud”, taking first choices from 4,524 to 4,523. The top three held at 4,674.

The weights add 51,194 bytes to the bundled resource. Three interleaved runs per build on the same 4,000 development gestures measured 0.755 → 0.764 ms median decode time and 2.093 → 2.098 ms at the 95th percentile. Median peak process footprint was 23.7 → 22.5 MiB. These Mac process measurements include normal variation. They do not establish a memory saving or measure iPhone touch latency.

Swift regression checks, microphone conversion, the simulator release, signed iPhone build and Mac preview passed. An independent host app verified 24 typing results on a clone of the prepared simulator. The original simulator retained Ducking after shutdown and an in-place update. The Revyl launcher separately enabled and selected Ducking on a fresh iPhone using the configured cloud build. No physical iPhone was connected.

## Build 44 · Reading turns inside longer words

On the public test split, Ducking gained 78 first choices across 48,401 words. The gain was smaller on 9,871 gestures downloaded after the weights and thresholds were frozen. On that sample, “module” replaced “middle” correctly, but “weekly” became “willy”. Two- and three-letter target accuracy was unchanged in all five public comparisons.

[Replay instructions](Human/README.md#reading-rounded-turns) compare 26b8366 against the release with no personal profile. The [FUTO swipe-1](https://huggingface.co/datasets/futo-org/swipe.futo.org) prompts supply up to two preceding words. Counts include rejected gestures. The first four files were used in previous releases. Development and the first range sample informed the new decision rules. The fresh sample uses different byte ranges, but contributors and prompts may overlap. These data measure prompted prose, and do not establish a gain for a particular person's messages.

| Recorded gestures | Attempts | First, 43 → 44 | Top three, 43 → 44 | Gains | Losses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,310 → 46,387 | 48,079 → 48,086 | 105 | 28 |
| Test | 48,401 | 42,500 → 42,578 | 44,251 → 44,255 | 113 | 35 |
| First range sample | 11,222 | 9,913 → 9,929 | 10,263 → 10,263 | 21 | 5 |
| Second range sample | 11,604 | 10,097 → 10,106 | 10,489 → 10,490 | 24 | 15 |
| Fresh sample | 9,871 | 8,924 → 8,931 | 9,189 → 9,188 | 12 | 5 |

Of the 78 additional correct first choices on test, 43 came from four to six letters and 35 from seven or more. Six “these” swipes previously read as “the” improved. The tests also preserve a deliberate “the”, “starts” and “suicidal” alongside three rounded development paths for “these”, “stars” and “social”.

A temporal convolutional network reads nine neighboring frames together. A direct swap for the existing sequence reader lost one correct first choice overall on development (58 gains, 59 losses). The released keyboard uses both readings on ambiguous curved strokes. A 12-unit network compares the motion, word frequency, context and evidence for each sequence. A strong phrase prediction can yield to a longer common word only when both readers favor it. Exact paths, saved spellings, shorthand and matching corrections keep their existing handling. The new networks trained on 54,170 strokes and 10,273 candidate comparisons respectively. The model resource grew by 57,659 bytes. The vocabulary grew by 162 bytes.

[Dictionary.com’s 2026 winter additions](https://www.dictionary.com/articles/fan-favorite-winter-word-drop-2026) informed a small vocabulary update including “copium”, “isekai”, “roguelike”, “femtech” and “timebox”. These words have earlier histories. The update includes related forms and words for fandoms. Adding “Beyhive” alone displaced eight previously correct “beehive” swipes on the first seed. Including both spellings cut that loss to two.

| Simulation | Attempts | First, 43 → 44 | Top three, 43 → 44 |
| --- | ---: | ---: | ---: |
| Current vocabulary, first seed | 768 | 142 → 731 | 144 → 762 |
| Current vocabulary, second seed | 768 | 143 → 727 | 144 → 762 |
| All six groups, first seed | 4,608 | 3,400 → 3,994 | 3,692 → 4,321 |
| All six groups, second seed | 4,608 | 3,369 → 3,976 | 3,703 → 4,331 |
| Earlier modern vocabulary suite | 5,376 | 4,663 → 4,665 | 5,047 → 5,046 |
| Specificity suite | 4,750 | 4,525 → 4,524 | 4,674 → 4,674 |
| Extended vocabulary | 3,200 | 3,006 → 3,005 | 3,034 → 3,034 |

Both seeds repeat the same 96 prompts. Most of the large gains come from making previously missing words available. With the vocabulary change alone, the first seed reached 3,998 and the second reached 3,977. The new motion check cost four and one respectively. Both short groups stayed flat. A separate run of the standard benchmark got 600 of 600 specialist words and 476 of 480 current words. All four misses in the latter were “worktrees”.

Three interleaved runs per release on the same 4,000 recorded gestures used the Mac command-line decoder. The median of the three per-run medians was 0.625 → 0.628 ms. The median 95th percentile was 1.754 → 1.735 ms. These small changes are within the run-to-run variation. Median peak process footprint rose from 21.55 to 23.52 MiB. The measurements include the resource load in peak memory and exclude UI and activation from decoder timing.

Swift regression and audio checks, release builds, signature checks and the Mac preview passed. All 24 expected strings matched in the iPhone simulator host test. “Subagent” stayed first on all 96 simulated attempts across the two new seeds. There is no new physical iPhone memory or latency measurement.

## Build 43 · Fast swipes and slips at lift

Balanced now checks whether your thumb moved early and slowed near the next key. A short W to E can register as “we” even when the stroke covers less than one key. When the finger barely moves initially and accelerates just before lift, a tap can stay a tap. The eight-unit model uses up to 40 timestamps from the current contact, which are cleared at lift or cancellation. It trained on 71,429 synthetic contacts, including 37,667 deliberate swipes. Low, High, Off, overlapping thumbs and taps inside a word keep their earlier behavior.

[Replay instructions](Human/README.md#timing-within-a-swipe) compare 17ce951 with Build 43. Each trial pairs a prompted swipe with a tap that slips to the same endpoint in the same time. The first column of counts includes gestures missed entirely. Fewer accidental swipes is better. The last column removes the early jitter from the slips.

| Simulation | Pairs | Correct first words, 42 → 43 | Accidental swipes, 42 → 43 | Accidental swipes without jitter |
| --- | ---: | ---: | ---: | ---: |
| Fast, development | 3,200 | 2,779 → 2,898 | 441 → 410 | 803 → 779 |
| Fast, seed 805393 | 3,200 | 2,802 → 2,915 | 485 → 447 | 839 → 816 |
| Fast, fresh seed 729691 | 3,200 | 2,804 → 2,918 | 473 → 449 | 817 → 789 |
| Longer, development | 2,000 | 1,973 → 1,999 | 66 → 20 | 84 → 82 |
| Longer, seed 324842 | 2,000 | 1,972 → 1,996 | 67 → 16 | 86 → 79 |
| Longer, fresh seed 133157 | 2,000 | 1,972 → 1,992 | 55 → 19 | — |

The fresh seeds were generated after tuning. They use familiar generators. On the fresh fast set, “we” improved from 140 to 176 out of 200, “as” from 149 to 175 and “ok” from 158 to 185. “ig” stayed at 192. Missing early events still make a fast slip difficult to identify. The modern vocabulary set gained two first choices (4,661 → 4,663 of 5,376). The two context runs gained 12 and seven (3,470 → 3,482 and 3,455 → 3,462 of 3,840 each).

The public FUTO comparison includes all contacts lasting 40–270 ms from the four replay files. All outputs matched Build 42 across 12,188 word gestures and 1,039 single-letter prompts. An earlier candidate lost 25 correct development swipes. A later version missed “as” in the test file. Both informed the final limits. These replays demonstrate preservation on known inputs. They provide no evidence of an accuracy gain for real users.

Two runs of the isolated motion tracker and activation decision on the Mac took 147–162 ns per contact in Build 42 and 526–583 ns in Build 43 (medians, with builds running). This excludes word ranking, the UI and haptic latency.

Swift editing, regression and audio checks passed. Both iOS Release builds and the Mac preview passed signature verification. A clone of the configured iPhone simulator passed all 24 expected text comparisons in the host UI test. The original simulator opened Practice with Ducking selected after updating. No physical iPhone measurements were taken.

## Build 42 · Context for two-letter swipes

One ambiguous stroke now gives “what if” at the start of a sentence, “I know what it” in the middle, and “yeah ig” in a reply. A ten-unit on-device model combines the motion score, the two preceding words and counts for common two-letter continuations. It distinguishes openings from longer phrases. When the words share the same last key, the starting position has to be close for context to change the answer. Saved two-letter words get priority on a close, same-start swipe that lands clearly nearer the saved last letter. Tests repeat the stroke with different contexts, punctuation and a personal “IG”, then check a direct swipe for “if”.

[Replay instructions](Human/README.md#context-for-two-letter-swipes) compare 882e0bb with Build 42. The training run produced 17,640 close contests including 1,396 correct alternatives. The model and 1,046 rows of counts add 33,169 bytes. No keyboard text leaves the device for training or prediction.

| Simulation | Attempts | First, 41 → 42 | Top three, 41 → 42 | Gained | Lost |
| --- | ---: | ---: | ---: | ---: | ---: |
| Context development | 3,840 | 3,446 → 3,470 | 3,679 → 3,682 | 24 | 0 |
| Same prompts, different motion | 3,840 | 3,441 → 3,455 | 3,678 → 3,678 | 17 | 3 |
| Different prompts | 960 | 891 → 892 | 907 → 907 | 2 | 1 |
| Modern vocabulary and controls | 5,376 | 4,649 → 4,661 | 5,045 → 5,045 | 12 | 0 |
| Paired contexts | 3,000 | 2,743 → 2,748 | 2,899 → 2,899 | 6 | 1 |
| Reversed contexts | 3,000 | 2,134 → 2,127 | 2,838 → 2,838 | 3 | 10 |
| Balanced neighbors | 4,200 | 3,315 → 3,321 | 3,943 → 3,944 | 14 | 8 |
| Arcs without context | 1,500 | 1,464 → 1,464 | 1,476 → 1,476 | 0 | 0 |

Across the first two sets “ig” rose from 296 to 307 of 360 and “if” from 637 to 648 of 840. The balanced test lost two “if” first choices overall. Reversing the prompts puts genuine gestures in misleading contexts. For example, “send if” sometimes became “send it”. These comparisons informed tuning and repeat a small number of intended phrases. They include missed activations and use no personal history.

The public FUTO replays only include two-letter targets with a preceding word. Development gained one first choice (6,698 → 6,699 of 7,028). Test stayed at 6,098 of 6,387. The first range sample lost one (“and on” became “and in”, 1,456 → 1,455 of 1,553). The second stayed at 1,441 of 1,575. All four top-three totals stayed the same. There is no evidence of an overall improvement on recorded prose.

Swift regression checks, the Mac preview and the Revyl simulator build passed. The installed extension binary and model matched the downloaded build. Practice reopened with Ducking selected. Local release builds ran out of space, so simulator verification used the cloud Debug build. There is no new signed device build or physical iPhone latency measurement.

## Build 41 · Ambiguous swipe endings

“I vibecoded” and “she vibecodes” can have almost the same final stroke. When two closely ranked words share a stem, a small on-device model now compares the path through the keys, the lift location, word frequency and the preceding word. It reuses the existing key sequence reading. A possible plural needs evidence of a final S. This prevents “some shared” from turning into “some shares” on six control swipes that failed during development.

[Replay instructions](Human/README.md#ambiguous-swipe-endings) compare b825c9f with Build 41. These are first choices without personalization. Rejected gestures count as misses. Gains and losses count changes in first-choice correctness.

| Set | Attempts | First, 40 → 41 | Top three, 40 → 41 | Gained | Lost |
| --- | ---: | ---: | ---: | ---: | ---: |
| Modern vocabulary and controls | 5,376 | 4,578 → 4,649 | 5,041 → 5,045 | 71 | 0 |
| Fresh paired gestures and controls | 2,304 | 2,013 → 2,084 | 2,241 → 2,241 | 71 | 0 |
| FUTO development | 52,565 | 46,296 → 46,309 | 48,079 → 48,079 | 13 | 0 |
| FUTO test | 48,401 | 42,489 → 42,500 | 44,251 → 44,251 | 11 | 0 |
| First public sample | 11,222 | 9,911 → 9,914 | 10,263 → 10,263 | 3 | 0 |
| Second public sample | 11,604 | 10,097 → 10,097 | 10,489 → 10,489 | 0 | 0 |

The modern set informed tuning. It recovered 14 of the 17 first choices lost in Build 40. “A developer” rose from 18 to 41 of 48, “I vibecoded” from 38 to 48 and “some screenshots” from 45 to 48. “A subagent” stayed at 47 of 48. The fresh set uses new strokes and emphasizes similar endings. Its biggest gains came from “a listener” and “a developer”. Many words and contexts recur. The public results show a much smaller overall benefit of about 0.02 percentage points on the test split. These recordings use public prompts and are reused across builds.

The ten-unit selector trained on 9,432 close comparisons, including 315 correct alternatives, from 19,000 simulated strokes and 15,636 public training strokes. A table of 199 preceding words estimates how likely each ending is in context. Together they add 10,396 bytes to the bundled model. No cloud model or new permissions are involved.

Across three interleaved optimized Mac runs per build on the modern set, median decoder latency rose from 0.869 to 0.879 ms. Median p95 rose from 1.924 to 1.935 ms. The replay process peaked at about 29.1 MiB for both builds. These numbers exclude activation, rendering and haptics.

The regression suite, benchmarks, signed device build, simulator build and Mac preview passed. The saved simulator reopened Practice with Ducking selected after installation. Low disk space prevented a separate simulator run of the host UI suite. This build has no physical iPhone measurements.

## Build 40 · Suggestions while typing

After “let me k” the suggestion strip now offers “know” alongside the literal “k”. After “vibe c” it offers “coding”. Previously a short spelling or a generic completion could hide the word predicted before tapping. The same on-device language model now scores the preceding two words as the prefix grows. It has less influence from three letters onward. A compact prefix index references the swipe vocabulary without adding those words to automatic spelling correction. The two open slots also consider neighboring-key typos and transpositions. Accepting an alternative requires a tap.

[Replay instructions](Human/README.md#keeping-suggestions-while-typing) compare 7461d4c with Build 40. “First” means the first alternative beside the typed text. “Visible” means in either of the two available alternative slots before personal history or phrase edits. Gains and losses count changes in visibility.

| Prompt set | Trials | First, 39 → 40 | Visible, 39 → 40 | Gained | Lost |
| --- | ---: | ---: | ---: | ---: | ---: |
| FUTO development prefixes | 21,622 | 5,332 → 7,113 | 6,954 → 9,355 | 2,997 | 596 |
| FUTO test prefixes | 20,209 | 4,781 → 6,420 | 6,352 → 8,578 | 2,818 | 592 |
| Development with a synthetic typo | 4,157 | 2,471 → 2,579 | 2,627 → 2,653 | 36 | 10 |
| Test with a synthetic typo | 3,918 | 2,383 → 2,490 | 2,523 → 2,547 | 33 | 9 |
| Conversation prefixes | 133 | 80 → 119 | 91 → 125 | 34 | 0 |
| Current vocabulary prefixes | 134 | 26 → 127 | 35 → 134 | 99 | 0 |

Each proper prefix of up to five letters counts once per sampled word. The public splits are reused and contain prompted prose. We generated exact typed prefixes from the transcripts. The public data supplies no tap locations for this replay. Both curated sets overlap with the phrase cues. On the test split the target was visible after one letter 1,891 of 5,872 times, up from 1,525. After five letters it was visible 1,650 of 2,382 times, up from 1,058. The comparison includes losses such as “could” after “I c”, where “can” and “can't” took both slots.

The 25 dictionary additions include “skibidi”, “ragefarming”, “vibecode” and related forms. For close swipes after a subject, the keyboard can prefer a verb like “streamed” over “streamer”. Explicit counts can favor plurals. An earlier version treated “some” as a count and changed “some preordered” to “some preorders” on 16 trials, so that cue was removed.

| Simulated swipes | Attempts | First, 39 → 40 | Lost |
| --- | ---: | ---: | ---: |
| Added vocabulary | 768 | 46 → 698 | 0 |
| Nearby familiar words | 768 | 645 → 641 | 4 |
| Common short words | 768 | 680 → 680 | 0 |
| Specific words | 768 | 720 → 720 | 0 |
| Verbs | 768 | 631 → 630 | 9 |
| Nouns | 768 | 591 → 626 | 3 |
| Other endings | 768 | 584 → 583 | 1 |

Across 5,376 attempts, first choices rose from 3,897 to 4,578 and top three from 4,306 to 5,041. The test deliberately emphasizes the new spellings. It informed development. The 17 losses were “coded” becoming “coder”, “screenshots” becoming “screenshotted”, and “vibecoded” or “vibecoder” becoming “vibecode” or “vibecodes”. “Subagent” stayed at 47/48, “subagents” at 48/48, “hi” at 43/48 and “ig” at 42/48. The new term “moots” reached only 25/48.

On a single optimized Mac pass over the test prefixes, p95 time for one to five letters was 76, 93, 65, 75 and 122 microseconds. The earlier build measured 60, 54, 59, 70 and 116 microseconds. These times measure suggestion generation only. They exclude loading, touch delivery, rendering and haptics.

The signed iPhone, simulator and Mac preview builds passed. The independent host exercised 24 text checks on the simulator, including accepting “know” and “coding” after one letter. With two choices, the original center tap landed on the literal side of the divider. The test now taps inside the second column and saves screenshots before selection. The physical iPhone has not been tested on this build.

## Build 39 · Fast short swipes

Balanced can recognize an intentional 40–115 ms swipe from motion at takeoff and lift. An eight-unit model scores 15 measurements at lift. Training used 37,002 eligible synthetic contacts. A strong score can recover a swipe that previously fell below the duration cutoff. A low score needs supporting evidence of a late start or abrupt finish to reject a swipe. Uncertain cases follow the previous rules. The override skips overlapping thumbs and in-word gestures. Off, Low and High are unchanged.

[Replay instructions](Human/README.md#fast-sweeps-and-slipping-taps) cover two separate synthetic generators and the public data. We compared the same input against 241c3a7, counting rejected swipes as misses. In the paired test each target and cue is fixed before synthesis. Each slip has the same endpoints and duration as a deliberate swipe. A smaller number of false swipes is better.

| Matched motion | Pairs | First correct, 38 → 39 | Slips treated as swipes, 38 → 39 | Same slips without early jitter, 38 → 39 |
| --- | ---: | ---: | ---: | ---: |
| Development, under 1.8 key units | 988 | 472 → 749 | 60 → 39 | 92 → 76 |
| New seed, under 1.8 key units | 992 | 490 → 771 | 71 → 54 | 95 → 83 |
| Development, longer | 2,212 | 1,605 → 2,007 | 1,098 → 402 | 1,052 → 727 |
| New seed, longer | 2,208 | 1,640 → 2,009 | 1,146 → 431 | 1,107 → 756 |

The long slips deliberately cover multiple keys and remain difficult, especially with no events while stationary. The motion distributions are artificial. The new seed changes the gestures but reuses the same 16 prompts. These rates cannot estimate how often a person's taps become swipes.

On the broader fast and hesitant simulation, first choices rose from 3,681 to 3,709 and 3,687 to 3,717 on the two development seeds and from 3,692 to 3,710 on a third seed, each out of 4,096. Across the three, “hi” rose from 169 to 179 of 192 and “ig” from 163 to 169 of 192. “Subagent” and “subagents” each stayed at 192 of 192. On the separate intent check, false releases dropped from 17 to 15 per 1,000.

The change on recorded gestures was smaller. Among 40–115 ms word gestures in the reused public FUTO development and test splits, first choices went from 144 to 145 of 190 and 123 to 126 of 182. All four gains were “as”. No previously correct word was lost. One of 819 single-letter prompts triggered a swipe in each build. The two additional public samples stayed at 10/31 and 18/46. A single-letter prompt does not guarantee tap intent.

Two optimized runs per build on the Mac in 38/39/39/38 order gave median motion decision times of 142 and 151 ns for Build 38 and 252 and 267 ns for 39. This covers motion tracking and activation on all 6,400 unfiltered contacts from the new paired seed. It excludes word decoding, display and haptics. The signed iPhone build, Mac preview, simulator build, regression suite and independent simulator host passed. Physical iPhone input remains untested for this build.

## Build 38 · Reading key sequences

For a swipe with turns and an uncertain first choice, Ducking now asks which sequence of keys best explains the movement. The new model learns from whole words without a timestamp for each intended key. It trained on 54,170 public and simulated gestures. A second model trained on 20,126 comparisons combines this reading with nearby words and the existing scores. Together the weights add 26,023 bytes. [Training and replay instructions](Human/README.md#reading-key-sequences)

The extension compares at most five alternatives. A gesture with few samples per letter needs stronger evidence. So does a much shorter reading of a long swipe. The sequence check skips short direct sweeps, saved spellings and familiar first choices. The previous winner remains available if the sequence check changes the first choice. The extended list still contains uncommon spellings. For example, an early version shortened “temperature” to “temperatur”. The final build keeps “temperature” first on the same swipe, though the fragment can remain in the bar.

| Public FUTO word gestures | Attempts | Build 37 first | Build 38 first | Gained | Lost | Top three, 37 → 38 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | 52,565 | 46,179 | 46,295 | 156 | 40 | 48,071 → 48,078 |
| Test | 48,401 | 42,349 | 42,487 | 179 | 41 | 44,238 → 44,249 |
| Additional sample used for the fragment check | 11,222 | 9,882 | 9,911 | 35 | 6 | 10,262 → 10,263 |
| Additional sample after that check | 11,604 | 10,072 | 10,097 | 36 | 11 | 10,489 → 10,489 |

On the last sample, two- and three-letter targets stayed at 3,921 of 4,232, four to six letters rose from 3,422 to 3,433 of 4,114 and longer words rose from 2,729 to 2,743 of 3,258. A gain is a previously wrong first choice that is now correct. A loss is the reverse. Another 64 gestures changed from one wrong answer to another. “Neutron” replaced “neuron” correctly in the earlier sample. “Football” became “focal” incorrectly in the last one.

Development and test are reused public splits. The additional samples come from different byte ranges of the public training file, outside the ranges used to fit the models. Prompts and contributors may overlap. This is prompted prose with the preceding words supplied. It cannot establish a real-world improvement for individual users. Both builds use the corrected replay tool that counts the word “learn” as a swipe when a path is present.

| Simulated gestures | Attempts | Build 37 first | Build 38 first |
| --- | ---: | ---: | ---: |
| Fast or hesitant, development | 4,096 | 3,676 | 3,681 |
| Fast or hesitant, second seed | 4,096 | 3,684 | 3,687 |
| Extended and familiar vocabulary | 3,200 | 2,982 | 2,997 |
| Specific and contemporary vocabulary | 4,750 | 4,501 | 4,508 |
| Compact words | 5,600 | 5,048 | 5,050 |
| Drift | 9,600 | 7,904 | 7,904 |
| Initialisms and controls | 8,000 | 6,062 | 6,061 |
| Two-letter arcs including activation | 1,500 | 1,464 | 1,464 |

Across both fast and hesitant seeds “subagent” and “subagents” each scored 128/128, “hi” scored 114/128 and “ig” scored 110/128 in both versions. The activation check rejected 12 of the 14 “hi” misses and five of the 18 “ig” misses. The extended test includes six changes from “watercolour” to “watercolor”, which count as gains under exact US spelling. “Crosswind” improved from 17 to 22 of 50. A personal-history regression test checks that a familiar “I pushed” can resist the new “I posted” reading.

On the first 4,000 development word gestures, three optimized runs per version in 37/38/38/37/37/38 order gave median p95 decoding times of 1.707 ms and 1.713 ms. Peak process footprint ranged from 20.67 to 20.75 MB across all six runs. The timer measures the decoder on this Mac and excludes loading, input delivery, animation and haptics. The signed iPhone, simulator and Mac preview builds passed. The independent simulator host passed its typing and editing checks. Physical iPhone responsiveness remains unverified.

## Build 37 · Near-edge taps and the following word

When an ambiguous tap makes a real word, Ducking can wait for the next word before suggesting a repair. For example, “we are dinner” can get an “ate dinner” suggestion if R landed near T. Acceptance is explicit and undoable. The extension uses the calibrated key centers and compares alternatives with a ten-unit neural model trained on 48,000 mirrored comparisons from Tatoeba CC0 English sentences. The extra context weights add 5,598 bytes. It retains tap alternatives for one word and skips touch calibration on uncertain samples.

The [paired replay](Human/README.md#near-edge-taps-and-the-following-word) chose a phrase and an adjacent valid spelling before simulating taps. A single key landed 36% to 49.5% of the way toward the other key. Each miss has a matching correctly typed control near the same boundary. We used 16 offsets for each of 36 targeted phrases and one per eligible prompt pair from FUTO. All tap locations are synthetic. Both public splits and the targeted set informed development.

| Prompt source | Misses | Intended offer before Space, 36 → 37 | Intended offer after Space, 36 → 37 | Wrong offer after Space on matching controls, 36 → 37 |
| --- | ---: | ---: | ---: | ---: |
| Targeted | 576 | 0 → 224 | 128 → 384 | 0 → 0 |
| Public development | 1,270 | 0 → 152 | 70 → 461 | 3 → 3 |
| Public test | 1,073 | 0 → 122 | 72 → 392 | 1 → 1 |

Literal output before acceptance matched Build 36 on all 5,838 rows. The four wrong offers on public misses also remained. With centered taps all measured suggestions and text matched the baseline. On 16 targeted controls the new keyboard briefly offered a change while the following word was incomplete. No such preview remained after the word was finished on those controls. These are opportunities to fix errors with a tap. They do not measure how frequently people mistype or accept a suggestion.

Tap search merges vocabulary entries by first and last letter in their original order, then stops alignment beyond the allowed one or two edits. Tests checked both limits against full optimal string alignment for 132,496 pairs over a three-letter alphabet. The optimization preserved every reported offer and text result in the near-edge replay.

On this Mac, two optimized Swift runs per build in 36/37/37/36 order gave median editor tap times of 0.148–0.152 ms → 0.045–0.046 ms and p95 of 0.781–0.797 ms → 0.086–0.087 ms on the targeted set. Peak process footprint stayed between 20.6 and 20.8 MB. This excludes UIKit rendering, haptics and physical device latency. In a separate simulator host app the keyboard left “we are dinner” in the field until the tester tapped “ate dinner” in the suggestion bar.

## Build 36 · Short sweeps and release slips

Balanced mode uses the timing of the first substantial movement, the distance traveled during the press and the approach to the last key. An eight-unit network compares 13 motion features at lift. It trained on 36,336 ambiguous contacts from 50,000 simulated examples. The keyboard keeps the coefficients locally. The new decision skips overlapping thumbs and unfinished tapped words.

The [paired check](Human/README.md#short-sweeps-and-release-slips) fixes the start, lift and press duration, then changes how the finger gets there. The last seed was run after tuning. The stationary variant reuses the positive swipes and removes initial jitter from the slips.

| Simulated input | Trials | Measure | Build 35 | Build 36 |
| --- | ---: | --- | ---: | ---: |
| Intentional we, as, ok, ik and hi | 2,000 | Correct first choice | 1,873 | 1,980 |
| Tap slipping toward the same target | 2,000 | False swipes | 705 | 67 |
| Same slip after a stationary press | 2,000 | False swipes | 651 | 89 |
| Earlier release stress test | 1,000 | False swipes | 202 | 17 |
| Smooth drift | 1,000 | False swipes | 55 | 22 |
| Overlap and midword controls | 2,000 | False swipes | 0 | 0 |
| Earlier short words | 2,000 | Correct first choice | 1,837 | 1,847 |
| Compressed turns | 1,000 | Correct first choice | 689 | 692 |

The 107 additional hits on the final paired seed included 46 “we”, 39 “as”, 12 “ok” and 10 “ik”. None of the previously correct words regressed on that seed. On the second development seed the new version lost two “ik” and one “ok”. The slip controls deliberately cross key boundaries. Their error rates cannot estimate how often accidental swipes happen in everyday use.

| Public FUTO gestures within two key units of touch-down | Trials | Correct first choice, 35 → 36 |
| --- | ---: | ---: |
| Development | 3,173 | 2,933 → 2,931 |
| Test | 2,948 | 2,742 → 2,743 |
| Regions | 727 | 658 → 659 |
| Additional sample | 1,123 | 1,066 → 1,065 |

Recorded results were essentially flat. Four “was”, one “as” and one “we” recovered. Six “as” and one “in” became taps. On 3,319 single-letter prompts both versions activated 51 times, with two gains and two losses. These prompts do not establish tap intent. Both public splits and earlier recorded samples informed development.

An optimized Mac microbenchmark on the 9,480 unfiltered synthetic check gestures took 146 ns per decision in Build 35 and 217 ns in Build 36. Each result is the median of three alternating runs, each with 15 batches of 20 passes. It covers motion tracking and activation only. The normal decoder suite still scored 1,483 of 1,500 two-letter gestures and 64 of 64 “subagent” swipes.

One iOS host test passed all 21 text checks on the 440 × 956 simulator, including a release over E after holding W and a sustained 23-point swipe across the same two keys. The signed iPhone, simulator and Mac builds passed. Physical thumb feel and hardware latency remain unverified.

## Build 35 · Initialisms in context

After “merge the”, a P → R swipe passes over O. Ducking now compares “PR” with ordinary words that fit that motion. A specific phrase and a matching stroke can put the initialism first. A broad cue like “an” can only add an alternative. The 12-unit network adds 18,208 bytes to the bundled context file. Training used 10,679 comparisons from 17,400 simulated gestures, with 3,747 positive examples.

| [Paired replay](Human/README.md#contextual-initialisms) | Trials | First, 34 → 35 | Top three, 34 → 35 |
| --- | ---: | ---: | ---: |
| Initialisms with cues, development | 2,000 | 878 → 1,609 | 929 → 1,925 |
| Initialisms with cues, second seed | 2,000 | 879 → 1,593 | 920 → 1,923 |
| Everyday completions, second seed | 2,000 | 1,916 → 1,916 | 1,984 → 1,984 |
| Similar paths, second seed | 2,000 | 1,667 → 1,666 | 1,867 → 1,867 |
| Same initialisms without cues, second seed | 2,000 | 880 → 880 | 924 → 924 |
| After four uses of a phrase, second seed | 2,000 | 1,829 → 1,829 | 1,877 → 1,877 |
| Recorded development gestures after cues | 5,947 | 5,072 → 5,072 | 5,342 → 5,342 |
| Recorded test gestures after cues | 5,517 | 4,656 → 4,656 | 4,936 → 4,935 |
| Vocabulary additions | 640 | 72 → 577 | 79 → 590 |
| Ordinary spelling controls | 640 | 490 → 543 | 537 → 602 |

The second seed changes motion across the same 40 prompts. One “us” became “UX” after “improve the”. Development controls also lost three top-three hits for similar paths. The public FUTO rows measure side effects on ordinary words. The vocabulary sample covers 16 selected phrases and helped tune the 47 dictionary additions. Neither simulation measures accuracy on a person's own acronym swipes.

Four alternating optimized Mac replays per build on the 8,000 second-seed gestures gave median p50/p95 times of 0.268/0.887 ms for Build 34 and 0.266/0.878 ms for Build 35. Median peak process footprint was 20.4 and 20.1 MB respectively. Earlier runs during simulator startup varied substantially. These are decoder timings and whole replay process footprints on this Mac. Phone latency and extension memory need separate measurement.

The signed iOS build and simulator build passed. A separate host app on the simulator checked taps, drags, uppercase “PR” insertion, “yeah ig”, “what if” and the “go too far” repair. The two-letter suite still got 1,483 of 1,500 first choices and all 1,500 in the top three.

## Build 34 · When two spellings trace the same keys

The next word can distinguish **to/too**, **feel/fell**, **meet/met**, **of/off** and **good/god**. The first choice is unchanged. A matching suggestion takes one tap to apply. The 160 earlier simulated “go too far” inputs all initially read “go to far”. Build 34 offered “too far” before and after Space in all 160. Replay accepted each one after Space and verified the resulting text. In 160 “go to work” controls, both builds got 158 right with no incorrect offers. The other two swipes produced “gl”.

| Enter the first word by swiping | Trials | Correct without accepting, both builds | Useful offers, 33 → 34 | Wrong offers, 33 → 34 |
| --- | ---: | ---: | ---: | ---: |
| Tap next word, development | 2,048 | 979 | 253 → 762 | 4 → 4 |
| Tap next word, second phrase list | 2,048 | 1,001 | 183 → 598 | 8 → 8 |
| Swipe next word, development | 2,048 | 932 | 288 → 691 | 6 → 7 |
| Swipe next word, second phrase list | 2,048 | 950 | 163 → 502 | 8 → 10 |
| Recorded development swipe, tap next | 2,060 | 1,994 | 3 → 3 | 1 → 0 |
| Recorded test swipe, tap next | 1,898 | 1,815 | 5 → 8 | 1 → 2 |
| Additional recorded swipe, tap next | 469 | 458 | 1 → 2 | 1 → 1 |

The [paired replay](Human/README.md#repeated-letters-and-the-next-word) deliberately repeats ambiguous paths and includes some artificial phrases. The conversational training examples overlap the prompts. Both phrase lists and public splits informed development. The additional recorded rows use the regions and unseen files from earlier work. Only the first swipe is recorded, and all taps are simulated. These results do not estimate the improvement on a phone.

In the recorded test sample, “she fell over” became recoverable. One correct “they moved to far” fragment got a misleading suggestion for “too far”. The paired runs also counted a correct first-word repair with an incorrect next swipe as a wrong offer. While typing the second list, 71 of 2,048 trials showed a preview on a shorter prefix, including “loud” before “loudly”. The table scores the final suggestion after Space or the second swipe. A partial preview never edits the text. In the 4,427 recorded trials there were five temporary previews, including “too hot” on the way to “to hotels”.

The offline classifier uses embeddings from both existing language networks plus continuation counts. The exported decisions add 10,279 bytes. They are consulted locally without another network pass. A word can veto a change, and an explicit tense cue two words back can preserve “did you meet”. Accepting a repeated-letter spelling does not retrain the swipe motion.

The median p95 tap time in three interleaved optimized Mac replays per build was 1.53 ms before and 1.58 ms after. Peak process footprint ranged from 20.58 to 21.00 MB before and 20.82 to 20.99 MB after. These ranges overlap. The 2,048 development cases per run include the editor and exclude rendering and haptics. Some runs overlapped simulator activity.

The simulator, signed device app and Mac preview built successfully. The separate iOS test app passed 18 tap and drag cases in one XCTest. It verified “go to far” before accepting the highlighted suggestion and “go too far” afterward. This test ran on a simulator, so physical iPhone feel remains unverified.

## Build 33 · Swipe one word, tap the next

If the phrase reads “we are dinner”, the bar can offer **ate dinner** as soon as you finish tapping “dinner”. The first word stays put until you accept. The on-device model compares nearby readings of the gesture with and without the tapped word. When that comparison is unavailable, a word pair needs additional support from the left or a strong match at the start of a sentence.

| Swipe + tapped continuation | Trials | Correct without a tap on the bar, both builds | Correct offers after Space, build 33 | Wrong offers after Space |
| --- | ---: | ---: | ---: | ---: |
| Are / ate, development | 960 | 478 | 434 | 0 |
| Are / ate, new gestures | 960 | 468 | 437 | 0 |
| Everyday controls, development | 3,200 | 2,819 | 27 | 0 |
| Everyday controls, new gestures | 3,200 | 2,839 | 29 | 0 |
| Recorded gestures, development | 7,226 | 6,484 | 7 | 0 |
| Recorded gestures, test | 6,646 | 5,925 | 6 | 3 |

Build 32 offered zero matching repairs on these inputs. The [mixed replay](Human/README.md#swipe-followed-by-taps) accepted every correct offer after Space and verified the resulting text and Undo availability. Rejected swipes count as misses. With the new gestures, all 437 targeted repairs changed a swipe to “ate”. The same phrase prompts were used for both sets, so the result is specific to this ambiguity.

The recorded rows pair public FUTO gestures with simulated exact taps inferred from adjacent prompts. These gestures have been used for earlier development. Two incorrect suggestions in the test sample challenged correct input (“if” to “of” and “enters” to “entered”). One other suggested the wrong repair. Before Space, one temporary preview appeared while typing a longer word in the development sample. None appeared on incomplete words in the test sample. No trial changed the first word automatically. A user study would be needed to measure real correction effort.

## Build 32 · Short swipes near adjacent keys

On the decoder-only two-letter arc test, first choices rose from 1,432 to 1,483 of 1,500. “Am” improved from 26 to 50 of 50, “if” from 37 to 50 and “yo” from 40 to 50. “Ig” stayed at 50. These are controlled motions with a slight bow and both endpoints within half a key. Recorded swipes and drifted simulations showed smaller gains.

| First choices, including activation | Build 31 | Build 32 | Gained | Lost |
| --- | ---: | ---: | ---: | ---: |
| Shifted arcs, 1,500 | 1,421 | 1,473 | 52 | 0 |
| Drift with intended prefix, 3,000 | 2,729 | 2,739 | 11 | 1 |
| Same gestures with reversed prefixes, 3,000 | 2,127 | 2,130 | 15 | 12 |
| Earlier neighboring-word check with timestamps, 4,200 | 3,299 | 3,311 | 18 | 6 |
| Public development, 52,565 | 46,182 | 46,182 | 0 | 0 |
| Public test, 48,401 | 42,347 | 42,350 | 4 | 1 |
| Additional recorded sample, 12,628 | 10,888 | 10,888 | 1 | 1 |
| Additional recorded sample, 11,895 | 10,425 | 10,425 | 2 | 2 |

On the [FUTO test set](https://huggingface.co/datasets/futo-org/swipe.futo.org), three “to” swipes recovered from “go”. One “in” recovered from “on” and another changed to “on” incorrectly. Top-three hits rose from 44,239 to 44,240. The recorded samples and the simulated checks were reused during development. The final adjustment tightened the start radius and increased resistance to overriding a strong phrase after reviewing errors on these sets.

The [two-key replay](Human/README.md#two-key-context-and-motion) deliberately makes neighboring words compete. Common phrases can still overpower the gesture, especially in the reversed controls. On the earlier check with 800 attempts per word, “ig” rose from 526 to 529 and “if” stayed at 595. Those totals include deliberately mismatched prefixes. The normal phrase set scored 141 of 200 for “ig” in both builds.

The new 16-unit network adds 24,871 bytes. The decoder reuses a computation of the preceding words across ranking stages. Across three alternating optimized Mac runs per version, median p95 decoder time was 0.388 ms before and 0.386 ms after on the 3,000 normal phrase attempts. On the first 4,000 public development word gestures it was 1.717 ms before and 1.697 ms after. Both ranges overlap. These measurements use the cold-profile option of the preference replay and exclude loading, display and haptics.

The signed iPhone release, simulator and Mac preview built successfully. The independent iOS host passed all 17 checks in one XCTest, including off-center “am”, “an”, “if”, “ig” and “yo” plus the same boundary stroke after “yeah” and “what”. The original test aimed “am” at x=316, inside N. The corrected check uses x=336 on M and keeps x=316 as an “an” check. Physical thumb feel remains unverified.

## Build 31 · Learning a phrase without making it compulsory

Build 31 got 8,812 of 10,240 first choices correct on a fresh set of simulated motions, up from 8,788. It recovered 27 intended words and lost three. Two swipes for “the site” became “the side” and one “yeah if” became “yeah ig”. The top three included the target 9,852 times, up from 9,849.

| Correct first choices | Build 30 | Build 31 |
| --- | ---: | ---: |
| Both words familiar, usual ending (3,072) | 2,857 | 2,868 |
| Both words familiar, changed ending (3,072) | 2,346 | 2,346 |
| One ending familiar, usual ending (2,048) | 1,867 | 1,883 |
| One ending familiar, changed ending (2,048) | 1,718 | 1,715 |

The [replay](Human/README.md#personalized-swipe-replay) teaches each phrase five times through local frequency counts. In the first two groups, each path runs under two different cues. Some deliberately mismatched endings sound unnatural. In the last two groups, the cue stays the same and only one ending has a history. The final seed offset was 5,142,000. These are fresh motions for the same phrases used during development. They measure sensitivity to habits, not real-world typing accuracy.

An earlier version gained 101 familiar endings but lost 179 correct changes of intent on the first 6,144 development cases. The final version gained nine and lost none on those cases. It requires support from the motion, protects familiar first choices and limits how much repetition can influence the result.

The new selector adds about 13 KB to the existing model. The in-memory index skips groups of words with unrelated start and end keys after loading the local profile. Across three interleaved optimized Mac runs on the 6,144 fresh paired cases, median p95 decoding time fell from 1.406 ms to 1.071 ms. These times exclude startup, touch handling and rendering.

The signed iOS release, simulator and Mac preview built successfully. Practice reopened on a configured local iPhone through shutdown and an in-place update. A separate fresh Revyl simulator also passed automatic keyboard setup with the configured cloud build. Physical typing and haptics were not tested in this run.

## Build 30 · More specific words on longer swipes

On the reused [FUTO public test split](https://huggingface.co/datasets/futo-org/swipe.futo.org), first-choice accuracy rose from 87.06% to 87.49%. Of 311 changed answers, 212 became correct, two became wrong and 97 remained wrong. Words of seven or more characters accounted for 196 of the 210 net gains. Across all four public samples below, every first choice for a two- or three-letter prompt stayed the same.

| Correct first choices | Build 29 | Build 30 | Recovered | Lost |
| --- | ---: | ---: | ---: | ---: |
| Public development, 52,565 | 45,914 | 46,182 | 270 | 2 |
| Public test, 48,401 | 42,137 | 42,347 | 212 | 2 |
| Previous additional sample, 12,628 | 10,828 | 10,888 | 60 | 0 |
| New additional sample, 11,895 | 10,380 | 10,425 | 45 | 0 |
| Generated longer terms, 1,600 | 1,020 | 1,427 | 407 | 0 |
| Generated everyday controls, 1,600 | 1,555 | 1,555 | 0 | 0 |

The public test split had 44,239 correct top-three results, up from 43,997. The two regressions were “wentworth” → “arbeitet” and “transplanted” → “transplanters”. The development sample lost “presenters” to “passkeys” and “departing” to “deepfaking”. Early versions also displaced “some” and “socially”. Both now have regression tests. New sensitive forms require a precise trace. This guard only applies to the supplemental vocabulary and covers a limited set of words.

The two additional samples use separate byte ranges of the training file outside the calibration data. The new ranges were opened after fitting the model and before the last ranking adjustments. Prompts or writers may overlap. These comparisons count rejected gestures as misses. They use supplied prefixes and omit one-letter prompts.

### Where the improvement came from

The keyboard adds 56 terms to the main dictionary. A separate index of 155,455 words only participates in longer, distinctive swipes. An on-device network compares at most four of those words with the original answer. [Training, data sources and replay commands](Human/README.md#extended-vocabulary-for-long-swipes)

| First choices | Build 29 | New terms alone | Full Build 30 |
| --- | ---: | ---: | ---: |
| Generated longer terms, 1,600 | 1,020 | 1,269 | 1,427 |
| New public sample, 11,895 | 10,380 | 10,380 | 10,425 |

The middle column uses the same executable and text files with the new binary index omitted. This isolates the index and its selector together. Five of the generated targets were added to the main vocabulary after reviewing misses. The 32 longer prompts deliberately stress gaps in vocabulary. They include “paperclip” (49/50 in Build 30), “turbocharger” (32/50) and “grandfathered” (9/50). The remaining 32 prompts cover familiar words, including “hi”, “ig” and “subagent”. The separate 6,400 paired gestures, 9,600 drifted swipes, 5,600 compact swipes and 4,750 specificity checks all retained their prior first-choice totals.

Across three interleaved optimized runs per version on the first 8,000 development gestures, median p95 Mac decode time was 1.684 ms for Build 29 and 1.669 ms for Build 30. The observed ranges overlap. Median peak process footprint rose from 18.33 to 19.61 MiB. The binary index adds 2,489,992 bytes to the keyboard bundle. Timing excludes touch delivery and drawing.

The signed iOS device build and simulator build passed. The real extension appeared in Practice. The 12 input checks in a separate simulator app ran before the final “some” adjustment. The Swift regression suite includes that adjustment. The curved gesture measurements are offline replays. Physical iPhone performance remains unverified.

## Build 29 · When “to” is really “typo”

Ducking now recognizes more everyday digital terms and objects in common-word mode. A separate on-device selector compares nearby words with the same first key using motion, word frequency and the previous two words. A regression test feeds the exact same stroke to the keyboard after different prefixes. It produces “to” by default, “made a typo” and “I want to”. [Training and reproduction](Human/README.md#short-words-and-their-longer-neighbors)

The focused check used 32 pairs, with 50 simulated attempts for each phrase. Each motion ran with and without the prefix. The table shows first-choice counts with the prefix. These are intentionally challenging pairs, so this gain should not be extrapolated to everyday usage.

| Correct first choices | Build 28 | Expanded vocabulary alone | Build 29 |
| --- | ---: | ---: | ---: |
| typo, 150 | 0 | 53 | 140 |
| to, 100 | 100 | 100 | 100 |
| fork, 150 | 31 | 113 | 120 |
| form, 150 | 136 | 135 | 135 |
| All 3,200 | 2,465 | 2,755 | 2,859 |

Without the prefix the same 3,200 gestures improved from 2,321 to 2,716. Among the 1,600 context-bearing control words on the other side of the pairs, 1,454 were right, down from 1,459. The separate 5,600 compact-word checks improved from 4,575 to 5,043. Complete phrases in the longer replay rose from 2,120 to 2,121 of 2,304.

The [FUTO](https://huggingface.co/datasets/futo-org/swipe.futo.org) development split rose from 45,904 to 45,914 of 52,565. The reused test split went from 42,131 to 42,137 of 48,401, with 12 gains and six losses. A separate sample from two unused 32 MiB training ranges went from 10,830 to 10,828 of 12,628. There were no gains in this sample, with one “mall” becoming “mask” and one “field” becoming “forks”. Prompts and writers may overlap across ranges. Rejections count as misses.

Across three interleaved optimized runs per build on the first 8,000 public development swipes, median p95 Mac decode time was 1.665 ms for Build 28 and 1.678 ms for Build 29. Median peak process footprint was 18.56 and 18.34 MiB respectively. The model resource grew by 22,631 bytes. These figures exclude iOS touch delivery and drawing.

Both iOS release builds passed and the device signature was verified. A separate app on the configured simulator passed all twelve input checks, including straight “to” and “want to” swipes. The curved motions above are offline replays. Physical iPhone behavior remains unverified.

## Build 28 · Recovering compact words

A four-letter word could be in Ducking’s dictionary and still have no chance of winning a swipe. A new selector considers one more candidate when the trace has enough detail. It requires stronger evidence when the existing answer is frequent or only the last letter changes. The previous answer remains available if the new candidate wins. See [training and replay instructions](Human/README.md#compact-word-recovery).

| First choice correct | Build 27 | Build 28 |
| --- | ---: | ---: |
| Public development, 52,565 | 45,683 | 45,904 |
| Public test, 48,401 | 41,957 | 42,131 |
| Additional public sample, 12,215 | 10,605 | 10,650 |
| Generated compact words, 1,600 | 441 | 860 |
| Everyday controls, 1,600 | 1,492 | 1,490 |
| Short messages, 1,200 | 1,052 | 1,052 |
| Long words, 1,200 | 1,173 | 1,173 |

On the reused [FUTO](https://huggingface.co/datasets/futo-org/swipe.futo.org) test split, first choices improved from 86.69% to 87.05% with 187 gains and 13 losses. Top-three hits rose from 43,735 to 43,996. Four-letter accuracy rose from 83.69% to 86.02% across 6,794 swipes. Two- and three-letter targets lost two correct answers out of 17,401. The correct count for seven or more letters held at 11,177 of 13,674. Rejected swipes count as misses.

We streamed two additional, previously unopened 32 MiB regions from the public training file after freezing both decoders. The model corrected 47 errors and made two new ones, “type” to “tore” and “trout” to “trot”. Top-three hits increased from 11,029 to 11,098. Both decoders treated three of the 318 single-letter entries as swipes. The ranges exclude the training samples used here, though writers and prompts can repeat.

The 5,600 generated motions cover 112 fixed prompts. The sample deliberately emphasizes words near frequency cutoffs. Across all four groups, there were 421 gains and four losses. Top-three hits rose from 4,389 to 4,956. Of 50 attempts each, “memo” went from zero to 37, “quiz” from zero to 33, “rank” from zero to 26 and “subagent” stayed at 50. There is still a wide spread. “Fork” scored two and “typo” scored zero. Two “tank” swipes became “yank”, one “link” became “limo” and one “sink” became “sunk”.

The separate 9,600-motion drift check lost one first choice, “June” to “huns”. The 8,400 paired swipes also lost one, “lock” to “logo”. First-choice counts held across the 4,000 context motions and 4,750 vocabulary motions. The longer phrase replay held at 2,120 complete phrases of 2,304. In regression tests, a personal correction changed an off-center “rank” back to “tank” on the next attempt.

Median p95 decoder time across three optimized Mac runs per version rose from 1.61 to 1.66 ms for the first 8,000 development swipes. Median peak replay process footprint measured 19.16 MiB and 18.58 MiB, respectively. The model file grew by 12,251 bytes. This measures decoding without iOS event delivery or rendering.

The signed iPhone build and simulator build passed, and both extension bundles contained the new model. A second app on a configured simulator passed all ten input checks including “hi”, “yeah ig” and “what if”. The curved swipe measurements come from offline replay. Speed and haptics on a physical iPhone remain unverified.

## Build 27 · Short swipes that miss the last key

A second reading of the entire gesture can now recover a word missed by the endpoint search. A small selection model compares the two readings using path fit, language context and evidence for shorthand. For example, an off-center swipe can put “the” first while keeping “tmr” selectable. The classifier gets no vote on exact paths. [Training and reproduction](Human/README.md#short-swipe-recognition)

| Correct first choices | Build 26 | Build 27 |
| --- | ---: | ---: |
| Public development, 52,565 | 45,231 | 45,683 |
| Public test, 48,401 | 41,528 | 41,957 |
| Additional public sample, 17,976 | 15,669 | 15,799 |
| Generated motions, 4,800 | 4,117 | 4,188 |
| Same prompts with extra drift, 4,800 | 3,550 | 3,709 |
| Confusable pairs, 8,400 | 7,184 | 7,356 |
| Context check without cues, 2,000 | 1,687 | 1,730 |
| Same paths with cues, 2,000 | 1,860 | 1,888 |
| Vocabulary check, 4,750 | 4,497 | 4,501 |

On the reused [FUTO](https://huggingface.co/datasets/futo-org/swipe.futo.org) test split, first choices improved from 85.80% to 86.69%. There were 452 gains and 23 losses. Top-three hits rose from 43,367 to 43,735. Rejections count as misses. We checked three more unused ranges of the training file after freezing both decoders. These ranges may share writers or prompts with the training data. Of 17,976 multi-letter swipes, 141 improved and 11 regressed. Two- and three-letter targets rose from 6,071 to 6,176 of 6,480. Targets with four to six letters rose from 5,353 to 5,378 of 6,406. Longer targets held at 4,245 of 5,090. Both builds accepted the same 10 of 454 single-letter inputs as swipes.

The generated motions use 96 prompts chosen in advance. Across both drift conditions, shorthand and casual messages improved from 2,422 to 2,516 of 3,200. “Tmr” rose from 165 to 175 of 200. “Anna” fell from 172 to 170 of 200. “Hi” held at 91 of 100 and “subagent” at 95 of 100. Top-three hits overall rose from 8,727 to 8,834 of 9,600. The separate conversation challenge lost two first choices, dropping from 591 to 589 of 600, with 599 top-three hits in both builds. Complete phrases across the three longer replays improved from 2,116 to 2,120 of 2,304.

For 8,000 public development swipes on the Mac, median p95 decoder time across three alternating optimized runs per version was 1.64 ms for Build 26 and 1.62 ms for Build 27. The difference is within run-to-run variation. Median peak process footprint rose from 18.14 to 19.16 MiB. The resource grew by 189,477 bytes. These measurements exclude iOS touch delivery and drawing.

The signed iPhone and simulator builds passed. On a clone of the configured iPhone simulator, a separate host app passed all ten input checks including “hi”, “yeah ig” and “what if” without opening Settings. These checks cover real extension input. Curved path accuracy above comes from offline replay. Physical iPhone performance remains unmeasured.

## Build 26 · Passing a key or aiming for it

Ducking now uses the spacing of touch samples to distinguish passing a letter from intentionally visiting it. For example, a swipe from I to S crosses near T. Slowing down there gives “its” a better chance. A regression test uses identical endpoints and the same two line segments with different sample spacing. The output changes from “is” to “its”. See [training and replay instructions](Human/README.md#interior-key-visits).

| First choice correct | Build 25 | Build 26 |
| --- | ---: | ---: |
| Public development, 52,565 | 45,180 | 45,231 |
| Public test, 48,401 | 41,484 | 41,528 |
| Generated pairs, development, 8,400 | 6,641 | 7,243 |
| Generated pairs, check, 8,400 | 6,615 | 7,184 |
| Generated context check without cues, 2,000 | 1,274 | 1,687 |
| Identical gestures with cues, 2,000 | 1,714 | 1,860 |
| Build 25 vocabulary check, 4,750 | 4,469 | 4,497 |

Public test accuracy rose from 85.71% to 85.80%, with 61 gains and 17 losses. “Its” improved from 83 to 121 of 156. “Were” improved from 194 to 204 of 226. Some pairs remain ambiguous. “Three” rose from 29 to 30 of 55 while “the” fell from 3,772 to 3,769 of 3,879. Rejections count as misses. These public recordings come from [FUTO](https://huggingface.co/datasets/futo-org/swipe.futo.org). The aggregate errors of the preceding build informed the choice of problems to work on, so this is a regression comparison on a reused dataset.

The generated check deliberately overrepresents confusing pairs and uses fresh motion seeds. Of 100 attempts per phrase, “all three” rose from 3 to 37 and “all the” stayed at 100. In the separate context check “there are three” rose from 87 to 93, “one two three” from 68 to 85, and “one of its” from 37 to 73. “Where is” held at 99. These motions do not represent the frequency of these phrases in everyday use.

The broader replay rose from 6,874 to 6,881 of 7,072 first choices and from 2,109 to 2,116 of 2,304 whole phrases. Two fewer words appeared among the top three choices (7,014 vs 7,016). The short challenge stayed at 712 of 720 and “subagent” stayed at 50 of 50 in the vocabulary check.

I ran the same timing harness as Build 25 on the first 8,000 public development rows, with three interleaved runs per build. The median p95 decoder time on this Mac moved from 1.59 to 1.60 ms. Median peak process footprint was 18.44 MiB before and 18.14 MiB after. These small differences can reflect normal run-to-run variation. Physical iPhone latency and haptics remain unmeasured.

The signed iPhone build, simulator release and Mac preview built successfully. An independent iOS app passed all ten checks, including “yeah ig” and “what if”. On a fresh Revyl iPhone in dark mode, the launcher enabled the extension and selected it in Practice. Two straight drags produced “Hi is”. After selecting “its”, clearing the field and repeating the two drags, the result was “Hi its”. Tapping “where ” and replaying the second drag produced “Where is”. This checks correction recall in context. The cloud drags were straight lines. The tests of curved paths and variable speed used the replay harness.

## Build 25 · Longer swipes and recent words

The new timing model looks at where touch samples bunch up along a stroke. It compares two levels of corner rounding with a flexible speed and only runs for close calls with a plausible longer word. The [replay instructions](Human/README.md#timing-and-specific-vocabulary) include a build with the new vocabulary and phrase cues but no timing model. All columns use the same Balanced gesture thresholds.

| First choice correct | Build 24 | Vocabulary and phrases only | Build 25 |
| --- | ---: | ---: | ---: |
| FUTO public development, 52,565 | 44,987 | 44,987 | 45,180 |
| FUTO public test, 48,401 | 41,295 | 41,291 | 41,484 |
| Generated development, 4,750 | 3,346 | 4,402 | 4,459 |
| Generated check, 4,750 | 3,346 | 4,405 | 4,469 |
| ↳ Similar paths, 1,600 | 1,342 | 1,342 | 1,378 |
| ↳ Current vocabulary, 1,550 | 434 | 1,493 | 1,506 |
| ↳ Specific vocabulary, 1,600 | 1,570 | 1,570 | 1,585 |

The public test improved from 85.32% to 85.71%. Compared with vocabulary alone, the timing pass fixed 314 first choices and broke 121. Rejected swipes count as misses. On the generated check, most of the gains came from making words available. The 95 prompts were selected to probe these changes and each gets 50 attempts per split. Both splits use the same prompts with different seeds. These percentages do not estimate everyday accuracy.

“Subagent” was correct on all 50 check attempts in both builds. “All three” still came out as “all the” 48 times. In a separate simulation with the prefix “all” and 500 attempts each for “the” and “three”, Build 25 got “the” first every time. It got “three” first 17 times and in the first three choices 498 times. To reproduce, use `contrast.swipe` with seeds 45560000 through 45560499 for “the” and 45561000 through 45561499 for “three” and run Human/Replay.swift with the prefix.

The broader replay improved from 6,842 to 6,874 correct words out of 7,072 and from 2,079 to 2,109 complete phrases out of 2,304. The short challenge stayed at 712 of 720. The movement check stayed at 1,788 of 2,000 short swipes and 652 of 1,000 compact turns.

Three interleaved runs per build on this Mac used the first 4,000 public development rows in Human/Replay.swift with diagnostic output for “the” and “three” outside the timed section. The median of the three p95 decoder times went from 1.58 to 1.60 ms. Median peak process footprint from `/usr/bin/time -l` went from 18.25 to 18.39 MiB. The signed iPhone release built, and an independent app on a cloned iOS simulator passed all ten input checks, including “yeah ig” and “what if”. These measurements do not cover physical iPhone touch sampling, haptics or end-to-end keyboard latency.

## Build 24 · Learning where you turn

Selecting a two-word swipe repair now teaches the earlier gesture with its original prefix. Undo withdraws the observation. For competing words with matching endpoints, the keyboard measures the part of a rounded path that distinguishes the two spellings. It requires at least two corrections and three confirmations with separated averages before widening the match beyond earlier gesture examples.

### Does it work through the typing code?

The [phrase replay](Human/README.md#learning-from-two-word-repairs-and-contrasting-swipes) taps a prefix, swipes two generated words, then accepts up to three matching meal repairs for each of “we”, “they” and “you”. It follows those attempts with 16 contrasting phrases per prefix. New motions test both readings. Each number below counts **both** words correct on first entry. No subsequent repair contributes to these numbers.

| Generated phrases after feedback | Build 23 | Build 24 |
| --- | ---: | ---: |
| Check, 180 meal phrases | 1 | 125 |
| Check, 180 “are” phrases | 168 | 168 |
| Development, 180 meal phrases | 7 | 100 |
| Development, 180 “are” phrases | 157 | 150 |

On check, “we ate dinner” went from 0 to 48 of 60. The other 60 “we ate dinner” gestures in development stayed at 3 correct. The training examples can be too close to distinguish. The development controls also lost seven correct phrases. These are deliberately difficult repeated prompts with synthetic movement, not a forecast for new users. First-use recognition still needs work.

### Other words and false matches

A separate check uses 38 pairs with identical prefixes. Each case gets up to three direct corrections and up to 16 confirmations before freezing the model. Build 23 ignores confirmations. On 2,280 future target gestures, first choices rose from 1,963 to 2,047. On 2,280 gestures for competing words, 1,646 became 1,647. Most of the benefit came from “are” and “ate”. Among the other 32 cases, targets fell from 1,762 to 1,755 and competing words improved from 1,463 to 1,467. With corrections alone and no confirmations, Build 24 got 1,956 targets and 1,650 competing words.

In an interference check, after training on generated “we ate” corrections, the first 16 public “are” gestures were available for confirmation. The remaining 373 used the same supplied “we” prefix. Build 24 retained all 361 correct unassisted guesses, compared with 345 for Build 23. Without the confirmation phase both versions lost 19 previously correct readings across 389 gestures. These strokes come from multiple people. The public inputs measure interference rather than single-user learning.

The broad replay stayed at 6,842 of 7,072 words and 2,079 of 2,304 phrases. Three interleaved runs per build of the full check sequence (468 training and evaluation phrases) on the Mac took median user CPU time from 2.35 to 2.51 seconds. Peak process footprint ranged from 21.6–22.7 MB before and 19.4–20.8 MB after. This includes launch, model loading, input processing and generated taps. It excludes persistent writes and UI rendering. Some runs overlapped other build activity. The regression suite, release builds for device and simulator, preview verification and ten independent-app checks passed. The learning tests run through the typing code and engine. Physical phone latency and real thumb adaptation remain unverified.

## Build 23 · Context before and after a swipe

Ducking now uses the previous word and the reach of the turn for ambiguous “are” and “ate” gestures. A small on-device network can also rescore the previous swipe after seeing the next one. It compares the evidence with and without that next word. A suggested two-word edit requires a tap, supports Undo and expires if the text changes.

| Fixed generated motions | Build 22 | Build 23 |
| --- | ---: | ---: |
| “are” correct at first lift, 600 | 575 | 575 |
| “ate” correct at first lift, 600 | 125 | 377 |
| Both words correct without editing, 1,600 targeted phrases | 842 | 907 |
| Additional targeted phrases recoverable by tapping the suggestion | 2 | 508 |
| Other edit offers on those phrases | 12 | 3 |
| Both words correct without editing, 3,200 mixed phrases | 2,774 | 2,774 |
| Additional mixed phrases recoverable by tapping the suggestion | 1 | 99 |
| Other edit offers on those mixed phrases | 62 | 3 |

The mixed set includes some of the same expressions as the targeted set. These are [development checks](Human/README.md#context-on-either-side-of-a-swipe) with generated thumb drift and clipped turns. We used them to adjust thresholds and some phrases also occur in model training. Recovery counts assume the user picks the correct offer. For “we ate dinner”, only 3 of 100 trials were correct without editing. Another 83 had a matching suggestion. Ambiguous subjects remain difficult.

A more aggressive rule lost 79 correct “are” results on the public development set. Keeping the common reading when the preceding word is ambiguous recovered all 79. Against Build 22, the final public replay gained one correct result on development (44,987 of 52,565) and one on test (41,295 of 48,401), with no new losses. These are reused regression sets. The general generated phrase replay stayed at 6,842 of 7,072 words and 2,079 of 2,304 phrases.

The resource grew by 109,982 bytes. Two optimized Mac runs per version of the 1,600-phrase replay took 1.78–2.07 seconds before and 1.75–1.84 seconds after. Peak process footprint rose from about 18.2 to 19.0 MB. These timings include startup and file parsing. They do not measure device latency. The regression suite, signed device build, simulator build and Mac preview verification passed. A clone of the configured simulator retained keyboard selection and all ten independent app checks passed. Multi-turn gestures were tested in the engine and typing layer. Physical thumb motion and haptics still need device testing.

## Build 22 · Short turns and reversals

A gesture can finish near its starting point after visiting several keys. Balanced sensitivity checks for a sustained corner and for short out-and-back paths such as “pop” and “lol”. Low, High and Off are unchanged in this build. The vocabulary adds 20 common three-letter words overlooked by the frequency cutoff, including “oil”, “fed” and “web”. A more unusual short word can enter the shortlist with a strong conversational cue and close endpoints. For example, “mountain” can bring in “dew”. The previous words can also distinguish “please feed” from “already fed” along the same key path.

### What changed the result

The middle column pairs the new gesture detector with Build 21’s predictor. The right column adds the vocabulary and context changes. Each column uses identical gestures. The new challenges deliberately cover the changes, so their gains do not estimate overall accuracy. [Replay instructions](Human/README.md#tap-and-swipe-intent)

| Correct first choices on generated check gestures | Build 21 | Motion only | Build 22 |
| --- | ---: | ---: | ---: |
| Compact turns and reversals, 1,000 | 471 | 541 | 652 |
| Short words with supplied prefix, 480 | 209 | 209 | 384 |
| Earlier short words, 2,000 | 1,788 | 1,788 | 1,788 |

On the compact set “pop” rose from 14 to 58 of 100 and “oil” from 0 to 81. Standalone “dew” still missed all 100 attempts. Supplying “mountain” or “morning” got 35 of 80 correct. None of the six negative control groups increased on check. One extra rocking motion was accepted in development. The broad multiword replay got 6,842 of 7,072 words right and 2,079 of 2,304 phrases, down five of each from Build 20. Short “we” gestures are still sometimes rejected. “Subagent” remained at 64 of 64, “hi” at 50 of 50 and the separate two-letter benchmark at 1,488 of 1,500.

### Public input and integration

With the iOS movement filter and elapsed times, development rose from 44,956 to 44,986 of 52,565. The public test replay went from 41,249 to 41,294 of 48,401. There were 54 gains and nine losses, including six “are” swipes that became “ate”. All four “was” gestures lost in Build 21 recovered. We inspected the earlier failures before adding the corner check, so this comparison is a regression check on a reused test set. Rejections fell from 123 to 116. Single-letter prompts treated as swipes stayed at 17 of 1,199.

The regression suite, signed device and simulator builds, Mac preview verification and all ten independent app text checks passed. The independent app tests cover straight drags and taps. The new multi-leg paths were verified by replay and unit tests. No physical phone was attached.

## Build 21 · Taps and short swipes

Balanced now uses the time between the first substantial move and lift, the size of the last jump, and ordered movement through the stroke. Short slides during thumb overlap stay taps. Partial strokes can qualify if they point toward a familiar pair such as W → E or O → K. The timing and overlap guards also apply to Low. High and Off retain the previous behavior. [Reproduction and independent app test](Human/README.md#tap-and-swipe-intent)

### Synthetic checks

We fixed the recognition rules using development gestures and compared both versions on separate random seeds. The same word or tap intent and movement go to each version. A false activation counts any gesture classified as a swipe on a tap trial, regardless of which word it might produce.

| Separate check | Build 20 | Build 21 |
| --- | ---: | ---: |
| Short swipes accepted, 2,000 | 1,930 | 1,957 |
| Correct first choice, 2,000 | 1,761 (88.05%) | 1,788 (89.40%) |
| False activations during a three-sample slip, 1,000 | 407 | 0 |
| False activations during an 8–60 ms release, 1,000 | 393 | 202 |
| False activations during smooth drift, 1,000 | 59 | 55 |
| False activations during overlapping taps, 1,000 | 190 | 0 |
| False activations during rocking or midword taps, 2,000 | 0 | 0 |

The gains on short words came from “we”, “as”, “ok” and “ik”. The controls deliberately exaggerate movement. They cannot estimate a real user’s accidental swipe rate. Overlap here is a flag provided to the recognizer, without simulating iOS delivering two touch streams. The two-thumb ordering and timing checks also passed in the regression suite.

### Recorded gestures

This replay applies the keyboard’s one-point movement filter and retains relative sample times. Compare these results only within the table. Build 20’s earlier results used unfiltered coordinates. In the public test split six additional intended swipes became correct, while four previously correct “was” gestures became taps. The one-letter prompts are mostly stationary. They provide limited information about messy typing.

| Public FUTO replay | Build 20 | Build 21 |
| --- | ---: | ---: |
| Correct first choice, development, 52,565 | 44,951 | 44,956 |
| Correct first choice, test, 48,401 | 41,247 | 41,249 |
| Test swipes rejected | 125 | 123 |
| Test “a” and “I” prompts treated as swipes, 1,199 | 18 | 17 |

### Independent iOS app and cost

The iPhone and simulator Release builds and Mac regression suite passed. The first host check expected a keyboard accessibility element that the extension did not expose. The host now waits for iOS’s keyboard notification. All ten text checks passed on a dedicated 440 × 956 point simulator. A W tap, small slide and rapid release over E each produced “w”. A deliberate drag to the same endpoint and a shorter 29-point sweep both gave “we”. The remaining results were “as”, “ok”, “hi”, “yeah ig” and “what if”. This was simulated input in a separate app, without an attached phone.

An optimized Mac microbenchmark measured approximately 44 ns per old decision and 79 ns including the new motion tracker. It replayed the 8,000 synthetic check paths without sample filtering, using the median of three runs of 15 batches of 20 passes. This excludes iOS event handling, rendering, haptics and word prediction.

## Build 20 · Short swipes near a key boundary

A 336-coefficient on-device network checks close readings of nearly straight swipes. It estimates whether the endpoints shifted together or the finger coasted along the path. A separate rule helps a familiar abbreviation at a boundary between adjacent letters, unless the previous word strongly suggests the existing choice. The keyboard still applies personal corrections last. [Reproduce the tests and training](Human/README.md#two-letter-swipes).

### Matched gestures

We picked each target before generating the gesture and applied the same noise to both members of each pair. Each row tests both words after each prefix, including deliberately unlikely combinations. The check set uses different seeds and nonempty prefixes from development. We froze the decoder before comparing check results.

| First choice | Build 19 | Build 20 |
| --- | ---: | ---: |
| Development, 4,200 | 3,133 | 3,244 |
| Check, 4,200 | 3,093 (73.64%) | 3,202 (76.24%) |
| Check with the same six learned phrases, 4,200 | 3,131 | 3,217 |
| “ig”, 800 | 485 | 524 |
| “if”, 800 | 551 | 581 |
| “ik”, 300 | 175 | 200 |
| “ok”, 300 | 217 | 218 |
| “hi”, 300 | 290 | 291 |
| “idk”, 200 | 194 | 194 |

Without history, 140 check gestures improved and 31 regressed. Top-three coverage rose from 3,878 to 3,892. Ducking picked “if” for “ig” 174 times, down from 192. The reverse mistake rose from 60 to 65. All 80 rejected swipes were for “ik” or “ok”. Both versions used the same Balanced threshold.

### Broader checks

On recorded FUTO gestures the gain was small. First choices rose from 44,980 to 44,990 of 52,565 on development and from 41,255 to 41,263 of 48,401 on the public test split. All eight net gains on test were on two- or three-letter targets (16,036 of 17,401). Top-three coverage stayed at 43,288 and 125 gestures were rejected. This is prompted prose with no personal history. The split has been used in earlier release comparisons.

On the separate generated two-letter benchmark, first choices rose from 1,472 to 1,488 of 1,500. Text messages rose from 1,047 to 1,053 of 1,200, close alternatives from 1,058 to 1,061 of 1,200, and contrast pairs from 1,387 to 1,391 of 1,600. Repeated-letter contexts stayed at 1,487 of 1,600 and specialist terms at 777 of 800. Phrase replay lost one correct word without history and gained one with history, keeping 6,847 of 7,072 words and 2,084 of 2,304 entire phrases. All 64 “subagent” and 50 short “hi” attempts passed.

### Performance and iOS

Across three interleaved runs of each optimized decoder on the same 4,000 development gestures, median p95 time on the Mac moved from 1.73 to 1.77 ms. Median peak process footprint was 18.38 MB before and 18.28 MB after. Retired instructions changed by less than 0.1%. These figures exclude rendering and haptics. Timings from a separate benchmark during simultaneous Xcode builds were much higher.

The iPhone and simulator Release builds passed. On a separate 440 × 956 point simulator, XCUITest typed each prefix, then dragged from (328, 684) to (198, 740) at 540 points per second. The results were “yeah ig”, “what if” and “even if”. Moving the end to 176 or 220 produced “yeah if” and “what ig”, respectively. At 193 the first reading was “yeah if”. After selecting “ig” and restarting the app, the same drag gave “yeah ig” and “what if”. The initial test harness lacked a coordinate for V and crashed. The corrected run passed all nine assertions. No physical iPhone was involved.

## Build 19 · Short swipes and repeated letters

An additional on-device neural scorer compares how the finger arrives at and leaves the endpoints of up to four plausible swipes. It can promote a different winner while leaving weaker suggestions alone. In early tests, penalizing every lower choice knocked “ig” out of the suggestion bar. A separate set of grammar rules handles spellings that trace the same keys, such as “will they meet” and “have they met”. The model has 20 hidden units and 1,320 coefficients. [Training and evaluation instructions](Human/README.md#endpoint-ranking)

### Volunteer swipes

The model was frozen after development replay. It got 44,980 of 52,565 development swipes right, up from 44,788. The table uses the separate public FUTO test split with the same supplied prompt prefix and Balanced gesture threshold as before. The previous decoder used for comparison was compiled at Build 17. Build 18 added personal suggestions and kept the same swipe predictions without a typing history.

| Metric | Previous | Build 19 |
| --- | ---: | ---: |
| First choice, 48,401 swipes | 41,056 (84.82%) | 41,255 (85.24%) |
| Top three | 43,286 | 43,288 |
| First choice, 2–3 letters | 15,911 / 17,401 | 16,028 / 17,401 |
| First choice, 4–6 letters | 14,057 / 17,326 | 14,140 / 17,326 |
| First choice, 7+ letters | 11,088 / 13,674 | 11,087 / 13,674 |
| Gestures rejected | 125 | 125 |

The net gain was 199 correct first choices. Top-three coverage barely moved. These are prompted English prose gestures with no personal history. The same test split has been used for prior release comparisons.

### Generated gestures

| First choices | Previous | Build 19 |
| --- | ---: | ---: |
| Short contrast pairs, 1,600 | 1,232 | 1,387 |
| Repeated-letter contexts, 1,600 | 1,130 | 1,487 |
| Close alternatives, 1,200 | 1,051 | 1,058 |
| Text messages, 1,200 | 1,045 | 1,047 |
| Specialist words, 800 | 777 | 777 |
| Two-letter set, 1,500 | 1,472 | 1,472 |
| Whole phrase replay, 7,072 words | 6,840 | 6,847 |
| Entire phrases correct, 2,304 | 2,080 | 2,084 |

These are development checks. Both new contrast sets helped choose the rules. Of the 225 word misses in phrase replay, 53 differed only by an apostrophe. We kept the original exact-spelling metric. All 64 “subagent” attempts and all 50 short “hi” attempts passed. The noisier texting set still gave “if” for nine of 80 “ig” attempts. The separate 200-word corner-cutting, drift and mixed checks each lost one first choice. Continuous curves stayed at 195 of 200.

### Runtime and simulator

Three interleaved runs of each optimized decoder on the same 4,000 development traces gave median p95 times of 1.56 ms before and 1.57 ms after, with median process peak footprints of 18.10 MB and 18.22 MB. Retired instructions rose about 0.8%. Another run during UI testing measured 1.78 and 1.88 ms respectively. These Mac timings exclude rendering and haptics.

On a separate 440 × 956 point iOS simulator, XCUITest tapped each prefix in Practice and swiped the same coordinates for each group. An O → F drag at 680 points per second produced “one of”, “lights off”, “out of” and “switch off”. A T → O drag at 620 points per second produced “me too”, “ask me to”, “way too” and “the way to”. Three speeds for “hi” and distinct drags for “ig” and “if” passed. The iOS device and simulator Release builds passed. No physical phone was involved.

## Build 18 · Personalized suggestions

Ducking can promote the next word from a repeated sequence of taps. One preceding word needs 72% support and two need 55%. Either requires at least three examples and a lead of two over any other repeated ending. If a three-word sequence has appeared at least four times with 90% support for the last word, the strip can show both remaining words together in the second slot. The underlying counts saturate at 16 and decay, so these thresholds are ratios of current counts.

We ran a [sequential replay](Human/README.md#repeated-phrase-replay) on the last 62,835 fragments of the public Tatoeba CC0 sample. Each prediction used only preceding taps. The base language network trained on the same text. This measures the difference from switching on personal ranking within this sample. It cannot establish accuracy on a new person's messages.

| Raw next-word measure | Result |
| --- | ---: |
| Personal suggestion offered | 1,179 of 391,862 opportunities |
| Personal first choice matched | 834 of 1,179 (70.7%) |
| First choices gained / lost | 506 / 35 |
| Top-three matches gained / lost | 384 / 17 |
| Both words of an extended suggestion matched | 18 of 32 |

The net gain in first choices was 471, or 0.12 percentage points across all opportunities. Full two-word matches were less reliable and uncommon, so the single word remains first. On the development Mac the extra lookup took 0.11 ms at the 95th percentile. The one-time background vocabulary scan took 104 ms. These figures exclude rendering and the existing word predictor.

On a separate copy of the prepared iOS simulator, XCUITest tapped “run my app ” in four drafts, cleared Practice between drafts and relaunched the app. After “Run ” the strip showed “my” first and “my app” second. Tapping the second suggestion inserted both words. Undo restored “Run ”. The same choices were visible after another relaunch. The fixed swipe replay matched Build 17 with 6,840 of 7,072 first choices, 2,080 of 2,304 whole phrases and all 64 simulated “subagent” attempts.

## Build 17 · Learning from swipe corrections

Ducking now considers which word you rejected, the shape you traced and up to two preceding words you entered. It checks a correction after ordinary ranking. It can promote a similar stroke in “yeah ig” while keeping “what if” intact.

We [simulated one selection](Human/README.md#replay-a-single-correction) on each of 2,078 eligible gestures from the 48,401 public FUTO test rows. Each target appeared in the alternatives, lost to a word with a different sequence of keys and had an accepted stroke. Each case started with empty memory. The prompt supplied the context. The results measure how well one correction sticks to a similar gesture. They do not measure overall accuracy or the behavior of a returning person.

| After one correction | Build 16 | Build 17 |
| --- | ---: | ---: |
| Correct on the same stroke | 1,744 / 2,078 | 2,075 / 2,078 |
| Correct on a slightly shifted stroke | 1,676 / 2,078 | 2,005 / 2,078 |
| Shifted strokes for 2–3 letters | 352 / 518 | 493 / 518 |
| Changed a clean swipe for the original word | 233 / 1,998 | 0 / 1,998 |
| Changed a less precise swipe for the original word | 241 / 1,849 | 23 / 1,849 |
| Changed the original guess after an unrelated prefix | 1,190 / 1,547 | 0 / 1,547 |

Before teaching, 248 of the shifted strokes already produced the target. Controls count changes only where the initial choice matched the original word.

In the separate synthetic conversation and contrast sets, 206 swipes qualified. On slightly shifted strokes the corrected choice won 200 times, up from 110. For “ig” it won 12 of 14, up from 3. On the next independently generated stroke for the same phrase, both builds gained 14 correct choices and lost none across 199 cases. This trial showed no additional benefit over Build 16 on independent attempts.

Without a correction history, first-choice recognition stayed at 41,056 of 48,401 (84.82%) and the top three included the target 43,286 times. The existing simulated replay held at 6,840 of 7,072 first choices and 2,080 of 2,304 whole phrases. These development sets include vocabulary used during tuning.

### iOS simulator check

On an isolated 440 × 956 point simulator with the extension already selected, XCUITest tapped “yeah ” and dragged from (328, 684) to (193, 740) at 540 points per second. The first result was “Yeah if”. After tapping “ig” in the suggestion strip and relaunching, lifting at x = 195 produced “Yeah ig”. Lifting at x = 176 kept “Yeah if”, and the original drag after “what ” produced “What if”. Separately, deleting “if ” after “Well ” and typing “ig ” taught the x = 195 attempt after another relaunch. This checks real keyboard events on one simulated screen size. Physical thumb timing remains untested for this build.

## Build 16 · Ranking gestures in context

The new scorer compares competing paths using motion, usage frequency, the preceding two words and timing near individual keys. Its 800 learned coefficients run on the device. Training used 38,151 public training swipes and 28,036 generated examples. Short, informal vocabulary is represented in training. The 52,565 development gestures gave 44,788 correct first choices (85.20%). We froze the scorer before the following evaluation.

### Volunteer gestures

Same [FUTO test split](https://huggingface.co/datasets/futo-org/swipe.futo.org) as Build 15. We supply up to two correct words before each swipe. These are prompted Wikipedia sentences. They do not measure free-form messages or user-specific corrections. [Instructions and limits](Human/README.md)

| Metric | Build 15 | Build 16 |
| --- | ---: | ---: |
| First choice, 48,401 gestures | 40,448 (83.57%) | 41,056 (84.82%) |
| Top three | 43,161 (89.17%) | 43,286 (89.43%) |
| First choice, 2–3 letters | 90.83% | 91.44% |
| First choice, 4–6 letters | 79.44% | 81.13% |
| First choice, 7+ letters | 79.56% | 81.09% |

There were 608 more correct first choices, a 7.6% reduction in errors. The number of rejected gestures held at 125. The changes include vocabulary and ranking rules alongside the network.

### Synthetic development checks

| First choices | Build 15 | Build 16 |
| --- | ---: | ---: |
| Close alternatives, 1,200 | 1,049 | 1,051 |
| Text messages, 1,200 | 1,002 | 1,045 |
| Specific words, 800 | 765 | 777 |
| Existing phrase replay, 7,072 words | 6,837 | 6,840 |
| Entire phrases correct, 2,304 | 2,081 | 2,080 |
| Two-letter set, 1,500 | 1,472 | 1,472 |

The 3,200 new simulated swipes vary cadence, thumb bias, drift, corner cutting and lift. The user examples “subagent” and “subagents” placed first 80/80 times together. “idk” placed first 78/80 times and “ig” 61/80 times. Nine “ig” swipes became “if”. “all three” became “all the” in all 40 trials. The test counts spelling differences such as “yall” versus “y'all” as misses. The separate two-letter set placed “hi” first 50/50 times. These examples guided development and do not estimate accuracy on a particular phone.

### Predictions after Space

The 30 topical examples went from 8 to 23 first choices and 19 to 30 top-three hits. The 60 conversation examples went from 41 to 42 top-three hits. These checks overlap hand-authored phrases. On the broader 41,102 public prompts with preceding text, first choices fell from 4,663 to 4,654 and top-three hits from 7,595 to 7,587. The extra weight on specialized endings has a small cost for general prose.

### Runtime and iOS

Three alternating optimized runs per version used the same first 4,000 development gestures on Mac. Median p95 decoder latency was 1.54 ms before and 1.55 ms after. Median process peak footprint was 17.91 and 18.17 MB. Retired instructions increased about 2.3%. The timing excludes UI rendering, device energy use and haptic latency.

Both Release builds passed. The prepared iOS 27.3 simulator produced “Hi” at 440, 540 and 840 points per second and distinguished straight swipes for “ig” and “if”. Taps and a single suggestion selection produced “Let me know” and “Vibe coding”. The simulator does not verify physical haptics.

## Build 15 · Context and longer words

We scored the frozen decoder on the same 48,401 public [FUTO swipe-1 gestures](https://huggingface.co/datasets/futo-org/swipe.futo.org) used for Build 14. These are prompted Wikipedia sentences with up to two correct preceding words. We used the separate development split while adjusting the model. [Reproduction and scope](Human/README.md)

| First choices unless indicated | Build 14 | Build 15 without word network | Build 15 |
| --- | ---: | ---: | ---: |
| All gestures | 39,630 (81.88%) | 40,324 (83.31%) | 40,448 (83.57%) |
| Top three | 42,440 (87.68%) | 43,153 (89.16%) | 43,161 (89.17%) |
| 2–3 letters | 90.20% | 90.47% | 90.83% |
| 4–6 letters | 78.22% | 79.11% | 79.44% |
| 7+ letters | 75.93% | 79.53% | 79.56% |

The word network accounted for 124 of the 818 extra first choices, including 63 short words. The other changes include additional vocabulary, frequency ranks, repeated-letter scoring and overshoot handling. Of 1,776 long targets outside the tap dictionary, 542 now ranked first. Long words already in the tap dictionary lost 45 first choices. The number of rejected gestures remained 125.

Among 41,102 targets with preceding text, first-choice next-word hits grew from 3,578 (8.71%) to 4,663 (11.34%). Top-three hits grew from 6,393 (15.55%) to 7,595 (18.48%). The raw suggestion call took 0.45 ms at p95 before and 0.06 ms after on this Mac, timed once for each of 27,197 distinct prefixes. This excludes learning, display formatting and phrase overrides. On the separate 60-example conversation check, top-three hits rose from 27 to 41. That check overlaps the hand-written hints and was used during tuning.

In the synthetic conversation replay, first choices fell from 6,846 to 6,837 of 7,072 and fully correct phrases from 2,091 to 2,081 of 2,304. Short challenge hits rose from 706 to 711 of 720. The two-letter set reached 1,472 first choices and 1,500 top-three hits out of 1,500. All 50 simulated “hi” swipes ranked first.

The extra resources occupy 535 KiB on disk. In three alternating Mac replays of the first 12,000 development gestures, decoder p95 ranged from 1.16 to 2.66 ms for Build 14 and 1.55 to 3.49 ms for Build 15. Median peak process footprint was 17.19 and 17.96 MB respectively. Simulator restarts overlapped these runs and timing varied substantially with system load. These timings are unsuitable for estimating phone latency or energy use.

### Simulator launch

On the dedicated iOS 27.3 simulator, the extension crashed twice during startup while bridging a missing document identifier to Swift UUID. The keyboard now reads the public getter as an optional value and suspends predictions until a document is attached. Two subsequent cold boots opened Practice with Ducking selected and its process running. After the second boot, UI tests swiped “Hi” at 440, 540 and 840 points per second and tapped out “Let me ” followed by the “know” suggestion. No Full Access, keyboard reordering or injected text was required.

## Build 14 · Volunteer swipes

We evaluated a frozen model on the held-out [FUTO swipe-1](https://huggingface.co/datasets/futo-org/swipe.futo.org) test split. Of 49,970 rows, 48,401 met the English gesture criteria. Each swipe starts with up to two preceding words from the prompt. The score ignores case and counts rejected gestures and unknown words as misses. These are prompted Wikipedia sentences. They give a different distribution from chats, and the prompt prefix avoids carrying mistakes forward. [Replay instructions and limitations](Human/README.md)

| Test split | Build 13 (9e14821) | Build 14 without neural scoring | Build 14 |
| --- | ---: | ---: | ---: |
| First choice | 36,823 (76.08%) | 37,235 (76.93%) | 39,630 (81.88%) |
| Top three | 40,434 (83.54%) | 41,427 (85.59%) | 42,440 (87.68%) |
| 2–3 letters, 17,401 swipes | 85.94% | 84.79% | 90.20% |
| 4–6 letters, 17,326 swipes | 70.02% | 72.37% | 78.22% |
| 7+ letters, 13,674 swipes | 71.20% | 72.70% | 75.93% |
| Recognized vocabulary only, 45,987 swipes | 80.07% | 80.97% | 86.18% |

The 2,807 additional correct words represent a 24.2% reduction in first-choice errors. Withholding the prefix reduced first choices to 39,273 (81.14%), including 15,407 short words versus 15,696 with context. Context cost one correct long word. All three builds rejected 125 swipes, 124 of them short. The dictionary missed 2,414 targets, including 1,776 long words.

The ranker trained on 37,782 public training gestures and 22,105 generated paths after filtering for a target and at least three rivals. Its 34 inputs include direction of endpoint error, closest approach to each key and progress through the original touch samples. Only the 432 model coefficients ship. They run locally. We used a separate 52,565-gesture development set for tuning, moving from 76.49% to 82.20%. Remaining errors include “as” becoming “add” and “has” becoming “had”.

For a CPU comparison we ran each optimized binary three times on the first 12,000 development gestures, one at a time in varied order. Median p95 decoder time went from 1.15 to 1.40 ms. Median peak process footprint went from 16.97 to 17.24 MB. These are Mac measurements and exclude UI work, haptic latency and device energy.

### Simulated conversation and stress tests

| First choices | Build 13 | Build 14 |
| --- | ---: | ---: |
| Phrase swipes out of 7,072 | 6,837 | 6,846 |
| Whole phrases out of 2,304 | 2,080 | 2,091 |
| Short words in context out of 720 | 689 | 706 |
| Conversation out of 600 | 585 | 587 |
| Specific words out of 600 | 558 | 591 |
| Current vocabulary out of 480 | 469 | 473 |
| Two-letter swipes out of 1,500 | 1,458 | 1,471 |
| Noisy three-letter swipes out of 101 | 94 | 94 |
| Cut corners out of 200 | 190 | 193 |
| Endpoint drift out of 200 | 181 | 184 |
| Mixed errors out of 200 | 166 | 166 |
| Continuous curves out of 200 | 187 | 191 |
| Hi out of 50 | 50 | 50 |
| Subagent out of 64 | 64 | 64 |

These are development cases. Some phrase patterns appear in the conversational rules. The final 2,304-swipe group slipped from 2,181 to 2,171. “Here” sometimes became “he”. The mixed-error top-three score slipped from 190 to 188. Short gestures still need work.

### iOS checks

The iOS release and simulator builds passed. Two desktop automation drags in Device Hub registered only “H”. The same local iOS 27.3 simulator returned “Hi” on three XCTest drags with requested velocities of 440, 540 and 840 points per second. The Revyl iPhone 18 Pro Max returned “Hi hi” on off-center and centered drags through the extension. Balanced sensitivity was unchanged. Physical thumb feel remains unverified.

## Build 13 · Synthetic training

These three earlier builds used identical Swift benchmark code and inputs. The middle column has the new vocabulary, candidate filters and phrase context, with only the neural adjustment disabled. The last column adds the trained model. All figures count first choices unless stated otherwise.

| Measure | a844cc8 | Updated rules alone | With neural ranking |
| --- | ---: | ---: | ---: |
| 72 phrases, correct swipes out of 7,072 | 6,720 | 6,744 | 6,837 |
| Whole phrases out of 2,304 | 1,980 | 2,002 | 2,080 |
| Subagent out of 64 | 64 | 64 | 64 |
| Short targets in context out of 720 | 665 | 689 | 689 |
| Conversation targets out of 600 | 580 | 581 | 585 |
| Specific targets out of 600 | 346 | 537 | 558 |
| Current vocabulary out of 480 | 462 | 462 | 469 |
| Separate two-letter swipes out of 1,500 | 1,421 | 1,421 | 1,458 |
| Three-letter noisy swipes out of 101 | 94 | 94 | 94 |
| Cut corners out of 200 | 191 | 191 | 190 |
| Endpoint drift out of 200 | 180 | 179 | 181 |
| Mixed errors out of 200 | 163 | 162 | 166 |
| Continuous curves out of 200 | 186 | 186 | 187 |
| Main set p95 per swipe | 0.79 ms | 1.04 ms | 1.07 ms |
| With history p95 per swipe | 2.40 ms | 2.47 ms | 2.36 ms |

The additional four groups have 100 preselected target words, each replayed with 24 different gestures after the given prefix. Unlike the 72-phrase set, the prefix is always correct. Both count rejected swipes as misses. The gesture training script excludes benchmark words as positive examples. These are development tests and some phrases occur in the context rules. They do not measure accuracy with human thumbs. The biggest gain for specialized words comes from letting more plausible long paths into the candidate list. The network helped with 93 more first choices on the 7,072-swipe set. One fewer cut-corner trace was correct. After just “we”, “met” missed first place in all 24 trials but stayed in the top three. “Meet” and “met” have identical paths. The separate border-tap stress test scored 230/320 on all three builds.

Each timing is the median of three optimized Mac runs per build, in varying order. Median peak process footprint was 19.99 MB before and 20.23 MB after, including the benchmark data. Timing excludes UI work. The broader candidate search adds time on the main set. The neural adjustment scores only close matches on sufficiently sampled gestures. Run each command from this checkout with an extracted copy of a844cc8 for the first command.

```sh
before=$(mktemp -d)
git archive a844cc8 | tar -x -C "$before"
bash benchmark.sh "$before"
DUCKING_SKIP_NEURAL=1 bash benchmark.sh
bash benchmark.sh
```

### Simulator checks

On an iPhone 18 Pro Max simulator at 440 × 956 points, we used the same drag from (365, 690) to (186, 735) after tapping “Turn ” and “Out ”. Ducking inserted “off” and “of”, respectively. On the final rebuild, once the keyboard was visible, a drag from (252, 749) to (337, 676) yielded “Hi” with a wave emoji and no GPU suggestion. A subsequent drag from (321, 684) to (219, 741) and taps on I, D, K, Space produced “Hi ig idk ”. An earlier drag during initial presentation did not enter text. The cloud driver tests straight segments. Curved multi-turn paths run through the Swift replay harness.

### Rebuilding the model

To reproduce the older model, check out 9e14821 and run `VECLIB_MAXIMUM_THREADS=1 python3 Training/train.py` with NumPy and Xcode installed. Copy the 12 resulting rows into `GestureRanker.weights` in Engine/Predictor.swift. The rows include folded input normalization, a bias and an output weight. No training code or NumPy runs in the app.

The generator chooses target words from the [ranked English vocabulary](../Engine/recognized.txt), filters out benchmark tokens and simulates dense and sparse strokes. Out of 24,800 generated gestures, 21,501 had the target and at least three rival candidates. Each contributes a four-way softmax loss. The 12-hidden-unit network receives only geometry and alignment measurements. The vocabulary and the candidate search affect which examples survive. Regenerate after changing either and compare the disabled and enabled results before updating weights.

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
| Main set p95 per swipe | 0.79 ms | 1.04 ms | 1.07 ms |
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
