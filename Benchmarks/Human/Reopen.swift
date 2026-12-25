import Foundation

// Time warm reconfiguration separately from host animation and model loading.
// The default decodes in memory. --stored exercises the controller’s file read.
@main struct Reopen {
    static func main() throws {
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        #if !DUCKING_REOPEN_REFERENCE
        if CommandLine.arguments.contains("--controllers") {
            try controllers(url)
            return
        }
        #endif
        let editor = Typing(url:url,defaults:nil)
        editor.context = { "" }
        editor.apply(Preferences())
        let deadline = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < deadline {
            _ = RunLoop.main.run(mode:.default,before:deadline)
        }
        precondition(!editor.options.isEmpty)
        let stored = CommandLine.arguments.contains("--stored")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { if stored { try? FileManager.default.removeItem(at:file) } }
        #if !DUCKING_REOPEN_REFERENCE
        var reader = Preferences.SessionReader()
        #endif
        func load(_ data:Data) throws -> Preferences {
            if !stored { return try JSONDecoder().decode(Preferences.self,from:data) }
            #if DUCKING_REOPEN_REFERENCE
            return Preferences.load(from:file)
            #else
            return reader.load(from:file)
            #endif
        }
        for count in [0,128,AppleEntry.limit] {
            var settings = Preferences()
            func name(_ i:Int) -> String {
                let suffix = [1,26,676].map { UInt8(97+(i/$0)%26) }
                return "Fixture"+String(decoding:suffix,as:UTF8.self)
            }
            settings.words = (0..<min(count,64)).map { name($0+count) }
            settings.imported = (0..<count).compactMap { AppleEntry("",name($0)) }
            precondition(settings.imported.count == count)
            let data = try JSONEncoder().encode(settings)
            if stored { try data.write(to:file,options:.atomic) }
            editor.apply(try load(data))
            precondition(editor.preferences.imported == settings.imported)
            let expected = editor.displayedOptions
            var times = [Double]()
            for _ in 0..<31 {
                editor.endSession()
                let start = DispatchTime.now().uptimeNanoseconds
                editor.apply(try load(data))
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1000)
                precondition(editor.displayedOptions == expected)
            }
            times.sort()
            print(count,times[15],times[29],expected)
        }
    }

    #if !DUCKING_REOPEN_REFERENCE
    // Compare a fresh editor rebuilding its bundled data with a fresh
    // editor reusing that data after the first controller has loaded.
    static func controllers(_ url:URL) throws {
        let data = try String(contentsOf:url,encoding:.utf8)
        let base = Predictor(data,directory:url.deletingLastPathComponent())
        var rebuilt = [Double](), shared = [Double]()
        var expected:[String]?
        for _ in 0..<5 {
            for reuse in [false,true,true,false] {
                let start = DispatchTime.now().uptimeNanoseconds
                let editor = reuse ? Typing(defaults:nil) { Predictor(base:base) } : Typing(url:url,defaults:nil)
                editor.context = { "" }
                editor.apply(Preferences())
                let deadline = Date().addingTimeInterval(10)
                while editor.options.isEmpty && Date() < deadline {
                    _ = RunLoop.main.run(mode:.default,before:deadline)
                }
                let ms = Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
                if expected == nil { expected = editor.displayedOptions }
                precondition(!editor.options.isEmpty && editor.displayedOptions == expected)
                if reuse { shared.append(ms) } else { rebuilt.append(ms) }
            }
        }
        func median(_ times:[Double]) -> Double {
            let sorted = times.sorted()
            return (sorted[4]+sorted[5])/2
        }
        print("new editor ms",median(rebuilt),median(shared))
    }
    #endif
}
