import Foundation

// Replay isolated lowercase words through the editor, including the tap
// preview, Space, immediate Delete and the user's second Space. The target
// column never enters the editor. Earlier context is read-only host text.
@main struct SpaceReplay {
    static func main() {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let editor = Typing(url:url,defaults:nil)
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        let sentence = CommandLine.arguments.contains("--sentence")
        let manual = CommandLine.arguments.contains("--manual")
        precondition(!sentence || !manual)
        editor.capitalize = sentence
        var settings = Preferences()
        settings.learnFromTyping = false
        editor.apply(settings)
        editor.refresh()
        let timeout = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        var clock = 100.0
        while let line = readLine() {
            let f = line.split(separator:"\t").map(String.init)
            let raw = f[2], prefix = f[3] == "_" ? "" : f[3]+" "
            if sentence || manual { precondition(prefix.isEmpty) }
            let letters = Array(raw)
            precondition(letters.allSatisfy { Layout.centers[$0] != nil })
            editor.endSession()
            editor.resetTouchLearning()
            text = prefix
            editor.resetPreferences()
            if manual { editor.toggleShift(now:clock) }
            precondition(editor.shift == (sentence || manual))
            let points = f.count == 5 ? f[4].split(separator:",").map { Double($0)! } : []
            precondition(points.isEmpty || points.count == letters.count*2)
            for (i,c) in letters.enumerated() {
                let p = points.isEmpty ? Layout.centers[c]! : Point(points[2*i],points[2*i+1])
                clock += 0.09
                editor.tap(String(c),at:p,now:clock)
            }
            let preview = editor.displayedOptions
            let typed = text
            clock += 0.10
            editor.tap(" ",now:clock)
            precondition(text.hasPrefix(prefix) && text.last == " ")
            let word = String(text.dropFirst(prefix.count).dropLast())
            var reversible = true
            if text != typed+" " {
                editor.backspace()
                reversible = text == typed
                clock += 0.50
                editor.tap(" ",now:clock)
                reversible = reversible && text == typed+" "
            }
            print(line,word,preview.dropFirst().first ?? "_",reversible,separator:"\t")
        }
    }
}
