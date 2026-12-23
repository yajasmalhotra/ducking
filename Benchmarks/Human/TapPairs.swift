import Foundation

// The editor receives only the literal keys, simulated locations and
// preceding context. The expected text is used solely to score its output.
@main struct TapPairs {
    static func main() {
        let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        editor.capitalize = false
        var prefs = Preferences()
        prefs.learnFromTyping = false
        prefs.learnSwipes = false
        editor.apply(prefs)
        let deadline = Date().addingTimeInterval(15)
        while editor.options.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        let exact = CommandLine.arguments.contains("--center")
        let verbose = CommandLine.arguments.contains("--rows")
        var totals = [String:Int](), times = [Double]()
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
            let left = f[0], target = f[1], right = f[2], raw = f[3], near = f[4], group = f[6]
            let shift = exact ? 0 : Double(f[5])!
            editor.endSession()
            editor.resetTouchLearning()
            text = ""
            editor.refresh(external:true)
            var clock = 1.0
            func tap(_ c:Character,_ p:Point? = nil) {
                let start = DispatchTime.now().uptimeNanoseconds
                editor.tap(String(c),at:p,fixedTarget:true,now:clock)
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                clock += 0.09
            }
            let prefix = left.isEmpty ? "" : left+" "
            for c in prefix { tap(c) }
            for (a,b) in zip(raw,near) {
                let x = Layout.centers[a]!, y = Layout.centers[b]!
                tap(a,Point(x.x+shift*(y.x-x.x),x.y+shift*(y.y-x.y)))
            }
            tap(" ")
            func offer(_ tail:String) -> String? {
                editor.displayedOptions.first { label in
                    let words = label.lowercased().split(separator:" ")
                    return words.count >= 2 && words[words.count-1] == tail && words[words.count-2] != raw
                }
            }
            var partial = false, tail = ""
            for c in right {
                tail.append(c)
                tap(c)
                if tail != right && offer(tail) != nil { partial = true }
            }
            let early = offer(right)
            tap(" ")
            let after = offer(right)
            let literal = prefix+raw+" "+right+" "
            let expected = prefix+target+" "+right+" "
            func score(_ label:String?) -> String {
                guard let label else { return "none" }
                return label.lowercased() == target+" "+right || label.lowercased()+" " == expected ? "hit" : "wrong"
            }
            totals[group,default:0] += 1
            if partial { totals[group+" partial",default:0] += 1 }
            if text != literal { totals[group+" auto",default:0] += 1 }
            totals[group+" early "+score(early),default:0] += 1
            totals[group+" after "+score(after),default:0] += 1
            if verbose { print(group,left,raw,target,right,early ?? "_",after ?? "_",text,separator:"\t") }
            if let after, score(after) == "hit", text == literal {
                editor.choose(after)
                precondition(text.lowercased() == expected && editor.canUndo)
            }
        }
        for key in totals.keys.sorted() { print(key,totals[key]!) }
        times.sort()
        if !times.isEmpty { print("tap ms p50",times[times.count/2],"p95",times[times.count*95/100]) }
    }
}
