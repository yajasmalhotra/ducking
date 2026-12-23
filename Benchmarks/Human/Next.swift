import Foundation

// The target stays outside the predictor. Compare the three raw word
// slots before casing, phrase completions or personal words are applied.
@main struct Next {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var total = 0, first = 0, three = 0, times = [Double]()
        var cache = [String:[String]]()
        while let line = readLine() {
            let parts = line.split(separator:"\t",omittingEmptySubsequences:false)
            guard parts.count >= 2 else { continue }
            let target = String(parts[0]), text = String(parts[1])
            let prefix = text.split(separator:" ").map(String.init)
            guard let previous = prefix.last else { continue }
            if cache[text] == nil {
                let start = DispatchTime.now().uptimeNanoseconds
                #if DUCKING_BASELINE
                let choices = model.suggest("",after:previous)
                #else
                let choices = model.suggest("",after:previous,phrasePrefix:prefix)
                #endif
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                cache[text] = choices.map { $0.lowercased() }
                if CommandLine.arguments.contains("--show") { print(text,"→",choices) }
            }
            total += 1
            if cache[text]?.first == target { first += 1 }
            if cache[text]?.contains(target) == true { three += 1 }
        }
        times.sort()
        print("first", first, "top3", three, "total", total, "distinct prefixes",cache.count)
        if !times.isEmpty { print("p95 ms",times[times.count*95/100]) }
    }
}
