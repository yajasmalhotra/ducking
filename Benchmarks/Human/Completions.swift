import Foundation

// Feed sentence context and a partially typed word through the same three
// slots as the extension. No target or acceptance history enters Typing.
@main struct Completions {
    static func main() {
        let typing = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
        var field = ""
        typing.context = { field }
        typing.refresh()
        let deadline = Date().addingTimeInterval(10)
        while typing.options.isEmpty && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!typing.options.isEmpty)
        let highlight = CommandLine.arguments.contains("--highlight")
        var times = [Double]()
        while let row = readLine() {
            let columns = row.split(separator:"\t",omittingEmptySubsequences:false)
            precondition(columns.count == 2)
            field = columns[0] + " " + columns[1]
            let start = ProcessInfo.processInfo.systemUptime
            typing.refresh(external:true)
            times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
            let words = typing.displayedOptions.joined(separator:"\t")
            if highlight {
                print(typing.highlightedOption ?? "", words, separator:"\t")
            } else {
                print(words)
            }
        }
        guard !times.isEmpty else { return }
        times.sort()
        FileHandle.standardError.write(Data("Refresh ms p50 \(times[times.count/2]) p95 \(times[times.count*95/100])\n".utf8))
    }
}
