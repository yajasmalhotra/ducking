import Foundation

// One uncertain swipe and fixed, verified neighbors. The target is only
// used to score the proposal, never to construct an alternative.
@main struct ReviewReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let train = CommandLine.arguments.contains("--train")
        let timing = CommandLine.arguments.contains("--timing")
        var times = [Double]()
        while let row = readLine() {
            let f = row.split(separator:"\t",omittingEmptySubsequences:false)
            let target = String(f[0]), left = f[1].split(separator:" ").map(String.init)
            let words = f[2].split(separator:",").map(String.init)
            let right = f[3].split(separator:" ").map(String.init)
            guard let original = words.first, !Predictor.shorthand.contains(original.lowercased()),
                  !original.dropFirst().contains(where:\.isUppercase) else { continue }
            #if !DUCKING_LEGACY_REVIEW
            if train {
                for (i,word) in words.enumerated().dropFirst() {
                    guard !Predictor.shorthand.contains(word.lowercased()), !word.dropFirst().contains(where:\.isUppercase) else { continue }
                    let x = model.reviewFeatures(original.lowercased(),word.lowercased(),rank:i,left:left,right:right)
                    print(target, original, word, x.map { String(Int(($0*1000).rounded())) }.joined(separator:","),separator:"\t")
                }
                continue
            }
            #endif
            let choices = [words]+right.map { [$0] }
            let source = (left+[original]+right).joined(separator:" ")
            let prefix = left.isEmpty ? "" : left.joined(separator:" ")+" "
            let start = timing ? DispatchTime.now().uptimeNanoseconds : 0
            #if DUCKING_LEGACY_REVIEW
            let readings = model.readings(choices)
            #else
            let readings = model.readings(choices,prefix:left)
            #endif
            var offer = "_"
            for (text,gain) in readings where gain > 0.25 {
                if SentenceReview.checked(prefix+text,source:source,dictionary:[]) != nil {
                    offer = String(text.split(separator:" ")[0])
                    break
                }
            }
            if timing {
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
            } else {
                print(target, original, offer, f[1], f[3], f[2], separator:"\t")
            }
        }
        if !times.isEmpty {
            times.sort()
            print("Reviews",times.count,"median ms",times[times.count/2],"p95 ms",times[times.count*95/100])
        }
    }
}
