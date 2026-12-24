import Foundation

// Feed the same close candidates and fixed continuation to both reviewers.
// Targets are used only to generate the input stroke and score the result.
@main struct WindowReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let seed = CommandLine.arguments.contains("--fresh") ? 71359 : 13049
        let timing = CommandLine.arguments.contains("--timing")
        var times = [UInt64]()
        var index = 0
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let prefix = f[1].split(separator:" ").map(String.init)
            let right = f[2].split(separator:" ").map(String.init)
            if CommandLine.arguments.contains("--capture") {
                index += 1
                let (path,duration) = ThumbReplay.trace(String(f[0]),seed:index*137+seed)
                let phase = Double(index)*2.39996+Double(seed-13049)
                let shifted = path.map { Point($0.x+0.54*sin(phase),$0.y+0.45*cos(phase*1.33)) }
                guard SwipeSensitivity.balanced.accepts(shifted,duration:duration,midWord:false) else { continue }
                var close = 1
                let hits = model.swipe(shifted,after:prefix.last ?? "",phrasePrefix:prefix,closeMatches:{ close=$0 })
                let row = model.reviewChoices(hits,close:close)
                if row.count > 1 { print(line,row.joined(separator:","),separator:"\t") }
            } else {
                let row = f[3].split(separator:",").map(String.init)
                let prior = model.readings([row]+right.prefix(2).map { [$0] },prefix:prefix).first
                let previous = (prior?.gain ?? 0) > 0.75 ? prior!.text.components(separatedBy:" ")[0] : "_"
                let start = timing ? DispatchTime.now().uptimeNanoseconds : 0
                let offer = previous == "_" ? model.lateReading(row,left:prefix,right:right)?.components(separatedBy:" ")[0] ?? "_" : "_"
                if timing {
                    if previous == "_" { times.append(DispatchTime.now().uptimeNanoseconds-start) }
                } else {
                    print(line,previous,offer,separator:"\t")
                }
            }
        }
        if !times.isEmpty {
            times.sort()
            print("Calls",times.count,"median and p95 ns",times[times.count/2],times[times.count*95/100])
        }
    }
}
