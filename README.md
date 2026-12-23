# Ducking

An English keyboard for iOS 26 and later. Ducking learns where you tap, uses nearby words to resolve typos, and knows that “fucking” and “ducking” are both words.

The extension uses UIKit’s keyboard-style input view for its backdrop, translucent keycaps and SF Symbols. The Mac preview and dark calibration screen use SwiftUI Liquid Glass. Light calibration uses a gray backdrop for contrast. Host apps and the OS control the final backdrop. The Mac preview uses the shared SwiftUI keyboard with its own editable sample.

## First launch

Tap the highlighted letters at your normal pace, skipping spaces. The 32 taps cover all 26 letters and save a touch profile on your device. If you miss a key, try it again. You can skip the exercise and calibrate later under **Personalize keyboard**. Existing calibrations are preserved.

Tap **Open Settings** and go to **General → Keyboard → Keyboards → Add New Keyboard → Ducking**. Return to Ducking, tap **Open Practice**, then hold the globe and select Ducking. Full Access is optional. On later launches, find these steps under **Keyboard setup**.

## Try it

- Tap the four squares to open **Keyboard tools**. Use the pin to choose Automatic, Review, Snippets, Paste (on iOS) or None. A pinned action only appears when available. Automatic prioritizes undo, then Paste with Full Access, then review when there’s room. Tools remain available even when the shortcut is hidden.
- Tap the emoji beside the suggestions to replace a typed or swiped word like “pizza” with 🍕. Press Space first when typing to keep both. Matching runs locally and you can turn off Emoji suggestions in the app.
- The suggestion bar gives longer words extra space. Swipe across it to see more when full words exceed the available width.
- Tap hellp and choose Hello. Swipe world and use 123 for punctuation. Double-tap Shift for caps lock.
- Start a swipe just to the F side of the F/G boundary, continue through O to D, then swipe morning. If Food wins narrowly and Good is an alternative, look for Good morning in the first suggestion slot. Tap to accept both words. Clear gestures should outweigh the phrase prior.
- Swipes and suggestions append a space. Tap Delete to remove the space or drag Delete left one step to remove the word too.

## Editing and personalization

- Hold Space until the key labels fade, then slide horizontally to move the insertion point. Drag Delete left for whole words and tap the undo arrow to restore the drag. Delete removes one character on touch-down. At the default delay it repeats after 200 ms, then every 90 ms. After 12 repeats and a short pause it removes one word about every 360 ms, then two words per step about four seconds into the hold. Each step requests one haptic when enabled. Number, decimal, URL and email fields keep repeating single characters. The undo arrow can restore a hold in ordinary text fields. Double-tap Space after a word for a period.
- Open **Personalize keyboard → Tap areas** to adjust each cutoff in 1% steps. Q, P, A and L cover their entire side margins by default. Hold **123** to show or hide the active margins and their percentage on Space. Lower Side margins to ignore touches at the very edge. The 6 pt gaps between letters and 8.2 pt gaps between rows split evenly by default. Z and M get 75% of the gaps beside Shift and Delete. Taps in gaps follow these settings even after calibration. Reopen the keyboard to apply changes.
- Under **Personalize keyboard → Gestures**, choose Off, Low, Balanced or High for swipe sensitivity. Balanced rejects quick slips and allows deliberate short swipes. High uses the original activation threshold. Set Delete delay from 100 to 600 ms in 25 ms steps. The default is 200 ms. Switch away from Ducking and back to pick up changes.
- For two-thumb typing, a second letter pressed within 145 ms while the first thumb is still down registers immediately. Lift the first thumb before starting a swipe or holding the next letter for accents.
- Hold a letter for accents, numbers and punctuation. Slide over the menu to select an alternate and release. Email and URL fields have dedicated shortcuts and suppress automatic edits. Number and decimal pads use a separate layout when the host permits an extension.
- Open **Personalize keyboard** in Ducking, or **Options → Personalize keyboard** in the Mac preview. Toggle previews, double-space periods and iPhone haptics. Add a personal word to protect it from automatic changes. Tap a suggestion to use its saved casing. Swipe indexing supports words of two or more English letters.
- Tap **Calibrate touch** and type the highlighted letters without spaces. Cancel to keep the old profile or apply to replace it. The keyboard reads the new profile on its next appearance, once per calibration, so subsequent learning survives reopening. Clearing calibration also resets the adaptive profile.
- Saved words and the initial calibration are stored locally in the shared App Group. The extension reads those settings without Full Access. Full Access is optional and can be tried if the system suppresses haptic feedback. It also grants network and shared-container write capabilities, as described in [Apple’s keyboard documentation](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard). Ducking has no network client.
- The highlighted suggestion is the best current match. Tap it to confirm a swipe or accept a prediction. After typing “as soon ”, try accepting “as possible” and undoing it.
- Under **Personalize keyboard → Swipe trail**, pick a color, set the width from 2 to 10 points or hide the line. Reduce Motion disables the fade. Recognition uses the original samples.
- Choose **Keyboard tools → Review** or tap the wand to review up to 90 characters. Ducking can revisit close alternatives for the last six consecutive swipes, score combinations using nearby words, and offer an edit. On supported devices [Apple’s on-device model](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models) gets the sentence and up to three alternative readings on request. The local fallback can also punctuate direct questions. Check the preview before applying. Typing or moving the cursor cancels review. The model can make mistakes.

## Paste, snippets and AutoFill

- On iPhone with Full Access on, tap the system Paste icon to insert clipboard text. Otherwise, use the host app’s Paste menu. Ducking does not poll the clipboard or keep clipboard history.
- In **Personalize keyboard → Saved snippets**, save up to 16 reusable replies of 1,024 UTF-8 bytes each. Tap a saved reply to edit it or the trash icon to delete it. Reopen the keyboard and choose **Keyboard tools → Snippets**. These replies stay in the protected shared preferences file and work without Full Access. Do not store secrets here.
- [Choose your password provider in iOS](https://support.apple.com/en-gb/guide/iphone/iphf9219d8c9/ios) under **Settings → General → AutoFill & Passwords**. The host and iOS supply AutoFill. Secure fields switch to the system keyboard. In marked sign-in fields, Ducking disables suggestions, learning and its clipboard tools. If necessary, hold the globe and select Apple’s keyboard. Ducking has no credential store or direct access to vaults.

## Touch learning and corrections

- Ducking learns from recognized words, equal-length suggestions you choose and same-length corrections you continue typing after. It stores aggregate tap offsets and counts by key, side, speed and movement direction. Adjustments are capped at 24% of a key unit. Tap coordinates are transient. The keyboard estimates keyboard side from coordinates and cannot identify the physical thumb.
- Under **Personalize keyboard → Swipe predictions**, **Limit swipes to common words** is on by default. The old **Prefer common words** switch keeps its saved value. Short swipes use a strict conversational vocabulary. A longer gesture can admit a specialist word of five or more letters when its endpoints and shape agree. Seven letters or more allow greater drift. Up to two previous words inform close choices. A precise path wins over context unless several spellings share a path. It includes everyday English, texting slang, selected technical terms and your personal dictionary. A rare word can qualify after you type it repeatedly or teach a matching swipe correction. Turn the limit off for the full swipe list. Ordinary taps keep the full recognition dictionary.
- **Learn from normal typing** is on by default. After you tap a recognized English word or a personal dictionary word and finish it with a space or punctuation, Ducking counts it and any contiguous two- or three-word phrases you tapped. Only alphabetic tokens up to 24 letters qualify. Unrecognized spellings need a personal dictionary entry. A word or phrase starts influencing close swipe matches after two uses. Phrase matches carry more weight than a word alone. Swipes, pasted text, automatic replacements, literal fields and fields with predictions off do not train these counts.
- After Space, repeated phrases can also personalize the suggestion bar. For example, type “run my app ” in four separate drafts, then type “run ” in a new one. Look for “my” and “my app”. Tap the longer suggestion to add both words or tap Undo to remove them. If you start the next word yourself, a matching personal suggestion can stay visible. Ducking uses only a cue you just tapped and never inserts a learned ending on its own.
- Single words need at least three consistent uses. A two-word suggestion needs at least four occurrences of the whole phrase. Using several different endings reduces the chance of promoting any one of them. A new sentence, pasting the cue, moving the cursor or deleting breaks the chain. Turn off **Learn from normal typing** to pause personal suggestions along with personal swipe ranking.
- This profile keeps up to 1,024 local counts indexed by keyed fingerprints. Counts decay as you type. The key lives in local preferences, so the fingerprints are not protection against someone with access to that store. Turning the setting off pauses collection and use. Hold **123 → Reset typing habits** to erase counts independently of explicit swipe corrections.
- **Learn from swipe corrections** remembers an alternate you select or a known word you type after deleting a whole swipe and finishing with a space. Similar future gestures can promote the corrected word within the decoder’s shortlist. Repeated corrections strengthen the preference, and choosing another candidate can reverse it. Moving the cursor, a different document, or an unrelated replacement cancels pending retyping. Literal fields and fields with predictions disabled do not contribute. Turning learning off pauses both learning and use of saved swipe preferences.
- Ducking can use up to two preceding words entered with Ducking to distinguish phrases like “yeah ig” and “what if.” When no verified cue is available, a correction may apply across phrases. Up to 64 examples are saved locally as keyed fingerprints of the original guess, intended word, phrase context and approximate positions along the stroke. No raw trails or text history are persisted. Hold **123 → Reset correction memory** to clear these examples and the edit preferences below.
- Undo a correction to block that replacement on subsequent attempts. You can also choose a preferred spelling for a shared swipe path such as “ima” and “imma.” Ducking stores up to 128 local keyed fingerprints of preferences, without a plaintext edit history. The key lives in the same local preferences and this is not designed to protect against someone with access to that store. Hold 123 to reset correction memory or touch learning independently. The Mac preview has its own profile under Options.
- Try “onbmybway” for a missed-space repair. If a correction would change earlier words, Ducking offers it for review. For example, type “i lobe you” and a space, then tap “i love you.” Tap the undo arrow to restore the entire phrase. Phrase suggestions consider up to six contiguous words typed in the current field. External edits and deletions clear the window.
- The texting vocabulary in Engine/Predictor.swift protects 255 informal spellings and initialisms. Short forms like “ig” and “idk” stay literal. The decoder indexes swipe candidates by first and last key. The default filter uses conversational rank cutoffs of 300 for two letters, 1,500 for three, 4,000 for four, 6,000 for five and 12,000 for longer words, plus the exceptions above. A direct stroke between two keys favors the short word and tolerates a small overshoot at lift. It compares sharp and rounded paths, then aligns the best 18 candidates with your swipe using banded dynamic time warping. This lets a missed turn shift locally. Word frequency and the preceding word help rank close matches. Swipe sensitivity controls when a gesture starts. All enabled settings use the same decoder.
- For uncertain swipes, a small neural network compares the path with competing spellings. It uses 34 measurements of shape, direction, motion and position, including how closely a finger passed each key before lifting. It leaves precise swipes and detected two-key overshoots alone. Up to two preceding words help with identical paths such as “can we meet” and “when we met”. A new sentence resets that context.
- The gesture weights are bundled in Engine/Predictor.swift. Inference runs locally on the CPU on finger lift. Offline training used generated gestures and a subset of [FUTO’s public QWERTY gestures](https://huggingface.co/datasets/futo-org/swipe.futo.org) ([MIT license](Training/FUTO-LICENSE.txt)). The gesture model receives no typed text and needs no network connection, Full Access or Apple Intelligence. For regeneration and a comparison with neural scoring switched off, see [the benchmark notes](Benchmarks/Results.md).
- The language network in Engine/context.txt ranks next words after Space and helps break close swipe ties. It reads up to two preceding words locally. The network trained on [CC0 English sentences from Tatoeba](https://tatoeba.org/en/downloads). A small list of conversational endings adds choices like “soon” and “tomorrow” after “see you”. Neither model requires Full Access.
- For close readings a joint ranker weighs both the motion and the words around it. It shares the gesture measurements and the preceding two words with the other models, runs on finger lift and stays off the tap path. It skips clear two-letter lines, strong conversational cues and close matches to personal words. Learned corrections apply after ranking. Spellings with the same key sequence, such as “meet” and “met”, keep their relative ranking.
- Try swiping “ig” and “if” separately, or typing “vibe ”, “context ” and “agentic ” to see completions. The vocabulary includes technical expressions and recent informal terms such as “tasteslop” and “frictionmaxxing”. See [Cambridge's new word notes](https://dictionaryblog.cambridge.org/category/new-words/) and [2026 word trends](https://view.ceros.com/cambridge/cambridge-word-of-the-year-2026/p/3).
- Engine/lexicon.txt contains filtered frequency ranks and longer swipe words from [david47k/top-english-wordlists](https://github.com/david47k/top-english-wordlists), based on [Google Books English 20120701](https://books.google.com/ngrams) under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). The supplement leaves tap autocorrect unchanged. [Rebuild the resources](Benchmarks/Human/README.md).
- Try typing “going gome ” and “was gome ”. The previous word changes the ranking. Ambiguous corrections are withheld. Tap the quoted suggestion to keep the original, or tap the undo arrow after a correction to restore it. The extension also consults the system spellchecker to protect words it knows. This can make results differ from macOS.
- English is the primary language. The keyboard preserves uppercase and mixed-case terms regardless of vocabulary. Engine/terms.txt adds technical terms, conversational English, texting slang, examples of AAVE and some Hinglish. These entries support recognition and many can be swiped. Coverage is partial. The keyboard does not infer the user’s dialect. This update covers terms such as “biohack”, “glazing” and “mewing”, informed by [Oxford’s 2025 shortlist](https://www.oup.com.au/__data/assets/pdf_file/0032/272588/WOTY-2025-shortlist-and-vote-press-release.pdf) and [Teacher Tapp’s 2026 slang survey](https://teachertapp.com/articles/from-aura-farming-and-larping-to-dagestan-and-mewing-a-teachers-guide-to-this-years-slang/).
- Engine/recognized.txt is an adaptation of [Hermit Dave’s FrequencyWords English 2018 list](https://github.com/hermitdave/FrequencyWords/blob/master/content/2018/en/en_50k.txt), based on OpenSubtitles. It is filtered and deduplicated in descending frequency order with counts removed and distributed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The full list supports recognition. Swipe availability depends on the vocabulary setting. Listing a word here alone never promotes it to an automatic replacement.

## Dictate without opening Ducking

Tap the system microphone below the keyboard where iOS provides it. Text goes directly into the current field. No app session, Full Access or background recording is required. Enable Dictation under Settings → General → Keyboard. When the control is absent, hold the globe and choose Apple’s keyboard for dictation in the same app.

[UIKit controls the system microphone](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface). Ducking leaves `hasDictationKey` false. This preserves eligibility for the system button and cannot force it to appear. System Dictation uses Apple’s settings and language support. Ducking does not receive the audio.

To test on an iPhone, quit the companion app, disable Full Access, open Notes, choose Ducking, dictate using the system microphone and resume typing. Repeat in Messages and check that changing the cursor or dictating after an autocorrection never undoes the dictated text.

## Optional voice drafts in the app

1. Open **Voice draft** in Ducking and tap **Dictate**. Grant microphone permission. Apple may download an English speech model on first use. SpeechAnalyzer and SpeechTranscriber process microphone buffers on device. The app does not write audio files or use a transcription service.
2. Tap **Stop** and review the text. Recording also stops after 90 seconds or when the app enters the background.
3. Tap **Send to keyboard**, switch to the destination field and select Ducking. Tap **Insert dictation** to insert the reviewed text. The extension cannot start recording. It reads the shared container without Full Access. Dismissal or insertion records the item ID in the extension so it is not offered again.
4. The handoff expires after two minutes. Sent text is stored in a protected App Group file excluded from backup. The app deletes expired data when active or next opened. Use **Withdraw dictation** or **Clear** to remove it right away.

The Mac preview offers dictation in the sample field only. It has no shared keyboard extension.

## iPhone setup

Open Ducking.xcodeproj with Xcode 26 or newer. Enable the same App Group for both targets. If you change the group identifier, update Ducking.entitlements, Shared/Transfer.swift and Engine/Personal.swift together. Choose your team for both targets and set unique identifiers, keeping the keyboard identifier prefixed by the app identifier followed by a dot. Run Ducking on your iPhone. Follow the app’s Settings instructions and switch with the globe. Leave Full Access off to start. Use the host app’s Paste menu and system password AutoFill. Apps can block extensions. Test secure fields, clipboard managers, keyboard switching and credential providers on hardware before relying on them.

## Development

Run `bash benchmark.sh` for deterministic phrase replays and synthetic swipe comparisons, including corner cutting, endpoint drift, a combination of both and continuous curves. Each uses the same 200 everyday words. These synthetic results do not measure real-world thumb accuracy.

Run `bash test.sh` on macOS for synthetic paths, completion, editing and contextual repair tests. Run `bash build-preview.sh` with a macOS 26 SDK or later and open Ducking Preview.app on macOS 26 or later. The iOS build requires Xcode and an iOS SDK. This is an unsigned development project, without distribution assets.

Engine/model.tsv contains counts from The Adventures of Sherlock Holmes and War and Peace in [Peter Norvig’s big.txt](https://norvig.com/big.txt), plus heavily weighted sample phrases in training.txt. Rebuild with `python3 train.py /path/to/big.txt`. The model uses word counts, adjacent word counts, edit distance and sampled gesture geometry. The separate sentence review feature uses Apple Foundation Models only on request. The demo phrase is in training data. The tests measure regression cases. Real-world accuracy needs separate measurement. Expect gaps with names, slang, fast overlapping taps, unusual punctuation, and languages other than English.

## Reproducible checks

Run `bash benchmark.sh` from the project root for the synthetic swipe, shorthand, sentence repair, undo and touch benchmarks. See [the benchmark report](Benchmarks/Results.md) for baseline reproduction, interpretation and limitations.

## Reusing a local simulator

Once Ducking is enabled in Settings and selected with the globe, keep that simulator and install updates in place. After completing or skipping calibration, run `zsh scripts/open-practice.sh <UDID>` to focus Practice. This simulator-only argument leaves onboarding and iOS keyboard permissions intact.

## Reopen a configured local iPhone

After enabling Ducking in Settings and selecting it in Practice, reuse that simulator. Run `xcrun simctl list devices` to find its ID, then `zsh scripts/open-practice.sh <simulator-id>`. The launcher boots the saved device and focuses Practice. It leaves the keyboard selection and Full Access setting alone.

For isolated learning tests, shut down the configured simulator and use `xcrun simctl clone <simulator-id> "Ducking Test"`. Pass the returned ID to the launcher. The copy inherits app data and keyboard settings, so use a dedicated test device with no personal data. Keep the original for future sessions.

## Revyl iPhone setup

On a Mac with the Revyl CLI signed in and an iOS simulator build configured, double-click [Open Ducking on Revyl.command](scripts/Open%20Ducking%20on%20Revyl.command). The launcher starts a fresh iPhone, enables the real keyboard through Settings, and opens the viewer when Ducking is selected in Practice. Sign in to Revyl in your browser if prompted. Return to Terminal and press Return to stop the simulator. Setup and testing use Revyl minutes.

For automation, run `python3 scripts/revyl-ready.py` to start an English-language cloud simulator. Pass `--build-version-id` to pin a build or `--session-id` to prepare a fresh simulator you already started. The helper enables Ducking in Settings without granting Full Access, skips calibration so tests start without invented touch data, focuses Practice, selects Ducking by name and checks for the keyboard. It prints the viewer link and the command to release the simulator. Stop it when finished to conserve minutes.

The helper runs after iOS boots. Starting a bare Revyl session directly skips it. Use real key taps and drags to test keyboard behavior. Direct text injection can bypass the extension’s text context.

## Product test

Compare Ducking, Apple QuickPath and SwiftKey on the same phone. Randomize order and use fresh messages absent from training, with a mix of casual phrases and names. Record elapsed time to correct final text, manual corrections per 100 words and remaining errors. Separately count false repair suggestions. Only pursue the feature if correction effort falls without slowing typing or increasing final errors.

## Internal TestFlight

The GitHub iOS release check builds an unsigned archive. It does not upload anything to Apple.

For an internal beta, sign in to Xcode with an Apple Developer Program team, register both identifiers and the shared App Group, and create the Ducking record in App Store Connect. On the signing Mac, set TEAM_ID and BUILD_NUMBER to the team identifier and next unused build number, then run `bash scripts/testflight.sh`. This runs the local tests and uploads an internal-only build with automatic signing. It does not invite testers or submit for public release.

Test the keyboard in Notes and Messages with Full Access off. Check swipe alternatives, quick typing, acronym preservation, Delete repeats and undo, and dictation from the system microphone. Verify the optional voice draft handoff and expiration separately.

Test a two-thumb rollover, a hold on E and a hold on P at the screen edge, Space tracking in both directions, Delete drag followed by undo, and accelerated Delete interrupted by changing apps. Check haptic timing and preview clipping in portrait and landscape. Confirm dictionary and calibration changes after switching keyboards. Try an email address, decimal input and a field with autocorrection disabled. If review is available, switch fields during generation and check that no stale edit appears.
