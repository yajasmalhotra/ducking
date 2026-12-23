import Foundation

// End-to-end feedback replay. Only tap an offered repair when it matches
// the preassigned intent. Never hand a target to the learning code directly.
@main struct TurnPhrases {
    static func main() {
        let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        var text = ""
        editor.capitalize = false
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        editor.refresh()
        let deadline = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        var session = "", accepted = 0
        while let line = readLine() {
            let fields = line.split(separator:"\t")
            let id = String(fields[0]), prefix = String(fields[1]), target = String(fields[2])
            let role = String(fields[3]), next = String(fields[6])
            if id != session {
                session = id
                editor.resetPreferences()
                editor.resetTypingHabits()
                accepted = 0
            }
            editor.endSession()
            text = ""
            editor.refresh()
            for key in prefix+" " { editor.tap(String(key)) }
            func stroke(_ index:Int) -> Bool {
                let xy = fields[index+1].split(separator:" ").map { Double($0)! }
                let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
                guard SwipeSensitivity.balanced.accepts(path,duration:Double(fields[index])!,midWord:false) else { return false }
                editor.swipe(path,fallback:"x")
                return true
            }
            let first = stroke(4)
            let initial = text == prefix+" "+target+" "
            let second = first && stroke(7)
            let goal = target+" "+next
            let correct = second && text == prefix+" "+goal+" "
            let repair = second && !correct && editor.options.first == goal
            if role == "teach", repair, accepted < 3 {
                editor.choose(goal)
                precondition(text == prefix+" "+goal+" ")
                accepted += 1
            }
            if role == "future" || role == "control" {
                print(id,prefix,target,next,role,accepted,initial,correct,repair,separator:"\t")
            }
        }
    }
}
