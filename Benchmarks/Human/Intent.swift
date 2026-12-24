import Foundation

// Replay the motion passed to the real keyboard at lift. "single" is a
// public one-letter prompt, not a guarantee about how the user touched it.
@main struct IntentReplay {
    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let model = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        let topThree = CommandLine.arguments.contains("--top-three")
        var offered = [String:Int]()
        var groups = [String:(count:Int,accepted:Int,correct:Int)]()
        while let line = readLine() {
            let f = line.split(separator:"\t",omittingEmptySubsequences:false)
            let target = String(f[0]), kind = String(f[5])
            let xy = f[3].split(separator:" ").map { Double($0)! }
            let times = f[4].split(separator:" ").map { Double($0)! }
            let duration = Double(f[2])!
            var path = [Point]()
            #if !LEGACY_MOTION
            var motion = SwipeMotion()
            #endif
            for i in times.indices {
                let point = Point(xy[2*i],xy[2*i+1])
                if i > 0 && i+1 < times.count {
                    let last = path.last!
                    if hypot((point.x-last.x)*44,(point.y-last.y)*56) < 1 { continue }
                    #if !LEGACY_MOTION
                    motion.observe(start:path[0],point:point,at:times[i])
                    #endif
                }
                path.append(point)
            }
            #if DUCKING_TRAIN_TRAJECTORY
            if let x = SwipeIntent.trajectory(path,times:motion.times,duration:duration,
                                              moving:motion.movingTime(until:duration)) {
                print(kind,x.map { String($0) }.joined(separator:" "))
            }
            #elseif DUCKING_TRAIN_PHASE
            if let x = SwipeIntent.phases(path,times:motion.times,duration:duration) {
                print(kind,x.map { String($0) }.joined(separator:" "))
            }
            #elseif DUCKING_TRAIN_FAST
            let moving = motion.movingTime(until:duration)
            if path.count >= 4, duration > 0, moving > 0,
               let a = path.first, let b = path.last, a.distance(b) >= 0.50 {
                let values = SwipeIntent.fastFeatures(path,duration:duration,moving:moving)
                print(kind,values.map { String($0) }.joined(separator:" "))
            }
            #elseif DUCKING_TRAIN_ACTIVATION
            let moving = motion.movingTime(until:duration)
            if path.count >= 4, duration >= 0.055, moving >= 0.025,
               let first = path.first, path.allSatisfy({ first.distance($0) < 1.8 }),
               path.contains(where:{ first.distance($0) > 0.4 }) {
                let x = SwipeIntent.features(path,duration:duration,moving:moving)
                print(kind,x.map { String($0) }.joined(separator:" "))
            }
            #else
            #if LEGACY_MOTION
            let ok = SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:kind == "midword",
                rollover:kind == "overlap")
            #else
            let ok = SwipeSensitivity.balanced.accepts(path,duration:duration,midWord:kind == "midword",
                rollover:kind == "overlap",movingFor:motion.movingTime(until:duration),times:motion.times)
            #endif
            let isSwipe = kind == "gesture" || kind == "short" || kind == "turn" || kind == "phrase"
            var guess = "_"
            if ok && isSwipe {
                let prefix = f[1].split(separator:" ").map(String.init)
                let choices = model.swipe(path,after:prefix.last ?? "",phrasePrefix:prefix).map { $0.lowercased() }
                guess = choices.first ?? "_"
                if topThree && choices.contains(target) { offered[kind,default:0] += 1 }
            }
            var g = groups[kind] ?? (count:0,accepted:0,correct:0)
            g.count += 1
            if ok { g.accepted += 1 }
            if isSwipe ? guess == target : !ok { g.correct += 1 }
            groups[kind] = g
            if CommandLine.arguments.contains("--rows") { print(kind,target,ok,guess,separator:"\t") }
            #endif
        }
        for kind in groups.keys.sorted() {
            let g = groups[kind]!
            if topThree, let hits = offered[kind] { print(kind,"top3",hits) }
            print(kind,"total",g.count,"accepted",g.accepted,"correct",g.correct)
        }
    }
}
