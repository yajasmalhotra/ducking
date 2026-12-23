import Foundation

@main struct TapFeatures {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
            let x = model.tapEvidence(f[0],alternative:f[1],left:f[2],right:f[3])
            print(x.features.map { String(Int(($0*1000).rounded())) }.joined(separator:" "))
        }
    }
}
