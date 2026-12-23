import Foundation

// Each input row gives the intended word and its preceding words. Only
// reveal letters typed so far. Reserve one of the three slots for them.
@main struct Partial {
    struct Stats {
        var count = 0, first = 0, visible = 0
        var times = [UInt64]()
        mutating func add(_ words:[String],_ target:String,_ ns:UInt64) {
            count += 1
            if words.first == target { first += 1 }
            if words.contains(target) { visible += 1 }
            times.append(ns)
        }
    }
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var stats = [Int:Stats]()
        let show = CommandLine.arguments.contains("--rows")
        let typos = CommandLine.arguments.contains("--typos")
        while let line = readLine() {
            let fields = line.split(separator:"\t",omittingEmptySubsequences:false)
            guard fields.count >= 2 else { continue }
            let target = fields[0].lowercased()
            let prefix = fields[1].lowercased().split(separator:" ").suffix(2).map(String.init)
            let previous = prefix.last ?? ""
            guard target.count >= 2 else { continue }
            let inputs:[String]
            if typos {
                guard fields.count > 2 else { continue }
                inputs = [String(fields[2])]
            } else {
                inputs = (1...min(target.count-1,5)).map { String(target.prefix($0)) }
            }
            for partial in inputs {
                let start = DispatchTime.now().uptimeNanoseconds
                let choices = model.suggest(partial,after:previous,phrasePrefix:prefix)
                let elapsed = DispatchTime.now().uptimeNanoseconds-start
                let words = Array(choices.filter { $0 != partial }.prefix(2)).map { $0.lowercased() }
                stats[typos ? 0 : partial.count,default:Stats()].add(words,target,elapsed)
                if show { print(target,fields[1],partial,words.joined(separator:" "),separator:"\t") }
            }
        }
        for k in stats.keys.sorted() {
            let s = stats[k]!
            print("letters",k,"first",s.first,"visible",s.visible,"of",s.count,
                  "p95 us",s.times.sorted()[s.count*95/100]/1000)
        }
    }
}
