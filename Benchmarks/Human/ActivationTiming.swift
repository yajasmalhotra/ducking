import Foundation
// Measure only the motion tracker and the decision at lift. Use the same
// unfiltered sample sequences for both versions to isolate this cost.
@main struct ActivationTiming {
    static func main() {
        var cases = [([Point],[Double],Double,Bool,Bool)]()
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let values = f[3].split(separator:" ").map { Double($0)! }
            let times = f[4].split(separator:" ").map { Double($0)! }
            let path = times.indices.map { Point(values[2*$0], values[2*$0+1]) }
            cases.append((path,times,Double(f[2])!,f[5]=="midword",f[5]=="overlap"))
        }
        precondition(!cases.isEmpty)
        var checksum = 0
        var ns = [Double]()
        for _ in 0..<15 {
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<20 {
                for (path,times,d,mid,roll) in cases {
                    var motion = SwipeMotion()
                    for i in 1..<(path.count-1) {
                        motion.observe(start:path[0],point:path[i],at:times[i])
                    }
                    let ok = SwipeSensitivity.balanced.accepts(path,duration:d,midWord:mid,rollover:roll,movingFor:motion.movingTime(until:d),times:motion.times)
                    if ok {checksum += 1}
                }
            }
            ns.append(Double(DispatchTime.now().uptimeNanoseconds-start)/Double(20*cases.count))
        }
        print("accepted",checksum,"median ns per decision",ns.sorted()[7])
    }
}
