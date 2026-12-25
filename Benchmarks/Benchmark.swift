import Foundation

@main struct Benchmark {
    static func gesture(_ w:String,_ j:Int,_ noisy:Bool) -> [Point] {
        let path=Layout.path(w)
        var trail=[Point]()
        for i in path.indices {
            let a=path[max(0,i-1)],b=path[i],c=path[min(i+1,path.count-1)]
            let t=Double(i)*2.17+Double(j)*3.744
            let weight=(i==0 || i==path.count-1) ? 0.0 : 0.075
            let x=b.x+weight*(a.x+c.x-2*b.x)+0.23*sin(t)
            let y=b.y+weight*(a.y+c.y-2*b.y)+0.21*cos(t+2)
            trail.append(noisy ? Point(x,y) : b)
        }
        return trail
    }
    static func swipes(_ sets: [String], _ p: Predictor, label: String, noisy: Bool) {
        let words=sets.flatMap{$0.split(separator:" ").map(String.init)}
        precondition(Set(words).count==100 && words.count==100)
        var top=0, any=0, misses=[String](), times=[Double]()
        for (j,w) in words.enumerated() {
            let trail = gesture(w,j,noisy)
            let start=DispatchTime.now().uptimeNanoseconds
            let r=p.swipe(trail).map{$0.lowercased()}
            times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
            if r.first==w { top+=1 } else { misses.append(w+"→"+(r.first ?? "_")) }
            if r.contains(w){ any+=1 }
        }
        print(label,noisy ? "noisy" : "perfect","top 1",top,"top 3",any,"median ms",times.sorted()[50],"p95",times.sorted()[94])
        print("Misses:",misses.joined(separator:" "))
    }

    // Reproducible motor errors. Test separately from the original light noise.
    static func imprecise(_ p:Predictor, words:[String], label:String) {
        for style in ["cut corners","endpoint drift","mixed","continuous curves"] {
            var first = 0, topThree = 0, times = [Double]()
            for (j,word) in words.enumerated() {
                let keys = Layout.path(word)
                var trail = keys.indices.map { i -> Point in
                    let k = keys[i], a = keys[max(0,i-1)], b = keys[min(keys.count-1,i+1)]
                    let edge = i == 0 || i == keys.count-1
                    let theta = Double(j)*1.397+Double(i)*2.714
                    let round = edge ? 0 : (style == "endpoint drift" ? 0.05 : 0.15+0.045*sin(theta))
                    let noise = edge && style != "cut corners" ? 0.66 : (style == "mixed" ? 0.34 : 0.16)
                    return Point(k.x+round*(a.x+b.x-2*k.x)+noise*cos(theta),
                                 k.y+round*(a.y+b.y-2*k.y)+noise*sin(theta))
                }
                if style == "continuous curves" {
                    // A continuous quadratic arc around each point with
                    // varying radii, asymmetric drift and a short lift tail.
                    trail = [keys[0]]
                    for i in keys.indices {
                        let a = keys[max(0,i-1)], b = keys[i], c = keys[min(keys.count-1,i+1)]
                        let radius = 0.22+0.16*cos(Double(i*17+j))
                        for step in 0...5 {
                            let t = Double(step)/5
                            let u = radius*(1-t)*(1-t), v = radius*t*t
                            let phase = Double(j*7+i)+t
                            trail.append(Point(b.x+u*(a.x-b.x)+v*(c.x-b.x)+0.27*sin(phase),
                                               b.y+u*(a.y-b.y)+v*(c.y-b.y)+0.32*cos(phase)))
                        }
                    }
                    let last = trail.last!
                    trail.append(Point(last.x+0.33*sin(Double(j)),last.y-0.2))
                }
                let start = DispatchTime.now().uptimeNanoseconds
                let results = p.swipe(trail).map { $0.lowercased() }
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                if results.first == word { first += 1 }
                if results.contains(word) { topThree += 1 }
            }
            print(label,style,"top 1",first,"top 3",topThree,"of",words.count,"p95 ms",times.sorted()[times.count*95/100])
        }
    }

    // A short diagonal swipe can arc over the adjacent key or overshoot
    // slightly at lift. Vary these independently of word frequency.
    static func shortSwipes(_ p:Predictor) {
        let words = "hi go no it is up us if in on to do me we he be my so by at ok oh of as am or an ya yo ig".split(separator:" ").map(String.init)
        var total = 0, hits = 0, topThree = 0
        for word in words {
            let keys = Layout.path(word)
            var first = 0, misses = [String:Int]()
            for j in 0..<50 {
                let angle = Double(j)*2.4
                let start = Point(keys[0].x+0.32*cos(angle),keys[0].y+0.32*sin(angle))
                let end = Point(keys[1].x+0.45*sin(angle*1.71),keys[1].y+0.45*cos(angle*1.71))
                let trail = (0...10).map { i -> Point in
                    let t = Double(i)/10, curve = 4*t*(1-t)
                    return Point(start.x+(end.x-start.x)*t+curve*0.22*cos(angle),
                                 start.y+(end.y-start.y)*t+curve*0.34*sin(angle))
                }
                let options = p.swipe(trail).map { $0.lowercased() }
                if options.first == word { first += 1 } else { misses[options.first ?? "_",default:0] += 1 }
                if options.contains(word) { topThree += 1 }
                total += 1
            }
            hits += first
            if word == "hi" || first < 42 { print("Short",word,"first",first,"of 50, misses",misses) }
        }
        print("Two-letter swipes first",hits,"top 3",topThree,"of",total)
    }

    static func shortWordsWithTurns(_ p:Predictor) {
        let words = "are for was not can all get she out him now one her how got see did who why let his yes had our man say hey has too way off any two day won put new guy old big lot dad may bad ask own car son try mom boy job saw bit yet men use run end few ago sit eat pay kid far its hit fun set cut met wow bye buy bed dog hot top win air ten lie bet eye act bag key fix tea ice fly cry you the and but red mad six sad".split(separator:" ").map(String.init)
        var clean = 0, noisy = 0, misses = [String]()
        for (i,word) in words.enumerated() {
            if p.swipe(Layout.path(word)).first == word { clean += 1 }
            if p.swipe(gesture(word,i,true)).first == word { noisy += 1 }
            else { misses.append(word) }
        }
        print("Three-letter swipes clean",clean,"noisy",noisy,"of",words.count,"noisy misses",misses)
    }

    // Type only the last word. The preceding text comes from the host.
    // Snapshot the prediction before pressing Space, then check the edit.
    static func openings(_ model:Predictor) {
        let editor = Typing(defaults:nil,loadModel:{ Predictor(base:model) })
        var text = ""
        editor.context = { text }
        editor.insert = { text += $0 }
        editor.erase = { if !text.isEmpty { text.removeLast() } }
        editor.refresh()
        let deadline = Date().addingTimeInterval(8)
        while editor.options.isEmpty && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
        precondition(!editor.options.isEmpty)
        var offers = 0, edits = [String]()
        for start in sentenceStarts {
            let word = start.split(separator:" ").last!
            editor.endSession()
            text = String(start.dropLast(word.count))
            editor.refresh()
            for c in word { editor.tap(String(c),at:Layout.centers[c]) }
            if let pick = editor.highlightedOption, pick.contains(" "), pick.hasPrefix(text),
               editor.displayedOptions.dropFirst().first == pick { offers += 1 }
            let original = text
            editor.tap(" ")
            if original.lowercased() != start || text != original+" " { edits.append(start) }
        }
        print("Sentence starts",sentenceStarts.count,"highlighted phrases",offers,"unexpected edits",edits.count,edits)
    }

    static func main() throws {
        let url = URL(fileURLWithPath:"Engine/model.tsv")
        let p = Predictor(try String(contentsOf:url,encoding:.utf8),directory:url.deletingLastPathComponent())
        openings(p)
        ThumbReplay.challenge(p)
        ThumbReplay.run(p)
        ThumbReplay.run(p,personalized:true)
        ThumbReplay.run(p,unseen:true)
        shortSwipes(p)
        shortWordsWithTurns(p)
        swipes(sets,p,label:"Original",noisy:false)
        swipes(sets,p,label:"Original",noisy:true)
        swipes(extra,p,label:"Additional",noisy:true)
        imprecise(p,words:(sets+extra).flatMap { $0.split(separator:" ").map(String.init) },label:"Everyday")
        // Model one explicit alternate selection per near miss. Replay a
        // slightly shifted gesture to check generalization beyond exact matches.
        var taught = 0, before = 0, after = 0
        for (j,word) in (sets+extra).flatMap({ $0.split(separator:" ").map(String.init) }).enumerated() {
            let path = gesture(word,j,true)
            let options = p.swipe(path)
            guard let winner = options.first, winner.lowercased() != word,
                  options.dropFirst().contains(where:{ $0.lowercased() == word }) else { continue }
            var memory = EditMemory(nil)
            memory.teachSwipe(Predictor.sample(path),from:winner,to:word)
            let replay = path.map { Point($0.x+0.05,$0.y-0.04) }
            taught += 1
            if p.swipe(replay).first?.lowercased() == word { before += 1 }
            if p.swipe(replay,memory:memory).first?.lowercased() == word { after += 1 }
        }
        print("Shifted near misses before learning",before,"after learning",after,"of",taught)
        let t = Typing(url:url,defaults:nil)
        var text = ""
        t.capitalize = false
        t.context = { text }
        t.insert = { text += $0 }
        t.erase = { if !text.isEmpty { text.removeLast() } }
        let deadline = Date().addingTimeInterval(8)
        while t.options.isEmpty && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
        precondition(!t.options.isEmpty)
        func type(_ s:String) {
            t.endSession()
            text = ""
            t.refresh()
            for c in s+" " { t.tap(String(c),at:Layout.centers[c]) }
        }
        var correct=0, offered=0
        for (s,target) in repairs {
            type(s)
            if text == target+" " { correct+=1; continue }
            let original=text
            let choices=t.displayedOptions
            var hit=false
            for choice in choices {
                type(s)
                t.choose(choice)
                if text == target+" " { hit=true; break }
            }
            if hit { offered+=1 }
            print(hit ? "One tap" : "Miss",s,"→",original)
        }
        print("Repair automatic",correct,"automatic or one tap",correct+offered,"of",repairs.count)
        let changed=preserve.filter { s in type(s);return text != s+" " }
        print("Unwanted changes",changed.count,"of",preserve.count,changed)
        precondition(Set(shorthandCases).count == 50)
        let altered = shorthandCases.filter { s in type("well "+s); return text != "well "+s+" " }
        let missed = shorthandCases.filter { s in p.swipe(Layout.path(s)).first != s }
        print("Shorthand typed unchanged",50-altered.count,"of 50",altered)
        print("Shorthand exact swipe including case",50-missed.count,"of 50",missed)
        let noisyShorthand = shorthandCases.enumerated().filter { j,w in p.swipe(gesture(w,j,true)).first != w }
        print("Shorthand noisy swipe including case",50-noisyShorthand.count,"of 50",noisyShorthand.map { $0.element })
        for w in ["ig","idk","if","ilk"] {
            let scores = (0..<50).map { j in p.swipe(gesture(w,j,true),after:"even").first ?? "" }
            print(w,"first after even",scores.filter { $0==w }.count,"of 50. Misses",Set(scores.filter { $0 != w }))
        }
        var repeated=0
        for raw in ["teh","wrold","tomorow","thnaks","keybaord","goinf","wqs","tomorroe"] {
            type(raw)
            precondition(text != raw+" ")
            precondition(t.undoLast() && text == raw)
            type(raw)
            if text != raw+" " { repeated+=1 }
        }
        print("Repeated after undo",repeated,"of 8")
        // Same keys, opposite biases for fast and slow taps. Evaluate held-out border contacts.
        var profile=TouchProfile()
        let keys=Array("wertyuio")
        for _ in 0..<18 {
            for fast in [true,false] {
                let samples=keys.map { c -> TouchProfile.Tap in
                    let p=Layout.centers[c]!
                    return .init(point:Point(p.x+(fast ? 0.24 : -0.24),p.y),fast:fast)
                }
                profile.learn(samples,word:String(keys))
            }
        }
        var hits=0, total=0
        for fast in [true,false] {
            for c in keys {
                let q=Layout.centers[c]!
                for step in 0..<20 {
                    let x=q.x+(fast ? 1 : -1)*(0.40+Double(step)*0.015)
                    let raw=Array(Layout.rows[0])[Int(x)]
                    let result=profile.key(raw,tap:.init(point:Point(x,q.y),fast:fast))
                    if result==c { hits+=1 }
                    total+=1
                }
            }
        }
        print("Speed-dependent border taps",hits,"of",total)
    }
}
