import Foundation
#if os(iOS)
import UIKit
#endif

// Replay isolated lowercase words through the editor, including the tap
// preview, Space, immediate Delete and the user's second Space. The target
// column never enters the editor. Earlier context is read-only host text.
@main struct SpaceReplay {
    @MainActor static func main() {
        #if os(iOS)
        // simctl spawn uses a different working directory and stdin.
        // A disposable simulator supplies the same en_US check as UIKit.
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        precondition(freopen(CommandLine.arguments[2],"r",stdin) != nil)
        #else
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        #endif
        let editor = Typing(url:url,defaults:nil)
        #if os(iOS)
        let checker = UITextChecker()
        editor.systemRecognizes = { word in
            UITextChecker.hasLearnedWord(word) ||
                checker.rangeOfMisspelledWord(in:word,range:NSRange(location:0,length:word.utf16.count),
                    startingAt:0,wrap:false,language:"en_US").location == NSNotFound
        }
        #endif
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        let sentence = CommandLine.arguments.contains("--sentence")
        let manual = CommandLine.arguments.contains("--manual")
        precondition(!sentence || !manual)
        editor.capitalize = sentence
        var settings = Preferences()
        // Optional fifth column is a scripted tap on a visible suggestion.
        // Each row starts with empty memory and uses independent fields.
        let practice = CommandLine.arguments.contains("--practice")
        let eraseRetry = CommandLine.arguments.contains("--erase-retry")
        precondition(!eraseRetry || !practice)
        settings.learnFromTyping = practice
        let calibrated = CommandLine.arguments.contains("--calibrated")
        if calibrated {
            var sample = Calibration()
            for (i,c) in Calibration.text.enumerated() {
                let key = Layout.centers[c]!
                let dx = key.x < 5 ? 0.17 : -0.12
                sample.accept(Point(key.x+dx,key.y+0.06),now:Double(i)*0.09)
            }
            precondition(sample.finished)
            settings.calibrate(sample.profile)
        }
        editor.apply(settings)
        editor.refresh()
        let timeout = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        let recordTaps = CommandLine.arguments.contains("--record-taps")
        let recordHighlight = CommandLine.arguments.contains("--record-highlight")
        let selected = CommandLine.arguments.contains("--selected")
        precondition(!recordTaps || (!recordHighlight && !selected))
        #if DUCKING_SELECTED
        var selection:(before:String,word:String)?
        if selected {
            // The proxy hides the prefix while a word is selected and
            // replaces that selection atomically on the next insertion.
            editor.context = { selection == nil ? text : nil }
            editor.localSelection = { selection?.word }
            editor.selectionContext = { selection.map { ($0.before,"") } }
            editor.canReplace = { selection == nil }
            editor.insert = { value in
                if let previous = selection { text = previous.before; selection = nil }
                text += value
            }
            editor.erase = {
                if let previous = selection { text = previous.before; selection = nil }
                else { text.removeLast() }
            }
        }
        #else
        precondition(!selected,"Compile with -D DUCKING_SELECTED to test selected spelling")
        #endif
        let timing = CommandLine.arguments.contains("--timing")
        let timeLetters = CommandLine.arguments.contains("--time-letters")
        var letterTimes = [UInt64]()
        var lastTapTimes = [UInt64]()
        var durations = [UInt64]()
        var clock = 100.0
        while let line = readLine() {
            let f = line.split(separator:"\t").map(String.init)
            let raw = f[2], prefix = f[3] == "_" ? "" : f[3]+" "
            if sentence || manual { precondition(prefix.isEmpty) }
            let letters = Array(raw)
            precondition(letters.allSatisfy { Layout.centers[$0] != nil })
            let points = !practice && f.count == 5 ? f[4].split(separator:",").map { Double($0)! } : []
            precondition(points.isEmpty || points.count == letters.count*2)
            let attempts = practice ? 2 : (eraseRetry ? 1 : 0)
            if practice { editor.resetTypingHabits() }
            for trial in 0...attempts {
                if calibrated {
                    // This editor has no defaults, so every trial starts
                    // from the same calibration regardless of earlier taps.
                    editor.beginSession(settings)
                } else {
                    editor.endSession()
                    editor.resetTouchLearning()
                }
                text = prefix
                if trial == 0 { editor.resetPreferences() } else { editor.refresh() }
                if manual { editor.toggleShift(now:clock) }
                precondition(editor.shift == (sentence || manual))
                for (i,c) in letters.enumerated() {
                    let p = points.isEmpty ? Layout.centers[c]! : Point(points[2*i],points[2*i+1])
                    clock += 0.09
                    let start = timeLetters ? DispatchTime.now().uptimeNanoseconds : 0
                    editor.tap(String(c),at:p,now:clock)
                    if timeLetters {
                        let elapsed = DispatchTime.now().uptimeNanoseconds-start
                        letterTimes.append(elapsed)
                        // Completed spellings can trigger rival searches
                        // that are rare among intermediate prefixes.
                        if i+1 == letters.count { lastTapTimes.append(elapsed) }
                    }
                }
                if trial < attempts && eraseRetry {
                    // Delete reverts the last correction. Keep holding until
                    // the restored word is gone, then retype in a new field.
                    clock += 0.1
                    editor.tap(" ",now:clock)
                    editor.beginDelete()
                    while text.count > prefix.count {
                        let count = text.count
                        _ = editor.repeatDelete()
                        precondition(text.count < count)
                    }
                    editor.endDelete()
                    precondition(text == prefix)
                } else if trial < attempts {
                    precondition(editor.displayedOptions.dropFirst().contains(f[4]))
                    editor.choose(f[4])
                    precondition(text == prefix+f[4]+" ")
                }
            }
            let preview = editor.displayedOptions
            let highlight = recordHighlight || selected ? editor.highlightedOption : nil
            let typed = text
            clock += 0.10
            let start = timing ? DispatchTime.now().uptimeNanoseconds : 0
            editor.tap(" ",now:clock)
            if timing { durations.append(DispatchTime.now().uptimeNanoseconds-start) }
            precondition(text.hasPrefix(prefix) && text.last == " ")
            let word = String(text.dropFirst(prefix.count).dropLast())
            var reversible = true
            #if DUCKING_SELECTED
            if selected {
                // No gold labels reach the editor. Emit one row even for
                // unchanged valid words, missing highlights and Space fixes.
                var choices = [String]()
                if text == typed+" " {
                    func selectWord() {
                        text = typed
                        selection = (prefix,word)
                        editor.refresh(external:true)
                    }
                    selectWord()
                    choices = editor.selectionSpelling?.words ?? []
                    for (index,choice) in choices.enumerated() {
                        // Each replacement consumes its own selection ID.
                        if index > 0 { selectWord() }
                        guard let offer = editor.selectionSpelling,
                              editor.replaceSelection(with:choice,id:offer.id),
                              selection == nil, text.utf8.elementsEqual((prefix+choice).utf8) else {
                            reversible = false
                            continue
                        }
                        editor.backspace()
                        if !text.utf8.elementsEqual(typed.utf8) { reversible = false }
                    }
                    selection = nil
                }
                print(line,highlight ?? "_",word,choices.isEmpty ? "_" : choices.joined(separator:"|"),
                      reversible,separator:"\t")
                continue
            }
            #endif
            if text != typed+" " {
                editor.backspace()
                reversible = text == typed
                clock += 0.50
                editor.tap(" ",now:clock)
                reversible = reversible && text == typed+" "
            }
            var input = line
            if recordHighlight { input += "\t"+(highlight ?? "_") }
            if recordTaps {
                precondition(!points.isEmpty && typed.hasPrefix(prefix))
                input += "\t"+typed.dropFirst(prefix.count)
            }
            print(input,word,preview.dropFirst().first ?? "_",reversible,separator:"\t")
        }
        func report(_ label:String, _ durations:inout [UInt64]) {
            guard !durations.isEmpty else { return }
            durations.sort()
            let ms = [0.5,0.95,0.99].map { Double(durations[Int(Double(durations.count)*$0)]) / 1e6 }
            FileHandle.standardError.write(Data("\(label) ms p50 p95 p99 \(ms)\n".utf8))
        }
        report("Letter",&letterTimes)
        report("Last tap",&lastTapTimes)
        report("Space",&durations)
    }
}
