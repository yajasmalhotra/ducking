import Foundation

private struct Count {
    var total = 0, first = 0, top3 = 0, rejected = 0
    mutating func add(_ target:String, _ words:[String], accepted:Bool) {
        total += 1
        if words.first == target { first += 1 }
        if words.contains(target) { top3 += 1 }
        if !accepted { rejected += 1 }
    }
}

@main struct Replay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var groups = [String:Count](), latencies = [Double]()
        let diagnostic = CommandLine.arguments.contains("--errors")
        let context = !CommandLine.arguments.contains("--no-context")
        var misses = [String:Int]()
        while let line = readLine() {
            let fields = line.split(separator:"\t", omittingEmptySubsequences:false)
            let target = String(fields[0])
            let prefix = context ? fields[1].split(separator:" ").map(String.init) : []
            let xy = fields[3].split(separator:" ").map { Double($0)! }
            let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
            let accepted = SwipeSensitivity.balanced.accepts(path,duration:Double(fields[2])!,midWord:false)
            let start = DispatchTime.now().uptimeNanoseconds
            let words = accepted ? model.swipe(path,after:prefix.last ?? "",phrasePrefix:prefix) : []
            if accepted { latencies.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6) }
            let choices = words.map { $0.lowercased() }
            let n = Layout.path(target).count
            let size = n <= 3 ? "short" : n <= 6 ? "medium" : "long"
            let known = model.recognizes(target) ? "known" : "unknown"
            for key in ["all",size,known,size+"-"+known] {
                groups[key,default:Count()].add(target,choices,accepted:accepted)
            }
            if diagnostic && choices.first != target {
                let guess = accepted ? choices.first ?? "(empty)" : "(rejected)"
                misses["\(known) \(target) → \(guess)",default:0] += 1
            }
        }
        for key in groups.keys.sorted() {
            let g = groups[key]!
            print(key,"first",g.first,"of",g.total,String(format:"%.2f%%",100*Double(g.first)/Double(g.total)),
                  "top3",g.top3,"rejected",g.rejected)
        }
        latencies.sort()
        if !latencies.isEmpty { print("Decoder p95 ms",latencies[latencies.count*95/100]) }
        for entry in misses.sorted(by:{ $0.value > $1.value }).prefix(50) {
            print(entry.value, entry.key)
        }
    }
}
