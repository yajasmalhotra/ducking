import Foundation
@main struct Autocorrect {
    static func main() throws {
        let url=URL(fileURLWithPath:"Engine/model.tsv")
        let p=Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let profile=TouchProfile()
        while let row=readLine() {
            let f=row.split(separator:"\t").map(String.init)
            let raw=f[2], left=f[3]=="_" ? "" : f[3]
            let taps=raw.lowercased().compactMap { Layout.centers[$0] }.map { TouchProfile.Tap(point:$0,fast:true,origin:nil) }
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
