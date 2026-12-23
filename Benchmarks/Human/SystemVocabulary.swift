import Foundation

// Synthetic entries only. Never log vocabulary from a device.
@main struct VocabularyReplay {
    static func main() {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let t = Typing(url:url,defaults:nil)
        var text = ""
        t.context = { text }
        t.insert = { text += $0 }
        t.erase = { if !text.isEmpty { text.removeLast() } }
        var preferences = Preferences()
        preferences.learnFromTyping = false
        t.apply(preferences)
        let deadline = Date().addingTimeInterval(10)
        while t.options.isEmpty && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
        precondition(!t.options.isEmpty)
        let samples = ["yeah ig","what if","hello there","deploy the subagent","ill be there in five",
                       "lets meet tomorrow","my idk","that keyboard","see you soon","log in","turn on"]
        var entries = [(String,String)]()
        for i in 0..<12000 {
            let name = "TestSpelling"+String(i)
            entries.append((name,name))
        }
        for i in 0..<200 { entries.append(("zz"+String(i),"Synthetic phrase "+String(i))) }
        let start = DispatchTime.now().uptimeNanoseconds
        let populated = SystemVocabulary(entries)
        print("Index ms",Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
        let empty = SystemVocabulary()
        var results = [[Double](),[Double]()]
        var reference = [String]()
        for round in 0..<10 {
            for variant in (round.isMultiple(of:2) ? [0,1] : [1,0]) {
                t.systemVocabulary = variant == 0 ? empty : populated
                var actual = [String]()
                for line in samples {
                    t.endSession()
                    text = ""
                    t.refresh()
                    for c in line {
                        let start = DispatchTime.now().uptimeNanoseconds
                        t.tap(String(c))
                        let words = t.displayedOptions
                        let highlight = t.highlightedOption
                        let literal = t.literal
                        let elapsed = DispatchTime.now().uptimeNanoseconds-start
                        if round > 0 { results[variant].append(Double(elapsed)/1e3) }
                        actual += [text,highlight ?? "",literal ?? ""] + words
                    }
                }
                if variant == 0 && round == 0 { reference = actual }
                precondition(actual == reference,"Unrelated entries changed a prediction")
            }
        }
        for (variant,values) in results.enumerated() {
            let sorted = values.sorted()
            print("Entries",variant * entries.count,"taps",values.count,"median us",sorted[values.count/2],
                  "p95 us",sorted[values.count*95/100])
        }
        t.systemVocabulary = populated
        for i in 0..<200 {
            t.endSession()
            text = ""
            t.refresh()
            for c in "zz"+String(i) { t.tap(String(c)) }
            guard let offer = t.systemOffer else { preconditionFailure("Missing shortcut") }
            let original = text
            t.chooseSystem(offer,keepLiteral:false)
            precondition(text == "Synthetic phrase "+String(i)+" " && t.undoLast() && text == original)
        }
        print("Verified 200 substitutions and reversals")
    }
}
