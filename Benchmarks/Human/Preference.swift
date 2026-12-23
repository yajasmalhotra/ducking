import Foundation

// Compare repeated phrases with changed endings using identical histories.
// No target or test result is written to the profile during evaluation.
@main struct PreferenceReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let cold = CommandLine.arguments.contains("--cold")
        var history = TypingHabits(nil), session = ""
        var times = [Double](), skipped = Set<String>()
        var results = [String:(total:Int,correct:Int,offered:Int)]()
        let verbose = CommandLine.arguments.contains("--rows")
        let paired = CommandLine.arguments.contains("--capture-review-pairs")
        let capture = paired || CommandLine.arguments.contains("--capture-review")
        while let row = readLine() {
            let f = row.split(separator:"\t",omittingEmptySubsequences:false)
            // A public prompt can itself be the word “learn”.
            if f.count == 3 && f[0] == "learn" {
                if session != f[1] {
                    session = String(f[1])
                    history = TypingHabits(nil)
                }
                if cold { continue }
                var window = [String]()
                for word in f[2].split(separator:" ").map(String.init) {
                    guard word.count <= 24, model.recognizes(word),
                          word.utf8.allSatisfy({ (97...122).contains($0) }) else {
                        skipped.insert(word)
                        window = []
                        continue
                    }
                    window.append(word)
                    history.record(window)
                }
                continue
            }
            let word = String(f[0]), prefix = f[1].split(separator:" ").map(String.init)
            let kind = String(f[5])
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
            let start = DispatchTime.now().uptimeNanoseconds
            var close = 1
            let choices = ok ? model.swipe(path,after:prefix.last ?? "",habits:history,phrasePrefix:prefix,
                                            closeMatches:capture ? { close = $0 } : nil) : []
            if capture {
                print(word,prefix.joined(separator:" "),(paired ? model.reviewChoices(choices,close:close) : Array(choices.prefix(close))).joined(separator:","),separator:"\t")
                continue
            }
            if ok { times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6) }
            let words = choices.map { $0.lowercased() }
            if verbose { print(kind,word,prefix.joined(separator:" "),words.first ?? "_",words.dropFirst().joined(separator:","),separator:"\t") }
            var result = results[kind] ?? (0,0,0)
            result.total += 1
            if words.first == word { result.correct += 1 }
            if words.contains(word) { result.offered += 1 }
            results[kind] = result
        }
        for (kind,r) in results.sorted(by:{$0.key < $1.key}) {
            print(kind,"correct",r.correct,"top3",r.offered,"out of",r.total)
        }
        if !skipped.isEmpty { print("Unlearnable words",skipped.sorted()) }
        times.sort()
        if !times.isEmpty { print("Decoder ms p50",times[times.count/2],"p95",times[times.count*95/100]) }
    }
}
