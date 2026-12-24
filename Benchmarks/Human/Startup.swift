import Foundation
import Combine
import Darwin

// Run once per process. This captures the editor's first usable suggestion,
// independent of UIKit presentation, IPC and the host app's document proxy.
@main struct Startup {
    static func main() {
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        func resources() -> (cpu:Double, peak:Double) {
            var usage = rusage()
            precondition(getrusage(RUSAGE_SELF,&usage) == 0)
            func ms(_ t:timeval) -> Double { Double(t.tv_sec)*1000 + Double(t.tv_usec)/1000 }
            return (ms(usage.ru_utime)+ms(usage.ru_stime),Double(usage.ru_maxrss)/1048576)
        }
        let initial = resources()
        let start = DispatchTime.now().uptimeNanoseconds
        let editor = Typing(url:url,defaults:nil)
        editor.context = { "" }
        var ready:UInt64?
        let observation = editor.$options.sink { choices in
            if !choices.isEmpty && ready == nil { ready = DispatchTime.now().uptimeNanoseconds }
        }
        editor.apply(Preferences())
        let synchronous = DispatchTime.now().uptimeNanoseconds
        let deadline = Date().addingTimeInterval(10)
        while ready == nil && Date() < deadline {
            _ = RunLoop.main.run(mode:.default,before:deadline)
        }
        observation.cancel()
        guard let ready, !editor.options.isEmpty else { fatalError("No startup suggestions") }
        let loaded = resources()
        print(Double(synchronous-start)/1e6, Double(ready-start)/1e6,
              loaded.cpu-initial.cpu, loaded.peak, editor.displayedOptions.joined(separator:"|"),separator:"\t")
    }
}
