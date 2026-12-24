import Foundation

// Every trial starts a new field. Never tell the editor which of its
// suggestions is correct or feed a target gesture during the typing phase.
@main struct RepeatedReplay {
    static func main() {
        let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        editor.capitalize = false
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { if !text.isEmpty { text.removeLast() } }
        editor.refresh()
        let timeout = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        let once = CommandLine.arguments.contains("--once")
        var name = ""
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let word = String(f[0]), group = String(f[6])
            if group == "correct" { name = word; continue }
            editor.endSession()
            editor.resetTypingHabits()
            text = ""
            editor.refresh()
            let prefix = once ? name+" " : name+" "+name+" "
            for c in prefix { editor.tap(String(c)) }
            let literal = text == prefix
            let xy = f[3].split(separator:" ").map { Double($0)! }
            let times = f[4].split(separator:" ").map { Double($0)! }
            let duration = Double(f[2])!
            var path = [Point](), motion = SwipeMotion()
            for i in times.indices {
                let p = Point(xy[2*i],xy[2*i+1])
                if i > 0 && i+1 < times.count {
                    let previous = path.last!
                    if hypot((p.x-previous.x)*44,(p.y-previous.y)*56) < 1 { continue }
                    motion.observe(start:path[0],point:p,at:times[i])
                }
                path.append(p)
            }
            let accepted = SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:false,
                movingFor:motion.movingTime(until:duration),times:motion.times)
            let start = DispatchTime.now().uptimeNanoseconds
            if accepted { editor.swipe(path,fallback:String(word.prefix(1))) }
            let ns = DispatchTime.now().uptimeNanoseconds-start
            let choices = accepted ? editor.options.map { $0.lowercased() } : []
            let top = accepted ? text.split(separator:" ").last?.lowercased() ?? "_" : "_"
            print(group,name,word,literal,top,choices.joined(separator:","),ns,separator:"\t")
        }
    }
}
