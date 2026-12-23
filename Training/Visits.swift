import Foundation

// Paired comparison with the same motion for both spellings.
@main struct Visits {
    static func main() {
        var buffer = [Float]()
        while let line = readLine() {
            let fields = line.split(separator:"\t")
            let first = VisitRanker.path(String(fields[0])), second = VisitRanker.path(String(fields[1]))
            let xy = fields[2].split(separator:" ").map { Double($0)! }
            var points = [Point]()
            for i in stride(from:0,to:xy.count,by:2) {
                let p = Point(xy[i],xy[i+1])
                if let prev = points.last, i+2 < xy.count,
                   hypot((p.x-prev.x)*44,(p.y-prev.y)*56) < 1 { continue }
                points.append(p)
            }
            guard points.count >= 9 else { continue }
            let longer = first.count > second.count
            let short = longer ? second : first, long = longer ? first : second
            guard let j = VisitRanker.extra(short,long) else { continue }
            let x = VisitRanker.features(points,short,long,j)
            precondition(x.count == 72)
            for sign in [longer ? 1.0 : -1.0, longer ? -1.0 : 1.0] {
                buffer.append(contentsOf:x.map { Float(sign*$0) })
            }
            if buffer.count >= 81920 {
                buffer.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
                buffer.removeAll(keepingCapacity:true)
            }
        }
        buffer.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
    }
}
