import Foundation

// Drive the same editor as the extension, without feeding it the expected
// swipe result. Keep learned state and automatic capitalization out of trials.
@main struct MixedReplay {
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
        let verbose = CommandLine.arguments.contains("--rows")
        let paired = CommandLine.arguments.contains("--pairs")
        var previousMotion: [String] = [], previousSuccess = false, bothCorrect = 0
        var total = 0, rejected = 0, correct = 0, recovered = 0, other = 0, premature = 0
        var early = 0, misleading = 0, againstCorrect = 0
        var times = [Double]()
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
            var success = false
            // Keep both rows of every pair in the denominator, even
            // when the first or second gesture was rejected.
            defer {
                if paired {
                    let motion = f[2...4].map(String.init)
                    if total % 2 == 1 {
                        previousMotion = motion
                        previousSuccess = success
                    } else {
                        precondition(motion == previousMotion)
                        if previousSuccess && success { bothCorrect += 1 }
                    }
                }
            }
            guard let path = gesture(2) else { rejected += 1; continue }
            editor.endSession()
            text = prefix.isEmpty ? "" : prefix+" "
            editor.refresh(external:true)
            editor.swipe(path,fallback:"_")
            let first = text.split(separator:" ").last?.lowercased() ?? "_"
            let intended = target+" "+right
            var partial = false, preview:String?
            func offer(_ tail:String) -> String? {
                guard let label = editor.displayedOptions.first(where:{ $0.hasSuffix(" "+tail) }),
                      label.split(separator:" ").count == 2,
                      label.split(separator:" ").first?.lowercased() != first else { return nil }
                return label.lowercased()
            }
            if f.count == 9 {
                guard let end = gesture(6) else { rejected += 1; continue }
                editor.swipe(end,fallback:"_")
            } else {
                var tail = ""
                for c in right {
                    tail.append(c)
                    let start = DispatchTime.now().uptimeNanoseconds
                    editor.tap(String(c))
                    times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                    preview = offer(tail)
                    if tail != right && preview != nil { partial = true }
                }
                if partial { premature += 1 }
                if let preview {
                    if preview == intended { early += 1 } else { misleading += 1 }
                }
                editor.tap(" ")
            }
            let after = offer(right)
            let good = text.lowercased() == (prefix.isEmpty ? "" : prefix+" ")+intended+" "
            if good { correct += 1; success = true }
            if let after {
                if after == intended {
                    let label = editor.displayedOptions.first { $0.lowercased() == after }!
                    editor.choose(label)
                    precondition(editor.canUndo && text.lowercased() == (prefix.isEmpty ? "" : prefix+" ")+intended+" ")
                    recovered += 1
                    success = true
                } else { other += 1 }
                if good { againstCorrect += 1 }
            }
            if verbose {
                print(prefix,target,right,first,preview ?? "_",after ?? "_",partial,separator:"\t")
            }
        }
        if paired {
            precondition(total % 2 == 0)
            print("both phrases within one tap",bothCorrect,"of",total/2)
        }
        print("total",total,"rejected",rejected,"correct",correct,"recoverable",recovered,
              "other",other,"offered against correct",againstCorrect)
        print("before space",early,"other",misleading,"partial previews",premature)
        times.sort()
        if !times.isEmpty { print("Tap ms p50",times[times.count/2],"p95",times[times.count*95/100]) }
    }
}
