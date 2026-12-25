import Foundation

// Replay a fixed typing sequence. Time just the data requested by the
// suggestion buttons. Keep model startup, editing and trace output separate.
@main struct SuggestionTiming {
    typealias Fields = (words:[String],literal:String?,highlight:String?,offer:Typing.SystemOffer?)

    static func read(_ editor:Typing) -> Fields {
        #if LEGACY_ROW
        let words = editor.displayedOptions
        let offer = editor.systemOffer ?? editor.systemCompletion
        return (words,editor.literal,editor.highlightedOption,offer)
        #else
        let row = editor.suggestionRow
        return (row.words,row.literal,row.highlighted,row.offer)
        #endif
    }

    static func main() {
        let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        var host = ""
        editor.context = { host }
        editor.insert = { host += $0 }
        editor.erase = { if !host.isEmpty { host.removeLast() } }
        editor.apply(Preferences())
        editor.refresh()
        let deadline = Date().addingTimeInterval(8)
        while editor.options.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        editor.systemVocabulary = SystemVocabulary([
            ("ig","Instagram"),("omw","On my way"),("","Patchpilot"),("","Zoëline")
        ])
        let drafts = ["hello","hellp","subagent","omw","ig","patchp","zoel","didn","idk",
                      "the","how are you","nice to meet you","they","we","always","tonigjt",
                      "doesnt","pretty","running","time","email","WIP","happy birth","good morning"]
        var times = [Double](), checksum = 0
        let trace = CommandLine.arguments.contains("--trace")
        let repeats = 500
        for word in drafts {
            editor.endSession()
            host = ""
            editor.refresh()
            for c in word {
                editor.tap(String(c))
                if trace {
                    let row = read(editor)
                    print(row.words,[row.literal,row.highlight,row.offer?.trigger,row.offer?.output])
                    continue
                }
                let start = DispatchTime.now().uptimeNanoseconds
                for _ in 0..<repeats {
                    let row = read(editor)
                    checksum += row.words.count + (row.offer?.output.utf8.count ?? 0)
                    checksum += (row.literal?.utf8.count ?? 0) + (row.highlight?.utf8.count ?? 0)
                }
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/Double(repeats))
            }
        }
        if trace { return }
        times.sort()
        print("states",times.count,"checksum",checksum,"ns per row p50",times[times.count/2],
              "p95",times[times.count*95/100])
    }
}
