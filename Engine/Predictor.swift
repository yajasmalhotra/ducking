import Foundation

struct Point: Equatable {
    let x, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    func distance(_ b: Self) -> Double { hypot(x-b.x,y-b.y) }
}

enum Layout {
    static let rows = ["qwertyuiop","asdfghjkl","zxcvbnm"]
    static let centers: [Character:Point] = {
        var result = [Character:Point]()
        for (y,row) in rows.enumerated() {
            for (x,c) in row.enumerated() {
                result[c] = Point(Double(x) + (10-Double(row.count))/2 + 0.5,Double(y)+0.5)
            }
        }
        return result
    }()
    static func path(_ word: String) -> [Point] { word.compactMap { centers[$0] } }
}

final class Predictor {
    private struct Word {
        let text: String
        let letters: [Character]
        let prior: Double
    }
    private var words = [Word]()
    // These are intentional spellings, including short informal words.
    // The same policy applies before touch remapping, in phrase search,
    // and when an otherwise plausible swipe is biased by context.
    static let shorthand: Set<String> = Set("""
        ig idk ik idc ikr iktr iykyk idrk idrc idek idts idgaf
        idgaff idm ikyk ikywim ily ilysm ilyt ly lysm imy imysm jk
        jkjk jsyk lmk hmu hml wyd wya wydm wdym wym wbu wsg
        wtw wtv wyll hru hyd hby hbu sup nm nmu nvm nbd
        nty gtg ttyl ttyt cya brb afk bbl bbs omw otw eta
        asap dm dms pm pms gc fyi fwiw imo imho iirc afaik
        afaict tbh tbf tbr tbt tbqh ngl icl lowkey highkey lowk fr
        frfr rn irl btw bff bffs bs bffr smh smfh istg ong
        omm tldr tlc tmi pov fomo ootd grwm ama til icymi aita
        tysm ty tyvm yw yvw tyty thx thnx np dw mb sry
        myb pls plz lol lmao lmfao rofl lmaoo ijbol omg omfg wtf
        wth tf af stfu gtfo ofc obv obvi fs fsfs fsho fasho
        fosho js bc bcs cuz cos abt rly prob probs prolly ppl
        pplz msg msgs tmr tmrw tn yday bday smth sumn sth tdy
        tho thru otp ft nvr ye yo nah yup yep ok kk
        k u ur urs r y yall finna tryna imma ima ion
        iont bet bruh bro fam deadass boutta gotta wanna kinda sorta lemme
        gimme dunno nahh yessir dawg sis bruv aight ight ayo wassup jus
        wit ain vibin chillin bussin fwm srs srsly obvs def lit sus
        mid slay cap gg ggs gl glhf wp ez fps npc op
        pog alt tgif wfh pto ooo eod eow cob tbd tba wip
        rsvp mkay lolol
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))
    // Only a few landmarks distinguish short swipes. Subtitle rankings
    // include initials and names, and the book model includes Roman numerals.
    // Supplement conversational ranks with everyday words and contractions
    // underrepresented in both sources. These are swipe-only additions.
    private static let everyday = Set("""
        hi ya yo ok uh ah oh eh um aw ow ha em ma pa mr dr ex tv id ai bf gf
        app add ago atm api aww bae bag bar bat bed bee bin bit bot box bro bug bus cab
        cat cop cow cup dad day dig diy doc dog dry due egg end fan far fat fix fly fry fun
        gas gay gel gif gon gps gym hat hit hot hug ice ios job joy kid lab leg lil lip
        low mac mad map max mix mom net new omg owe pay pen pet pic pin pop pro put
        raw red run sad sat say see set sit sky sum sun tap tax tea tip top try ugh
        van vid wet win wow yay yea yep yes yet yum zip
        i'm i'd i'll i've he's she's it's that's what's how's who's let's we're we'll we've
        they're they'll they've you're you'll you've there's here's where's when's why's
        ain't can't don't won't isn't aren't wasn't weren't haven't hasn't hadn't
        couldn't wouldn't shouldn't didn't doesn't y'all
        apps battery batteries browser charger charging clipboard coding desktop
        download downloads earbuds hotspot install invoice keyboard laptop login logout
        messaging mute notification notifications offline online paste pickup reminder
        reschedule router screen screenshot shortcut streaming tablet texting typing
        unmute upload username voicemail wifi wireless
        avocado bagel bakery berries blueberry breakfast bubble burger burrito cereal
        chocolate coffee fries grocery groceries latte lunch noodles pasta pizza salad
        sandwich smoothie snack snacks sparkling sushi taco tacos yogurt
        biking commute delivery errands hiking intersection parking pharmacy sneakers
        subway takeout traffic uber workout
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))
    // Keyed by first and last letter. Extra entries stay out of tap autocorrection.
    private struct Stroke {
        let text: String
        let prior: Double
        let bonus: Double
    }
    private var strokes = Array(repeating:[Stroke](),count:26*26)
    private var personal = [String:String]()
    private var extra = [Int:[Stroke]]()
    func setPersonal(_ words:[String]) {
        personal.removeAll()
        extra.removeAll()
        for word in words {
            let text = word.lowercased()
            guard text.utf8.count > 1, text.utf8.allSatisfy({ (97...122).contains($0) }),
                  let a = text.utf8.first, let b = text.utf8.last else { continue }
            personal[text] = word
            let bucket = Int(a-97)*26+Int(b-97)
            if !strokes[bucket].contains(where:{ $0.text == text }) {
                extra[bucket,default:[]].append(Stroke(text:text,prior:8,bonus:0.32))
            }
        }
    }
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
    private static let keys = alphabet.map { Layout.centers[$0]! }
    private func index(_ text: String, prior: Double) {
        guard let a = text.utf8.first, let b = text.utf8.last,
              (97...122).contains(a), (97...122).contains(b), text.utf8.count > 1 else { return }
        let bucket = Int(a-97)*26+Int(b-97)
        strokes[bucket].append(Stroke(text:text,prior:prior,bonus:everydayBonus(text)))
    }
    private(set) var pairs = [String:[String:Double]]()
    private(set) var known = Set<String>()
    private var recognized = Set<String>()
    private var common = Set<String>()
    private var terms = [String:String]()
    init(_ data: String, directory: URL? = nil) {
        if let directory {
            func read(_ name: String) -> String {
                (try? String(contentsOf:directory.appendingPathComponent(name),encoding:.utf8)) ?? ""
            }
            let ranked = read("recognized.txt").split(separator:"\n").filter { !$0.hasPrefix("#") }.map(String.init)
            recognized = Set(ranked)
            // Allow a broader vocabulary for longer, more distinctive paths.
            for (rank,word) in ranked.prefix(12000).enumerated() {
                let limit: Int
                switch word.utf8.count {
                case 0,1: continue
                case 2: limit = 300
                case 3: limit = 1500
                case 4: limit = 4000
                case 5: limit = 6000
                default: limit = 12000
                }
                if rank < limit { common.insert(word) }
            }
            for word in read("terms.txt").split(whereSeparator: { $0.isWhitespace }) {
                terms[word.lowercased()] = String(word)
            }
        }
        for token in Self.shorthand where terms[token] == nil { terms[token] = token }
        for line in data.split(separator:"\n") {
            let f = line.split(separator:"\t")
            guard let last = f.last, let n = Double(last) else { continue }
            let w = String(f[0])
            if f.count == 3 {
                pairs[w,default:[:]][String(f[1])] = log1p(n)
            } else if f.count == 2 {
                known.insert(w)
                words.append(Word(text:w,letters:Array(w),prior:log1p(n)))
            }
        }
        // Model-only builds lack the ranked resource. Keep the base model usable.
        if recognized.isEmpty { common = known }
        common.formUnion(Self.everyday)
        // Supplemental entries can be swiped and suggested, but never
        // become automatic replacements solely because they are listed.
        for term in terms.keys.sorted() where !known.contains(term) && term.count >= 2 && term.allSatisfy({ $0.isLetter }) {
            words.append(Word(text:term,letters:Array(term),prior:log(12.0)))
        }
        for w in words { index(w.text,prior:w.prior) }
        // Include conversational two-letter words such as "hi". Other
        // two-letter subtitle fragments stay out even in full vocabulary mode.
        for w in recognized.union(Self.everyday).sorted() where !known.contains(w) && terms[w] == nil {
            guard (3...18).contains(w.utf8.count) || (w.utf8.count == 2 && common.contains(w)) else { continue }
            index(w,prior:common.contains(w) ? log(12.0) : -3)
        }
    }
    static func sample(_ points: [Point]) -> [Point] {
        guard let first = points.first else { return [] }
        var length = [0.0]
        for (a,b) in zip(points,points.dropFirst()) { length.append(length.last! + a.distance(b)) }
        guard let total = length.last, total > 0 else { return Array(repeating:first,count:24) }
        var j = 1
        return (0..<24).map { i in
            let target = total*Double(i)/23
            while j < length.count-1 && length[j] <= target { j += 1 }
            let a = points[j-1], b = points[j]
            let t = (target-length[j-1])/max(0.000001,length[j]-length[j-1])
            return Point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
        }
    }
    private func rank(_ previous: String, _ cost: (Word)->Double?) -> [String] {
        let context = pairs[previous.lowercased()]
        var best = [(String,Double)]()
        for word in words {
            guard let distance = cost(word) else { continue }
            let score = distance - word.prior*0.065 - (context?[word.text] ?? 0)*0.19
            if best.count == 3 && best[2].1 <= score { continue }
            best.append((word.text,score))
            best.sort { $0.1 < $1.1 }
            if best.count > 3 { best.removeLast() }
        }
        return best.map { $0.0 }
    }
    // Banded dynamic time warping lets one rounded or overshot corner
    // shift the next turn without moving the rest of the word out of phase.
    private static func flexibleFit(_ trail:[Point],keys:[Point]) -> Double {
        let n = trail.count
        var prior = Array(repeating:Double.infinity,count:n+1)
        var row = prior
        var best = Double.infinity
        for rounding in [0.0,0.08,0.16] {
            if keys.count < 3 && rounding > 0 { break }
            var shape = keys
            if rounding > 0 {
                for i in 1..<(keys.count-1) {
                    let a = keys[i-1], b = keys[i], c = keys[i+1]
                    shape[i] = Point(b.x+rounding*(a.x+c.x-2*b.x),b.y+rounding*(a.y+c.y-2*b.y))
                }
            }
            let reference = sample(shape)
            prior[0] = 0
            for j in 1...n { prior[j] = .infinity }
            for i in 1...n {
                let lo = max(1,i-3), hi = min(n,i+3)
                row[lo-1] = .infinity
                if hi < n { row[hi+1] = .infinity }
                for j in lo...hi {
                    let d = trail[i-1].distance(reference[j-1])
                    let cost = d < 0.35 ? d*d/0.7 : d-0.175
                    row[j] = cost + min(prior[j-1],min(prior[j],row[j-1])+0.1)
                }
                swap(&row,&prior)
            }
            best = min(best,prior[n]/4.5+rounding*0.85)
        }
        let ends = trail[0].distance(keys[0])+trail[n-1].distance(keys[keys.count-1])
        return best + 0.38*ends
    }

    // A zero bonus marks a full-vocabulary entry. Short technical terms
    // compete only when common in conversation or personally learned.
    private func everydayBonus(_ word:String) -> Double {
        if personal[word] != nil { return 0.32 }
        if Self.shorthand.contains(word) { return 0.23 }
        if common.contains(word) { return 0.24 }
        if word.utf8.count >= 4 && terms[word] != nil { return 0.15 }
        return 0
    }

    func swipe(_ points: [Point], after previous: String = "", memory:EditMemory? = nil, preferCommon:Bool = true,
               habits:TypingHabits? = nil, phrasePrefix:[String] = []) -> [String] {
        let trail = Self.sample(points)
        guard let a = trail.first, let b = trail.last else { return [] }
        let context = pairs[previous.lowercased()]
        let shortlist = 18
        let hasHistory = habits?.hasHistory == true || memory?.hasSwipeExamples == true
        typealias Match = (text:String,score:Double,prior:Double)
        var best = [Match](), restrictedMatches = [Match]()
        func ordered(_ lhs:Match,_ rhs:Match) -> Bool {
            lhs.score == rhs.score ? lhs.text < rhs.text : lhs.score < rhs.score
        }
        var path = [Point](), lengths = [Double](), template = [Point]()
        // Compare both the straight polyline and a path with rounded turns.
        // Short paths and repeated letters retain their actual endpoints.
        func error(_ rounding: Double, cutoff: Double) -> Double {
            lengths.removeAll(keepingCapacity:true)
            lengths.append(0)
            template.removeAll(keepingCapacity:true)
            template.append(path[0])
            for i in 1..<path.count {
                var q = path[i]
                if rounding > 0 && i+1 < path.count {
                    let before = path[i-1], after = path[i+1]
                    q = Point(q.x+(before.x+after.x-2*q.x)*rounding,q.y+(before.y+after.y-2*q.y)*rounding)
                }
                lengths.append(lengths[i-1]+template[i-1].distance(q))
                template.append(q)
            }
            var j = 1, total = 0.0
            let step = lengths.last!/Double(trail.count-1)
            for i in 1..<(trail.count-1) {
                let target = step*Double(i)
                while j < lengths.count-1 && lengths[j] <= target { j += 1 }
                let t = (target-lengths[j-1])/max(0.000001,lengths[j]-lengths[j-1])
                let u = template[j-1], v = template[j]
                let dx = u.x+(v.x-u.x)*t-trail[i].x, dy = u.y+(v.y-u.y)*t-trail[i].y
                total += (dx*dx+dy*dy).squareRoot()
                if total >= cutoff*5 { break }
            }
            return total/5
        }
        for (i,start) in Self.keys.enumerated() where start.distance(a) < 1.45 {
            for (j,end) in Self.keys.enumerated() where end.distance(b) < 1.45 {
                let endpoints = (start.distance(a)+end.distance(b))*0.94
                let bucket = i*26+j
                let candidates = extra[bucket].map { strokes[bucket] + $0 } ?? strokes[bucket]
                for stroke in candidates {
                    let restricted = preferCommon && stroke.bonus == 0 && personal[stroke.text] == nil
                    if restricted && !hasHistory { continue }
                    let language = stroke.prior*0.055 + (context?[stroke.text] ?? 0)*0.14
                    let bias = endpoints + 0.035*Double(stroke.text.utf8.count) - language - (preferCommon ? stroke.bonus : 0)
                    let limit = best.count < shortlist ? Double.infinity : best[shortlist-1].score-bias
                    guard limit > 0 else { continue }
                    path.removeAll(keepingCapacity:true)
                    for byte in stroke.text.utf8 where (97...122).contains(byte) {
                        path.append(Self.keys[Int(byte-97)])
                    }
                    let direct = error(0,cutoff:limit)
                    let softened = path.count > 2 ? error(0.095,cutoff:min(limit,direct))+0.07 : direct
                    let curved = path.count > 2 ? error(0.18,cutoff:min(limit,direct,softened))+0.19 : direct
                    let score = bias + min(direct,softened,curved)
                    if best.count == shortlist && score >= best[shortlist-1].score { continue }
                    if restricted {
                        restrictedMatches.append((stroke.text,score,stroke.prior))
                        continue
                    }
                    best.append((stroke.text,score,stroke.prior))
                    best.sort(by:ordered)
                    if best.count > shortlist { best.removeLast() }
                }
            }
        }
        // A second shortlist keeps dictionary noise from crowding out
        // everyday words and bounds the number of local history lookups.
        if !restrictedMatches.isEmpty {
            restrictedMatches.sort(by:ordered)
            for hit in restrictedMatches.prefix(shortlist) {
                if best.count == shortlist && hit.score > best[shortlist-1].score { break }
                if (habits?.bonus(hit.text,after:[]) ?? 0) > 0 || (memory?.swipeBoost(hit.text,trail:trail) ?? 0) > 0 {
                    best.append(hit)
                    best.sort(by:ordered)
                    if best.count > shortlist { best.removeLast() }
                }
            }
        }
        // Only run the more expensive alignment on plausible candidates.
        let length = zip(trail,trail.dropFirst()).reduce(0.0) { $0 + $1.0.distance($1.1) }
        // Compare every candidate for this gesture with the same weights.
        // Short gestures have fewer turns, so their endpoints matter more.
        let short = max(0,min(1,(6-length)/3))
        // On a nearly straight swipe, crossing a third key is weak evidence
        // for typing it. Measure deviation from the actual start-to-end line
        // at equal distances along the stroke, including any backtracking.
        let deviation = trail.indices.reduce(0.0) { maximum,i in
            let t = Double(i)/Double(trail.count-1)
            let line = Point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
            return max(maximum,line.distance(trail[i]))
        }
        let straight = max(0,min(1,(0.60-deviation)/0.25))
        for i in best.indices {
            let keys = Layout.path(best[i].text)
            let fit = Self.flexibleFit(trail,keys:keys)
            let evidence = min(0.65,(context?[best[i].text] ?? 0)*0.1)
            let frequency = best[i].prior * (0.052-0.027*short)
            let informal = Self.shorthand.contains(best[i].text) ? 0.07 : 0
            let word = best[i].text
            let learned = memory?.swipeBoost(word,trail:trail) ?? 0
            let everyday = preferCommon ? everydayBonus(word) * min(1,fit*2) * (1-0.75*short) : 0
            var cost = (0.22+short*0.15)*best[i].score + fit
            // Repeated letters share the same path ("bf" and "bff").
            if preferCommon, let start = keys.first, let end = keys.last,
               start != end, keys.drop(while:{ $0 == start }).allSatisfy({ $0 == end }) {
                let miss = max(a.distance(start),b.distance(end))
                cost -= straight * max(0,min(1,(0.68-miss)/0.25)) * 1.15
                // A finger can pass through the second key, overshoot by
                // one key and come back. Price that as a lift error only if
                // the approach was direct. A well-traced turn still wins.
                if a.distance(start) < 0.5, cost > 1, length <= a.distance(end)+2.2 {
                    for j in trail.indices.dropFirst(trail.count/3) {
                        let distance = trail[j].distance(end)
                        guard distance < 0.42 else { continue }
                        let traveled = length*Double(j)/Double(trail.count-1)
                        guard traveled < a.distance(trail[j])+0.4,
                              trail[j...].allSatisfy({ $0.distance(end) <= 1.1 }) else { continue }
                        let liftCost = 1 + a.distance(start) + distance + 0.1*(length-traveled)
                        cost = min(cost,liftCost)
                    }
                }
            }
            best[i].score = cost - frequency - evidence - informal - everyday - learned
        }
        best.sort(by:ordered)
        // Personal usage only settles close calls. Keep explicit corrections
        // stronger and never promote a word with a distant gesture.
        if let habits, let lead = best.first?.score {
            for i in best.indices where best[i].score-lead < 0.62 {
                best[i].score -= habits.bonus(best[i].text,after:phrasePrefix)
            }
            best.sort(by:ordered)
        }
        return best.prefix(3).map {
            personal[$0.text] ?? (known.contains($0.text) || Self.shorthand.contains($0.text) ? $0.text : terms[$0.text] ?? $0.text)
        }
    }
    // Keep both gestures in the decision. A frequent phrase alone cannot
    // override a clearly better first path.
    func reconsider(_ path: [Point], alternatives: [String], next: String) -> String? {
        let trail = path.count == 24 ? path : Self.sample(path)
        guard trail.count == 24, let original = alternatives.first else { return nil }
        func score(_ word: String) -> Double {
            let shape = Self.sample(Layout.path(word.lowercased()))
            guard shape.count == 24 else { return -.infinity }
            let error = zip(shape,trail).reduce(0.0) { $0 + $1.0.distance($1.1) }
            let ends = shape[0].distance(trail[0])+shape[23].distance(trail[23])
            let evidence = pairs[word.lowercased()]?[next.lowercased()] ?? 0
            return evidence*0.34 - error/6 - ends*0.85
        }
        guard !Self.shorthand.contains(original.lowercased()) else { return nil }
        let baseline = score(original)
        return alternatives.dropFirst().filter {
            (pairs[$0.lowercased()]?[next.lowercased()] ?? 0) >= log(10.0) && score($0) > baseline + 0.45
        }.max { score($0) < score($1) }
    }
    func suggest(_ input: String, after previous: String = "") -> [String] {
        let s = input.lowercased(), chars = Array(s)
        guard chars.count <= 24 else { return [] }
        if Self.protectedCase(input) { return [input] }
        if Self.shorthand.contains(s) { return [input] }
        if let canonical = terms[s], !known.contains(s) {
            return canonical == input ? [input] : [input,canonical]
        }
        let exact = recognizes(s)
        var suggestions = rank(previous) { word in
            if s.isEmpty { return 0 }
            if word.text == s { return -2 }
            if word.text.hasPrefix(s) { return 0.17*Double(word.letters.count-chars.count) }
            guard chars.count >= 2, abs(chars.count-word.letters.count)<=2 else { return nil }
            if chars.first != word.letters.first && chars.last != word.letters.last { return nil }
            let edits = Self.distance(chars,word.letters)
            guard edits <= (chars.count >= 5 ? 2 : 1) else { return nil }
            let nearby = edits == 1 && chars.count == word.letters.count && zip(chars,word.letters).allSatisfy { a,b in
                guard let x = Layout.centers[a], let y = Layout.centers[b] else { return a == b }
                return x.distance(y) < 1.3
            }
            return Double(edits) - (nearby ? 0.28 : 0) + (exact ? 0.45 : 0)
        }
        suggestions = suggestions.map { known.contains($0) ? $0 : terms[$0] ?? $0 }
        if exact && !suggestions.contains(s) { suggestions.insert(input,at:0) }
        if let canonical = terms[s], canonical != input, !suggestions.contains(canonical) {
            suggestions.insert(canonical,at:min(1,suggestions.count))
        }
        return Array(suggestions.prefix(3))
    }
    // Optimal string alignment distance, including adjacent transpositions.
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var prev = Array(0...b.count), older = prev
        for i in a.indices {
            var row = [i+1]
            for j in b.indices {
                var n = min(prev[j+1]+1,row[j]+1,prev[j]+(a[i] == b[j] ? 0 : 1))
                if i>0 && j>0 && a[i]==b[j-1] && a[i-1]==b[j] { n = min(n,older[j-1]+1) }
                row.append(n)
            }
            older = prev
            prev = row
        }
        return prev.last!
    }
}

// Coordinates use key widths and row heights. Persist means and weights only.
struct TouchProfile: Codable {
    struct Tap {
        let point: Point
        let fast: Bool
        let origin: Point?
        init(point:Point, fast:Bool, origin:Point? = nil) {
            self.point = point
            self.fast = fast
            self.origin = origin
        }
    }
    private struct Mean: Codable {
        var x = 0.0, y = 0.0, count = 0.0
        mutating func add(_ dx: Double, _ dy: Double) {
            count = min(48,count+1)
            x += (dx-x)/count
            y += (dy-y)/count
        }
    }
    private var offsets = [String:Mean]()
    private func buckets(_ letter: Character, _ center: Point, _ fast: Bool, _ origin: Point?) -> [String] {
        let side = center.x < 5 ? "left" : "right"
        let pace = fast ? ".fast" : ".slow"
        var ids = [side,String(letter),side+pace,String(letter)+pace]
        if let origin, fast {
            let dx = center.x-origin.x, dy = center.y-origin.y
            if abs(dx) + abs(dy) > 0.75 {
                let direction = abs(dx) >= abs(dy) ? (dx > 0 ? "right" : "left") : (dy > 0 ? "down" : "up")
                ids.append(side+".fromMotion."+direction)
            }
        }
        return ids
    }
    mutating func learn(_ taps: [Tap], word: String) {
        let letters = word.lowercased()
        guard taps.count == letters.count, !taps.isEmpty else { return }
        for (c,t) in zip(letters,taps) {
            guard let center = Layout.centers[c], t.point.distance(center) < 0.80 else { continue }
            for id in buckets(c,center,t.fast,t.origin) {
                offsets[id,default:Mean()].add(t.point.x-center.x,t.point.y-center.y)
            }
        }
    }
    func center(_ c: Character, fast: Bool, origin: Point? = nil) -> Point? {
        guard let base = Layout.centers[c] else { return nil }
        var x = 0.0, y = 0.0
        for id in buckets(c,base,fast,origin) {
            guard let m = offsets[id] else { continue }
            let weight = m.count/(m.count+10)
            x += (m.x-x)*weight
            y += (m.y-y)*weight
        }
        let scale = 1/max(1,hypot(x,y)/0.24)
        return Point(base.x+x*scale,base.y+y*scale)
    }
    // Use the learned offset at the endpoints only. Interior swipe samples
    // need not be aimed at keys and must never be used as training labels.
    func normalizeSwipe(_ path: [Point]) -> [Point] {
        guard path.count > 1, !offsets.isEmpty else { return path }
        var copy = path
        for i in [0,path.count-1] {
            let point = path[i]
            if let (letter,base) = Layout.centers.min(by:{ $0.value.distance(point) < $1.value.distance(point) }),
               let corrected = center(letter,fast:true) {
                copy[i] = Point(point.x-(corrected.x-base.x)*0.5,point.y-(corrected.y-base.y)*0.5)
            }
        }
        return copy
    }
    func key(_ raw: Character, tap: Tap) -> Character {
        // Trust the central rectangle, including its corners. Only consult
        // the learned offsets in the thin band near another target.
        let radius = tap.fast ? 0.405 : 0.375
        guard let original = Layout.centers[raw],
              max(abs(original.x-tap.point.x),abs(original.y-tap.point.y)) > radius,
              let adjusted = center(raw,fast:tap.fast,origin:tap.origin) else { return raw }
        var result = raw, best = adjusted.distance(tap.point)-0.035
        for (c,base) in Layout.centers where c != raw && base.distance(tap.point) < 0.78 {
            guard let target = center(c,fast:tap.fast,origin:tap.origin) else { continue }
            let distance = target.distance(tap.point)
            if distance < best { result = c; best = distance }
        }
        return result
    }
}

extension Predictor {
    static func protectedCase(_ s: String) -> Bool {
        s.dropFirst().contains(where: { $0.isUppercase }) || s.contains { !$0.isLetter && $0 != "'" }
    }
    func isTerm(_ s:String) -> Bool { terms[s] != nil }
    func recognizes(_ s: String) -> Bool {
        let w = s.lowercased()
        if w.count >= 5, w.hasSuffix("in"), recognized.contains(w+"g") || known.contains(w+"g") { return true }
        return known.contains(w) || recognized.contains(w) || terms[w] != nil
    }
    func correction(_ input: String, after previous: String, taps: [TouchProfile.Tap], profile: TouchProfile) -> String? {
        let s = input.lowercased(), chars = Array(s)
        guard (3...22).contains(chars.count), !Self.protectedCase(input), !recognizes(s),
              chars.allSatisfy({ Layout.centers[$0] != nil }) else { return nil }
        // Repeated letters can be expressive ("noooo", "heyyy").
        for i in 2..<chars.count {
            if chars[i] == chars[i-1] && chars[i] == chars[i-2] { return nil }
        }
        let context = pairs[previous.lowercased()] ?? [:]
        var best = -Double.infinity, runner = best, result: String?
        for word in words where abs(word.letters.count-chars.count) <= 1 {
            let w = word.letters
            guard (chars.first == w.first || chars.last == w.last), known.contains(word.text),
                  Self.distance(chars,w) == 1, w.count >= 2 else { continue }
            let pair = context[word.text] ?? 0
            var score = word.prior*0.19 + min(pair,5)*0.44
            if chars.count == w.count {
                let diff = chars.indices.filter { chars[$0] != w[$0] }
                if diff.count == 2 { score += 1.55 }
                else if let i = diff.first, let a = Layout.centers[chars[i]], let b = Layout.centers[w[i]] {
                    guard a.distance(b) <= 1.35 else { continue }
                    score += 0.82
                    if taps.count == chars.count, let center = profile.center(w[i],fast:taps[i].fast,origin:taps[i].origin) {
                        score += max(-0.6,min(0.9,(0.87-center.distance(taps[i].point))*2))
                    }
                } else { continue }
            } else {
                guard chars.count >= 4 else { continue }
                score += 0.55
            }
            if score > best {
                runner = best
                best = score
                result = word.text
            } else { runner = max(runner,score) }
        }
        guard best >= 1.55, best-runner >= 0.48 else { return nil }
        return result
    }
}
