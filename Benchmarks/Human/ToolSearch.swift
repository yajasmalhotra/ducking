import Foundation

// Exercise the same local matcher as the extension, without UI or networking.
@main struct ToolSearchTiming {
    static func main() {
        let queries = ["reply", "translation spanish", "custom action", "short", "tone", "answer",
                       "xyz ", "friendly", "write", "shorten", "123 Currency", "convert currency",
                       "warm", "giphy", "paris"]
        let commands = (0..<8).map { "Save command \($0) "+String(repeating:"short words ",count:7) }
        let snippets = (0..<16).map { "Here is my long snippet \($0) "+String(repeating:"some more words ",count:62) }
        let keys = (0..<8).map { "Letter \($0)" }
        for live in [true,false] {
            var samples = [Double]()
            var count = 0
            for i in 0..<630 {
                let input = queries[i % queries.count]
                let start = DispatchTime.now().uptimeNanoseconds
                let result = ToolSearch(input,target:"Spanish",custom:commands,
                                        keys:live ? [] : keys,snippets:live ? [] : snippets,
                                        canReview:!live,canGIF:!live)
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                count += result.items.count
                if result.suggested != nil { count += 1 }
                if i >= 30 { samples.append(Double(elapsed)/1000) }
            }
            samples.sort()
            print(live ? "preview" : "submitted", "count",count,
                  "µs p50",samples[299],"p95",samples[569],"p99",samples[593])
        }
    }
}
