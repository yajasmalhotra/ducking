import Foundation

// Offline only. Use generated motor noise or prepared public QWERTY traces.
@main struct Traces {
    private var state:UInt64 = 947
    mutating func draw() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11)/9007199254740992
    }
    mutating func jitter(_ amount:Double) -> Double { amount*(draw()+draw()-1) }

    mutating func trace(_ text:String) -> [Point] {
        var keys = [Point]()
        for p in Layout.path(text) where p != keys.last { keys.append(p) }
        let x = jitter(0.38), y = jitter(0.33)
        let radius = draw()*0.45, noise = 0.14+draw()*0.46
        let sparse = draw() < 0.36
        let step = 2+Int(draw()*8)
        var points = [Point]()
        for i in keys.indices {
            let a = keys[max(i-1,0)], b = keys[i], c = keys[min(i+1,keys.count-1)]
            let r = min(0.48,max(0,radius+jitter(0.14)))
            let dx = x+jitter(noise), dy = y+jitter(noise)
            if sparse {
                let endpoint = i == 0 || i == keys.count-1
                let angle = draw()*2*Double.pi
                let drift = endpoint ? 0.22+0.5*draw() : 0.38*draw()
                let cut = 0.4*r
                let px = b.x+cut*(a.x+c.x-2*b.x)+drift*cos(angle)
                let py = b.y+cut*(a.y+c.y-2*b.y)+drift*sin(angle)
                points.append(Point(px,py))
                continue
            }
            let liftX = i == keys.count-1 ? jitter(0.55) : 0
            let liftY = i == keys.count-1 ? jitter(0.55) : 0
            for j in 0...step {
                let t = Double(j)/Double(step), u = r*(1-t)*(1-t), v = r*t*t
                let px = b.x+u*(a.x-b.x)+v*(c.x-b.x)+dx+t*liftX+jitter(0.035)
                let py = b.y+u*(a.y-b.y)+v*(c.y-b.y)+dy+t*liftY+jitter(0.035)
                points.append(Point(max(0,min(10,px)),max(0,min(3,py))))
            }
        }
        return points
    }

    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        var generator = Traces()
        var rows = [[Double]](), target = "", found = false
        model.trainingRow = { word,input in
            if word == target { found = true; rows.insert(input,at:0) }
            else { rows.append(input) }
        }
        var output = [Float]()
        while let line = readLine() {
            found = false
            let fields = line.split(separator:"\t",omittingEmptySubsequences:false)
            target = String(fields[0])
            rows.removeAll(keepingCapacity:true)
            let trace:[Point]
            if fields.count == 4 {
                let xy = fields[3].split(separator:" ").map { Double($0)! }
                trace = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
                guard SwipeSensitivity.balanced.accepts(trace,duration:Double(fields[2])!,midWord:false) else { continue }
            } else {
                precondition(fields.count <= 2)
                trace = generator.trace(target)
            }
            #if DUCKING_TRAIN_JOINT || DUCKING_TRAIN_LIFT || DUCKING_TRAIN_DIRECT || DUCKING_TRAIN_TIMING
            let prefix = fields.count > 1 ? fields[1].split(separator:" ").map(String.init) : []
            _ = model.swipe(trace,after:prefix.last ?? "",phrasePrefix:prefix)
            #else
            _ = model.swipe(trace)
            #endif
            // Only use examples with known targets and at least three rivals.
            guard rows.count >= 4, found else { continue }
            for row in rows.prefix(4) { output.append(contentsOf:row.map(Float.init)) }
            if output.count >= 81920 {
                output.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
                output.removeAll(keepingCapacity:true)
            }
        }
        output.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
    }
}
