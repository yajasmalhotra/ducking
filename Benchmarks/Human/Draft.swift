import Foundation

// Simulate one fresh field per correction. The decoder sees a target
// spelling only when the user supplies it as a correction.
@main struct DraftReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let typed = CommandLine.arguments.contains("--typed")
        var draft = Predictor.DraftSwipes()
        var learned = false, accepted = 0, attempts = 0, unknown = false
        var totals = [String:[Int]](), times = [Double]()
        while let row = readLine() {
            let f = row.split(separator:"\t",omittingEmptySubsequences:false)
            let word = String(f[0]), prefix = f[1].split(separator:" ").map(String.init), kind = String(f[6])
            let xy = f[3].split(separator:" ").map { Double($0)! }
            let t = f[4].split(separator:" ").map { Double($0)! }
            let duration = Double(f[2])!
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
            let ok = SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:false,
                movingFor:motion.movingTime(until:duration),times:motion.times)
            if kind == "correct" { unknown = !model.recognizes(word) }
            guard unknown else { continue }
            if kind == "correct" && typed {
                draft = Predictor.DraftSwipes()
                attempts += 1
                learned = draft.confirm(word)
                if learned { accepted += 1 }
                continue
            }
            let choices = ok ? model.swipe(path,after:prefix.last ?? "",phrasePrefix:prefix) : []
            let trail = Predictor.sample(path)
            if kind == "correct" {
                draft = Predictor.DraftSwipes()
                attempts += 1
                learned = !choices.isEmpty &&
                    draft.teach(word,rejected:choices[0],trail:trail)
                if learned { accepted += 1 }
                else if CommandLine.arguments.contains("--rows") {
                    print("skipped",word,choices.first ?? "_",model.recognizes(word))
                }
                continue
            }
            let start = DispatchTime.now().uptimeNanoseconds
            let ranked = ok ? draft.rank(choices,points:path,trail:trail,model:model) : choices
            if learned { times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6) }
            let old = choices.map { $0.lowercased() }, new = ranked.map { $0.lowercased() }
            let flags = [true,old.first == word,new.first == word,old.contains(word),new.contains(word),
                         old.first == word && new.first != word,old.contains(word) && !new.contains(word)]
            for (i,v) in flags.enumerated() where v {
                totals[kind,default:[Int](repeating:0,count:flags.count)][i] += 1
            }
            if CommandLine.arguments.contains("--rows") {
                print(kind,word,old.first ?? "_",new.first ?? "_",learned,new.contains(word))
            }
        }
        print("Accepted",accepted,"of",attempts)
        print("group trials before after offeredBefore offeredAfter firstLosses offeredLosses")
        for (k,row) in totals.sorted(by:{$0.key < $1.key}) { print(k,row) }
        times.sort()
        if !times.isEmpty { print("Rank ms p50",times[times.count/2],"p95",times[times.count*95/100]) }
    }
}
