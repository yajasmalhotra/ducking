import Foundation

// Print one decision per gesture, including rejected inputs. To check whether
// adapting to a phrase harms its neighbors, reuse the SAME history for both.
@main struct ShortReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var history = TypingHabits(nil)
        for message in CommandLine.arguments.dropFirst() {
            let words = message.split(separator:" ").map(String.init)
            for _ in 0..<5 {
                for i in words.indices { history.record(Array(words[0...i].suffix(3))) }
            }
        }
        while let line = readLine() {
            let fields = line.split(separator:"\t",omittingEmptySubsequences:false)
            let prefix = fields[1].split(separator:" ").map(String.init)
            let xy = fields[3].split(separator:" ").map { Double($0)! }
            let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
            let ok = SwipeSensitivity.balanced.accepts(path,duration:Double(fields[2])!,midWord:false)
            let guesses = ok ? model.swipe(path,after:prefix.last ?? "",habits:history.hasHistory ? history : nil,
                                            phrasePrefix:prefix).map { $0.lowercased() } : []
            print(fields[0], fields[1], guesses.isEmpty ? "_" : guesses.joined(separator:" "), separator:"\t")
        }
    }
}
