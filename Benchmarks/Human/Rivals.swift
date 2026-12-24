// Append this benchmark to a scratch copy of Predictor.swift to time
// its private spelling search without adding an API to the keyboard.
import Darwin

extension Predictor {
    static func replayRivals(_ model: Predictor) {
        var inputs = [([UInt8],String)]()
        while let line = readLine() {
            let fields = line.split(separator:"\t")
            let bytes = Array(fields[2].utf8)
            precondition(bytes.count >= 4 && bytes.allSatisfy { (97...122).contains($0) })
            inputs.append((bytes,String(fields[1])))
        }
        precondition(!inputs.isEmpty)
        func cpu() -> Int {
            var usage = rusage()
            precondition(getrusage(RUSAGE_SELF,&usage) == 0)
            func micros(_ t:timeval) -> Int { t.tv_sec*1_000_000 + Int(t.tv_usec) }
            return micros(usage.ru_utime)+micros(usage.ru_stime)
        }
        for (budget,mode) in [(1,EditMode.any),(2,.competing)] {
            var answers = [UInt8]()
            answers.reserveCapacity(inputs.count)
            let start = cpu()
            for (bytes,preview) in inputs {
                answers.append(model.hasSpellingRival(bytes,except:preview,budget:budget,mode:mode) ? 49 : 48)
            }
            let elapsed = cpu()-start
            print(String(decoding:answers,as:UTF8.self))
            let message = "budget \(budget) queries \(inputs.count) cpu_us \(elapsed)\n"
            FileHandle.standardError.write(Data(message.utf8))
        }
    }
}

@main struct RivalReplay {
    static func main() throws {
        let path = URL(fileURLWithPath:"Engine")
        let data = try String(contentsOf:path.appendingPathComponent("model.tsv"),encoding:.utf8)
        let model = Predictor(data,directory:path)
        if CommandLine.arguments.contains("--swipes") {
            for round in 0..<32 {
                for (i,phrase) in ThumbReplay.phrases.enumerated() {
                    var prefix = [String]()
                    for (j,word) in phrase.split(separator:" ").map(String.init).enumerated() {
                        if word.count == 1 { prefix.append(word); continue }
                        let (points,duration) = ThumbReplay.trace(word,seed:round+i*101+j*59)
                        let accept = SwipeSensitivity.balanced.accepts(points,duration:duration,midWord:false)
                        let picks = accept ? model.swipe(points,after:prefix.last ?? "",phrasePrefix:prefix) : []
                        print(picks.joined(separator:"\t"))
                        prefix.append(picks.first?.lowercased() ?? "_")
                    }
                }
            }
        } else {
            Predictor.replayRivals(model)
        }
    }
}
