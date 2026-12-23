import Foundation

// Predict each token before learning it. Feed only contiguous recognized
// taps into the same bounded model used by the keyboard.
@main struct HabitsReplay {
    static func main() throws {
        let file = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:file,encoding:.utf8),directory:file.deletingLastPathComponent())
        var habits = TypingHabits(nil)
        var trials = 0, shown = 0, right = 0, gains = 0, losses = 0, extra = 0, missed = 0
        var multi = 0, multiCorrect = 0, saved = 0
        var times = [Double]()
        var changes = [String]()
        let verbose = CommandLine.arguments.contains("--show")
        let clock = { DispatchTime.now().uptimeNanoseconds }
        while let line = readLine() {
            let tokens = line.lowercased().split(separator:" ").map(String.init)
            var cue = [String]()
            var guess:TypingHabits.Ending?
            for (i,word) in tokens.enumerated() {
                if let previous = cue.last {
                    trials += 1
                    if let guess {
                        shown += 1
                        let usual = model.suggest("",after:previous,phrasePrefix:cue).map { $0.lowercased() }
                        let hit = guess.word == word
                        let singleCorrect = usual.first == word
                        if hit { right += 1 }
                        if hit && !singleCorrect { gains += 1 }
                        if !hit && singleCorrect { losses += 1 }
                        let rest = usual.filter { $0 != guess.word }
                        let slots = [guess.word] + rest.prefix(guess.second == nil ? 2 : 1)
                        if slots.contains(word) && !usual.contains(word) { extra += 1 }
                        if !slots.contains(word) && usual.contains(word) { missed += 1 }
                        if let second = guess.second {
                            multi += 1
                            if hit && i+1 < tokens.count && second == tokens[i+1] {
                                multiCorrect += 1
                                saved += second.count+1
                            }
                        }
                        if verbose && changes.count < 10 {
                            changes.append("\(cue.joined(separator:" ")) → \(guess.word) \(guess.second ?? "") expected \(word)")
                        }
                    }
                }
                guard word.count <= 24, word.utf8.allSatisfy({ (97...122).contains($0) }),
                      model.recognizes(word) else { cue = []; continue }
                cue.append(word)
                let start = clock()
                guess = habits.ending(after:cue)
                times.append(Double(clock()-start)/1e6)
                habits.record(cue)
                cue = Array(cue.suffix(2))
            }
        }
        print("eligible",trials,"offered",shown,"next correct",right,"first gained/lost",gains,losses,"three gained/lost",extra,missed)
        print("two words",multiCorrect,"of",multi,"second word characters",saved)
        times.sort()
        if !times.isEmpty { print("ending p95 ms",times[times.count*95/100],"max",times.last!) }
        let start = clock()
        let words = habits.frequentWords(in:model.habitVocabulary())
        print("vocabulary ms",Double(clock()-start)/1e6,"candidates",words.count)
        for item in changes { print(item) }
    }
}
