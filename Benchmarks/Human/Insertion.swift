import Foundation

// Drive the same editor as the extension, without feeding it the expected
// swipe result. Keep learned state and automatic capitalization out of trials.
@main struct InsertionReplay {
    static func main() {
        let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        editor.capitalize = false
        var settings = Preferences()
        settings.learnFromTyping = false
        settings.learnSwipes = false
        editor.apply(settings)
        let deadline = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        var total = 0, rejected = 0, first = 0, after = 0, wins = 0, losses = 0
        var fallback = 0, spaced = 0, both = 0, lastHit = false, pairs = 0, lastMotion = ""
        let rows = CommandLine.arguments.contains("--rows")
        let paired = CommandLine.arguments.contains("--pairs")
        var suffix = ""
        editor.afterCursor = { suffix }
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let target = String(f[0]), prefix = String(f[1]), right = String(f[5])
            func gesture(_ offset:Int) -> [Point]? {
                let duration = Double(f[offset])!
                let xy = f[offset+1].split(separator:" ").map { Double($0)! }
                let t = f[offset+2].split(separator:" ").map { Double($0)! }
                var path = [Point](), motion = SwipeMotion()
                for i in t.indices {
                    let p = Point(xy[2*i],xy[2*i+1])
                    if i > 0 && i+1 < t.count {
                        let last = path.last!
                        if hypot((p.x-last.x)*44,(p.y-last.y)*56) < 1 { continue }
                        motion.observe(start:path[0],point:p,at:t[i])
                    }
                    path.append(p)
                }
                guard SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:false,
                      movingFor:motion.movingTime(until:duration),times:motion.times) else { return nil }
                return path
            }
            total += 1
            let before = prefix.isEmpty ? "" : prefix+" "
            let path = gesture(2)
            func insert(_ tail:String) -> (String,[String]) {
                editor.endSession()
                text = before
                suffix = tail
                editor.refresh()
                if let path { editor.swipe(path,fallback:"?") }
                return (String(text.dropFirst(before.count)),editor.options)
            }
            let baseline = insert("")
            let current = insert(right)
            let existingSpace = insert(" "+right)
            if path == nil { rejected += 1 }
            let was = baseline.0.lowercased() == target+" "
            let now = current.0.lowercased() == target+" "
            if was { first += 1 }
            if now { after += 1 }
            if now && !was { wins += 1 }
            if was && !now { losses += 1 }
            if path != nil && baseline.0 == "?" {
                precondition(current.0 == "?" && existingSpace.0 == "?")
                fallback += 1
            } else if path != nil {
                guard existingSpace.0+" " == current.0 && existingSpace.1 == current.1 else {
                    fatalError("Spacing at row \(total) \(existingSpace) vs \(current)")
                }
                if current.0 != baseline.0 && !baseline.0.isEmpty {
                    guard current.1.contains(String(baseline.0.dropLast())) else {
                        fatalError("Lost alternative at row \(total) \(baseline) vs \(current)")
                    }
                }
                spaced += 1
            }
            if paired && total.isMultiple(of:2) {
                precondition(lastMotion == f[3])
                pairs += 1
                if lastHit && now { both += 1 }
            }
            lastMotion = String(f[3])
            lastHit = now
            if rows && was != now { print(target, prefix, right, baseline.0, current.0,separator:"\t") }
        }
        print("attempts",total,"rejected",rejected,"fallback",fallback,"before",first,"after",after,
              "wins",wins,"losses",losses,"spacing checks",spaced)
        if paired { print("both correct",both,"of",pairs) }
    }
}
