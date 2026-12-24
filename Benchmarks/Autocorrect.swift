import Foundation
@main struct Autocorrect {
    static func main() throws {
        let url=URL(fileURLWithPath:"Engine/model.tsv")
        let p=Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let profile=TouchProfile()
        let suggestions = CommandLine.arguments.contains("--suggestions")
        while let row=readLine() {
            let f=row.split(separator:"\t").map(String.init)
            let raw=f[2], left=f[3]=="_" ? "" : f[3]
            let letters = Array(raw.lowercased())
            var points = letters.compactMap { Layout.centers[$0] }
            if f.count == 5 {
                let xy = f[4].split(separator:",").map { Double($0)! }
                precondition(xy.count == 2 * letters.count)
                points = letters.indices.map { Point(xy[2*$0],xy[2*$0+1]) }
            }
            let taps = points.indices.map { i in
                TouchProfile.Tap(point:points[i],fast:true,origin:i == 0 ? nil : points[i-1])
            }
            if suggestions {
                let start = DispatchTime.now().uptimeNanoseconds
                let choices = p.suggest(raw,after:left,phrasePrefix:left.isEmpty ? [] : [left],
                                        contacts:(taps,profile))
                let shown = choices.filter { $0 != raw }.prefix(2).joined(separator:"|")
                print(row,shown,DispatchTime.now().uptimeNanoseconds-start,separator:"\t")
                continue
            }
            #if EXPORT_TYPING
            for (word,x) in p.tapCandidates(raw,previous:left,taps:taps,profile:profile) {
                print("feature",x.map{String($0)}.joined(separator:","),word==f[1] ? 1:0,separator:"\t")
            }
            #else
            let start=DispatchTime.now().uptimeNanoseconds
            let answer=p.correction(raw,after:left,taps:taps,profile:profile) ?? raw
            print(row,answer,DispatchTime.now().uptimeNanoseconds-start,separator:"\t")
            #endif
        }
    }
}
