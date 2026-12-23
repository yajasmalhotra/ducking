import Foundation

// Compile with DUCKING_TRAIN_COMPLETION or DUCKING_TRAIN_PRIORITY.
// Only the offline trainer receives labels. The predictor sees the fragment and prefix.
@main struct CompletionFeatures {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
            let prefix = f[0].split(separator:" ").map(String.init)
            print("target",f[2],separator:"\t")
            _ = model.suggest(f[1],after:prefix.last ?? "",phrasePrefix:prefix)
        }
    }
}
