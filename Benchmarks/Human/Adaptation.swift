import Foundation

// Teach up to three actual mistakes per case, then freeze memory. Keep
// future target motions and control motions separate from the training set.
@main struct Adaptation {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var memory = EditMemory(nil)
        var current = "", taught = 0
        while let line = readLine() {
            let f = line.split(separator:"\t")
            let id = String(f[0]), prefix = String(f[1]), target = String(f[2]), group = String(f[3])
            if id != current {
                current = id
                memory = EditMemory(nil)
                taught = 0
            }
            let xy = f[5].split(separator:" ").map { Double($0)! }
            let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
            func guesses(_ saved:EditMemory?) -> [String] {
                guard SwipeSensitivity.balanced.accepts(path,duration:Double(f[4])!,midWord:false) else { return [] }
                return model.swipe(path,after:prefix,memory:saved,phrasePrefix:[prefix]).map { $0.lowercased() }
            }
            let choices = guesses(memory)
            if group == "teach" {
                guard taught < 3, let winner = choices.first, winner != target,
                      choices.contains(target) else { continue }
                memory.teachSwipe(Predictor.sample(path),from:winner,to:target,prefix:[prefix])
                taught += 1
                continue
            }
            if group == "confirm" {
                #if !LEGACY_ADAPTATION
                if choices.first == target {
                    memory.confirmSwipe(Predictor.sample(path),winner:target,alternatives:Array(choices.dropFirst()),
                                        prefix:[prefix],supports:{ _ in true })
                }
                #endif
                continue
            }
            print(id,prefix,target,group,taught,guesses(nil).first ?? "_",choices.first ?? "_",separator:"\t")
        }
    }
}
