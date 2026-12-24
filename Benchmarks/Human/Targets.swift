import Foundation

// No sample text is sent to the keyboard except through individual taps.
// Compare this same harness with -D PRIOR_TARGETS against ad12f5c.
@main struct TargetReplay {
    struct Noise {
        var state:UInt64
        mutating func draw() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11)/9007199254740992.0
        }
        mutating func normal() -> Double {
            sqrt(-2*log(max(1e-12,draw())))*cos(2*Double.pi*draw())
        }
        mutating func point(_ key:Character, _ style:String) -> Point {
            let center = Layout.centers[key]!
            let i = Int(key.asciiValue!)
            let bias = style == "shift" ? (center.x < 5 ? 0.16 : -0.16) : 0
            let vertical = style == "shift" ? 0.105 : 0.0
            let x = style == "spread" ? (i%2 == 0 ? 0.265 : 0.112) : 0.18
            let y = style == "spread" ? (i%3 == 0 ? 0.26 : 0.135) : 0.16
            let scale = style == "center" ? 0.45 : 1.0
            return Point(center.x+bias+x*normal()*scale,center.y+vertical+y*normal()*scale)
        }
    }
    static func main() throws {
        let grid = TapGrid(width:39.5,height:54)
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let editor = Typing(url:url,defaults:nil)
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { text.removeLast() }
        editor.capitalize = false
        editor.refresh()
        let timeout = Date().addingTimeInterval(10)
        while editor.options.isEmpty && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        precondition(!editor.options.isEmpty)
        let words = try String(contentsOfFile:"Engine/recognized.txt",encoding:.utf8)
            .split(separator:"\n").prefix(6000).filter { (3...10).contains($0.count) &&
                $0.allSatisfy { Layout.centers[$0] != nil } }.map(String.init)
        var noise = Noise(state:UInt64(CommandLine.arguments[1])!)
        let commit = CommandLine.arguments.contains("--commit")
        let slang = Predictor.shorthand.sorted()
        var clock = 100.0
        for style in ["center","neutral","shift","spread","cold","slang"] {
            var profile = TouchProfile()
            if style != "cold" {
                for _ in 0..<30 {
                    for c in Layout.rows.joined() {
                        profile.learn([.init(point:noise.point(c,style),fast:true)],word:String(c))
                    }
                }
            }
            var settings = Preferences()
            settings.calibrate(profile)
            #if !PRIOR_TARGETS
            if CommandLine.arguments.contains("--fixed") { settings.tapAreas.adaptiveKeys = false }
            #endif
            editor.apply(settings)
            for _ in 0..<700 {
                editor.endSession()
                text = ""
                editor.refresh()
                let list = style == "slang" ? slang : words
                let word = list[Int(noise.draw()*Double(list.count))]
                var rawWord = "", expected = ""
                for c in word {
                    let p = noise.point(c,style)
                    guard case .key(let raw) = grid.resolve(p) else { continue }
                    rawWord.append(raw)
                    expected.append(c)
                    let overlap = noise.draw() < 0.35
                    clock += overlap ? 0.052 : 0.123
                    #if PRIOR_TARGETS
                    editor.tap(String(raw),at:p,fixedTarget:overlap || grid.inGap(p,for:raw),now:clock)
                    #else
                    let hit = editor.tapTarget(raw,at:p,now:clock,grid:grid)
                    editor.tap(String(raw),at:p,target:hit,now:clock)
                    #endif
                }
                if commit {
                    clock += 0.13
                    editor.tap(" ",now:clock)
                    if text.last == " " { text.removeLast() }
                }
                print(style,expected,rawWord,text,separator:"\t")
            }
        }
    }
}
