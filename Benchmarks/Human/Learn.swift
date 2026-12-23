import Foundation

// Reset between cases. Teach one explicit selection, then replay the
// gesture, a small perturbation, and a clean sweep for the original guess.
@main struct Learn {
    struct Metrics {
        var trials = 0, same = 0, near = 0, nearBefore = 0
        var control = 0, controlLost = 0, other = 0, otherLost = 0
        var next = 0, gained = 0, lost = 0, casual = 0, casualLost = 0
    }

    static func main() throws {
        let file = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:file,encoding:.utf8),directory:file.deletingLastPathComponent())
        var results = [String:Metrics]()
        var times = [Double]()
        var last = [String:EditMemory]()
        let consecutive = CommandLine.arguments.contains("--consecutive")
        var lineIndex = 0
        func signature(_ word:String) -> [Point] {
            Layout.path(word).reduce(into:[]) { if $0.last != $1 { $0.append($1) } }
        }
        while let line = readLine() {
            lineIndex += 1
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let word = String(f[0]), prefix = f[1].split(separator:" ").map(String.init)
            let xy = f[3].split(separator:" ").map { Double($0)! }
            let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
            guard SwipeSensitivity.balanced.accepts(path,duration:Double(f[2])!,midWord:false) else { continue }
            let group = word.utf8.count <= 3 ? "short" : "longer"
            let labels = ["all",group] + (["ig","idk","if","hi"].contains(word) ? [word] : [])
            func choices(_ sample:[Point], _ memory:EditMemory? = nil, after context:[String]? = nil) -> [String] {
                let p = context ?? prefix
                return model.swipe(sample,after:p.last ?? "",memory:memory,phrasePrefix:p).map { $0.lowercased() }
            }
            let initial = choices(path)
            let key = prefix.joined(separator:" ")+"|"+word
            if consecutive, let memory = last.removeValue(forKey:key) {
                let saved = choices(path,memory).first == word, base = initial.first == word
                for label in labels {
                    results[label,default:Metrics()].next += 1
                    if saved && !base { results[label]!.gained += 1 }
                    if !saved && base { results[label]!.lost += 1 }
                }
            }
            guard let rejected = initial.first, rejected != word, initial.contains(word),
                  signature(word) != signature(rejected) else { continue }
            var memory = EditMemory(nil)
            #if DUCKING_BASELINE
            memory.teachSwipe(Predictor.sample(path),from:rejected,to:word)
            #else
            memory.teachSwipe(Predictor.sample(path),from:rejected,to:word,prefix:prefix)
            #endif
            if consecutive { last[key] = memory }
            let same = choices(path,memory).first == word
            let neighbor = path.enumerated().map { index,pt in
                let phase = Double(index)/Double(path.count-1) + Double(lineIndex)
                return Point(pt.x + 0.095*cos(phase), pt.y + 0.085*sin(phase))
            }
            let nearBefore = choices(neighbor).first == word
            let start = DispatchTime.now().uptimeNanoseconds
            let near = choices(neighbor,memory).first == word
            times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
            let clear = Layout.path(rejected)
            let control = choices(clear).first == rejected
            let controlLost = control && choices(clear,memory).first != rejected
            // A separate noisy swipe for the rejected spelling, in the
            // same phrase. Include some off-center turns at normal speed.
            let casualPath = Predictor.sample(clear).enumerated().map { index,pt in
                let phase = Double(index)*0.21+Double(lineIndex)*1.617
                return Point(pt.x+0.21*cos(phase),pt.y+0.15*sin(phase*1.2))
            }
            let casual = choices(casualPath).first == rejected
            let casualLost = casual && choices(casualPath,memory).first != rejected
            let other = !prefix.isEmpty && choices(path,after:["different","sentence"]).first == rejected
            let otherLost = other && choices(path,memory,after:["different","sentence"]).first != rejected
            for label in labels {
                var m = results[label,default:Metrics()]
                m.trials += 1
                if same { m.same += 1 }
                if nearBefore { m.nearBefore += 1 }
                if near { m.near += 1 }
                if control { m.control += 1 }
                if controlLost { m.controlLost += 1 }
                if casual { m.casual += 1 }
                if casualLost { m.casualLost += 1 }
                if other { m.other += 1 }
                if otherLost { m.otherLost += 1 }
                results[label] = m
            }
        }
        for label in results.keys.sorted() {
            let m = results[label]!
            print(label,"cases",m.trials,"same",m.same,"near",m.nearBefore,"→",m.near,
                  "clean changed",m.controlLost,"of",m.control,"other changed",m.otherLost,"of",m.other,
                  "casual changed",m.casualLost,"of",m.casual,
                  "next gains/losses",m.gained,m.lost,"of",m.next)
        }
        times.sort()
        if !times.isEmpty { print("p95 ms",times[times.count*95/100]) }
    }
}
