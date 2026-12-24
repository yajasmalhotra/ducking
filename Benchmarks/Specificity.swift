import Foundation

@main struct Specificity {
    static func main() throws {
        let directory = URL(fileURLWithPath:"Engine")
        let model = Predictor(try String(contentsOf:directory.appendingPathComponent("model.tsv"),encoding:.utf8),directory:directory)
        let groups = [
            ("short", "about to|back in|believe me|call us|can we|check it|come on|did he|do it|for my|get up|go to|help me|how do|if we|is it|it is|let us|look at|meet at|need to|on my|pick up|send it|talk to|thank you|that was|to be|try to|what if|will be|you can"),
            ("medium","have some|next week|come back|see them|give this|very good|take care|call home|like that|long time|all done|work from"),
            ("specific","my keyboard|a subagent|new workflow|the clipboard|my password|a screenshot|the algorithm|the database|cloud deployment|a compiler|the developer|local inference"),
            ("recent","on moltbook|use clawdbot|try moltbot|use nanoclaw|is chinamaxxing|a vibecoder|is ragebaiting|start biohacking|some workslop|use openclaw")
        ]
        let seed = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 7393
        for (name,phrases) in groups {
            for (i,line) in phrases.split(separator:"|").enumerated() {
                let words=line.split(separator:" ").map(String.init)
                let word=words[1]
                for j in 0..<24 {
                    let (trace,duration) = ThumbReplay.trace(word,seed:seed+i*149+j*13)
                    let phase = Double(seed+i*37+j*11)
                    let path = trace.map { Point($0.x+0.43*sin(phase),$0.y+0.37*cos(phase*1.6)) }
                    if CommandLine.arguments.contains("--motion") {
                        let xy = path.flatMap { [String($0.x),String($0.y)] }.joined(separator:" ")
                        let times = path.indices.map { String(duration*Double($0)/Double(path.count-1)) }.joined(separator:" ")
                        print(word,words[0],duration,xy,times,name == "short" ? "short":"gesture",separator:"\t")
                        continue
                    }
                    let accepted = SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:false)
                    let choices = accepted ? model.swipe(path,after:words[0],phrasePrefix:[words[0]]) : []
                    print(name,words[0],word,j,choices.joined(separator:","),separator:"\t")
                }
            }
        }
    }
}
