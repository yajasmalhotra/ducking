import Foundation
import Combine
import UIKit

// Tap public fixtures in an in-memory host. Keep the full emitted state
// outside the timed interval to check equality independently of throughput.
@main struct Sustained {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        // Isolate storage per run. Include learning writes without loading
        // any existing keyboard preferences or reusing a previous run.
        let suite = "local.ducking.benchmark." + UUID().uuidString
        let store = args.contains("--persist") ? UserDefaults(suiteName:suite) : nil
        defer { store?.removePersistentDomain(forName:suite) }
        let editor = Typing(url:URL(fileURLWithPath:args[1]),defaults:store)
        let checker = UITextChecker()
        editor.systemRecognizes = { word in
            UITextChecker.hasLearnedWord(word) ||
                checker.rangeOfMisspelledWord(in:word,range:NSRange(location:0,length:word.utf16.count),
                    startingAt:0,wrap:false,language:"en_US").location == NSNotFound
        }
        let lines = try String(contentsOfFile:args[2],encoding:.utf8).split(separator:"\n")
        let trace = args.contains("--trace")
        var changes = 0, reads = 0, checks = 0
        let token = editor.objectWillChange.sink { changes += 1 }
        var text = ""
        editor.context = { reads += 1; return String(text.suffix(96)) }
        editor.canReplace = { checks += 1; return true }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        editor.apply(Preferences())
        let deadline = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < deadline {
            _ = RunLoop.main.run(mode:.default,before:deadline)
        }
        precondition(!editor.options.isEmpty)
        let runStart = DispatchTime.now().uptimeNanoseconds
        var now = 100.0, events = 0, contextReads = 0, replacementChecks = 0
        var letters = [UInt64](), separators = [UInt64]()
        for (index,line) in lines.enumerated() {
            editor.endSession()
            text = ""
            editor.refresh()
            for c in line {
                now += 0.085
                let key = String(c), point = Layout.centers[c]
                changes = 0
                reads = 0
                checks = 0
                let start = DispatchTime.now().uptimeNanoseconds
                editor.tap(key,at:point,now:now)
                let options = editor.displayedOptions, highlighted = editor.highlightedOption, literal = editor.literal
                let elapsed = DispatchTime.now().uptimeNanoseconds-start
                if point == nil { separators.append(elapsed) } else { letters.append(elapsed) }
                contextReads += reads
                replacementChecks += checks
                events += changes
                if trace {
                    print(index,text.debugDescription,editor.shift,editor.canUndo,literal ?? "_",
                          highlighted ?? "_",options,separator:"\t")
                }
            }
        }
        editor.endSession()
        let runTime = DispatchTime.now().uptimeNanoseconds - runStart
        token.cancel()
        func report(_ group:String,_ times:[UInt64]) {
            let samples = times.sorted()
            guard !samples.isEmpty else { return }
            let micros = [50,95,99].map { Double(samples[samples.count*$0/100])/1000 }
            print(group,samples.count,micros[0],micros[1],micros[2],Double(times.reduce(0,+))/1e6)
        }
        if !trace {
            report("letters",letters)
            report("separators",separators)
            print("counts",events,contextReads,replacementChecks)
            if args.contains("--persist") {
                precondition(store != nil)
                print("including session boundaries ms",Double(runTime)/1e6)
            }
        }
    }
}
