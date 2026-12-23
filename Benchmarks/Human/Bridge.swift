import Foundation

// Decode the following gesture against the actual winner, never the target.
@main struct BridgeReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var total = 0, correct = 0, recovered = 0, wrong = 0, both = 0, regressions = 0
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let (left,target,right) = (String(f[0]),String(f[1]),String(f[2]))
            func path(_ index:Int) -> [Point] {
                let xy = f[index+1].split(separator:" ").map { Double($0)! }
                let points = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
                let ok = SwipeSensitivity.balanced.accepts(points,duration:Double(f[index])!,midWord:false)
                return ok ? points : []
            }
            let trace = path(3)
            let matches = model.swipe(trace,after:left,phrasePrefix:[left])
            let first = matches.first ?? "_"
            let next = model.swipe(path(5),after:first,phrasePrefix:[left,first]).first ?? "_"
            #if LEGACY_BRIDGE
            let offer = model.reconsider(trace,alternatives:matches,next:next)
            #else
            let offer = model.reconsider(trace,alternatives:matches,next:next,previous:left)
            #endif
            total += 1
            if first == target { correct += 1 }
            if first == target && next == right { both += 1 }
            if let offer {
                if offer == target && next == right { recovered += 1 }
                else { wrong += 1 }
                if first == target { regressions += 1 }
            }
            if CommandLine.arguments.contains("--rows") {
                print(left,target,right,first,next,offer ?? "_",separator:"\t")
            }
        }
        print("trials",total,"first",correct,"both",both,"recoverable",recovered,
              "other offers",wrong,"offers against correct first",regressions)
    }
}
