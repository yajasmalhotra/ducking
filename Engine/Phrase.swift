import Foundation
import CryptoKit

// Bounded local preferences, keyed by the exact edit. Never store the text of
// either side of a correction. This is a local preference, not a security boundary.
struct EditMemory {
    private let store: UserDefaults?
    private let key: SymmetricKey
    private var edits: [Data]
    private struct SwipeExample: Codable {
        let word: Data
        let cells: [Data]
        let count: Int
        // Older examples contain only a target and coarse cells.
        let detail: [Data]?
        let rejected: Data?
        let scope: Data?
    }
    struct SwipeMatch {
        let boost: Double
        let rejected: Data?
        let precise: Bool
    }
    private var swipes: [SwipeExample] = []
    private static let examples = "ducking.swipeExamples.v1"
    private static let list = "ducking.preferences.v1"
    private static let seed = "ducking.preferences.seed"
    init(_ store: UserDefaults?) {
        self.store = store
        if let data = store?.data(forKey:Self.seed) {
            key = SymmetricKey(data:data)
        } else {
            key = SymmetricKey(size:.bits256)
        }
        edits = store?.array(forKey:Self.list) as? [Data] ?? []
        if let data = store?.data(forKey:Self.examples),
           let saved = try? JSONDecoder().decode([SwipeExample].self,from:data) {
            swipes = Array(saved.suffix(64))
        }
    }
    private func tag(_ from:String,_ to:String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for:Data((from.lowercased()+"\0"+to.lowercased()).utf8),using:key))
    }
    func contains(_ from:String,_ to:String) -> Bool {
        !edits.isEmpty && edits.contains(tag(from,to))
    }
    private func spellingKey(_ winner:String, prefix:[String]) -> String {
        if prefix.isEmpty { return "swipe:"+winner }
        return "spelling:"+prefix.suffix(2).joined(separator:" ")+":"+winner
    }
    mutating func rememberSwipe(_ winner:String, as word:String, prefix:[String]?) {
        remember(spellingKey(winner,prefix:prefix ?? []),word)
    }
    func preferredSwipe(_ winner:String, among choices:[String], prefix:[String]) -> Int? {
        guard !edits.isEmpty else { return nil }
        for length in stride(from:min(2,prefix.count),through:0,by:-1) {
            let key = spellingKey(winner,prefix:Array(prefix.suffix(length)))
            let tags = choices.map { tag(key,$0) }
            for id in edits.reversed() {
                if let index = tags.firstIndex(of:id) { return index }
            }
        }
        return nil
    }
    mutating func remember(_ from:String,_ to:String) {
        let id = tag(from,to)
        edits.removeAll { $0 == id }
        edits = Array(edits.suffix(127)) + [id]
        store?.set(key.withUnsafeBytes { Data($0) },forKey:Self.seed)
        store?.set(edits,forKey:Self.list)
    }
    // Two staggered grids make small changes near a cell boundary tolerable.
    // Store only keyed fingerprints, never raw paths or the replacement text.
    private func cells(_ trail:[Point]) -> [Data] {
        var result = [Data]()
        for i in [0,4,8,12,16,20,23] {
            for shift in [0.0,0.5] {
                let x = Int(floor(trail[i].x/1.25+shift))
                let y = Int(floor(trail[i].y/1.25+shift))
                result.append(tag("cell-\(i)-\(shift)","\(x),\(y)"))
            }
        }
        return result
    }
    private func similarity(_ a:[Data],_ b:[Data]) -> Double {
        guard a.count == 14, b.count == 14 else { return 0 }
        var hits = 0
        for i in stride(from:0,to:14,by:2) {
            if a[i] == b[i] || a[i+1] == b[i+1] { hits += 1 }
        }
        return hits == 7 ? 1 : hits == 6 ? 0.65 : 0
    }
    // Compare five landmarks on a finer grid, including both endpoints. Neighboring
    // bins tolerate jitter without storing coordinates or an ordered path.
    private func detail(_ trail:[Point], offset:Int = 0) -> [Data] {
        var result = [Data]()
        for i in [0,6,12,17,23] {
            result.append(tag("swipe-x-\(i)",String(Int(floor(trail[i].x*7))+offset)))
            result.append(tag("swipe-y-\(i)",String(Int(floor(trail[i].y*7))+offset)))
        }
        return result
    }
    func swipeID(_ word:String) -> Data { tag("swipe-word",word) }
    private func scope(_ prefix:[String]) -> Data {
        tag("swipe-prefix",prefix.suffix(2).joined(separator:" "))
    }

    // Evaluate the saved examples once per gesture. Most shapes have no
    // matching examples and never need the finer grid or per-word lookup.
    func matchingSwipes(_ trail:[Point], prefix:[String]) -> [Data:SwipeMatch] {
        guard !swipes.isEmpty, trail.count == 24 else { return [:] }
        let shape = cells(trail)
        var matches = [Data:SwipeMatch]()
        var probes = [[Data]]()
        let context = scope(prefix)
        let previous = prefix.count > 1 ? scope(Array(prefix.suffix(1))) : nil
        for sample in swipes {
            guard sample.scope == nil || sample.scope == context || sample.scope == previous else { continue }
            let fraction = similarity(sample.cells,shape)
            guard fraction > 0 else { continue }
            var precise = false
            if let detail = sample.detail, detail.count == 10 {
                if probes.isEmpty { probes = (-1...1).map { self.detail(trail,offset:$0) } }
                precise = detail.indices.allSatisfy { i in probes.contains { $0[i] == detail[i] } }
            }
            let count = Double(min(3,max(1,sample.count)))
            let boost = precise ? 1.1+0.32*count : fraction*(0.58+0.27*count)
            if let existing = matches[sample.word], existing.boost > boost { continue }
            matches[sample.word] = SwipeMatch(boost:boost,rejected:sample.rejected,precise:precise)
        }
        return matches
    }
    func swipeBoost(_ word:String, trail:[Point]) -> Double {
        matchingSwipes(trail,prefix:[])[swipeID(word)]?.boost ?? 0
    }
    mutating func teachSwipe(_ trail:[Point], from:String, to:String, prefix:[String]? = []) {
        guard trail.count == 24, from.lowercased() != to.lowercased() else { return }
        let word = swipeID(to), rejected = swipeID(from)
        let shape = cells(trail), context = prefix.map(scope)
        var count = 1
        let previous = swipes
        swipes = previous.filter { sample in
            guard sample.word == word || sample.word == rejected,
                  sample.scope == nil || sample.scope == context,
                  similarity(sample.cells,shape) > 0 else { return true }
            if sample.word == word { count = min(3,sample.count+1) }
            return false
        }
        swipes = Array(swipes.suffix(63)) + [SwipeExample(word:word,cells:shape,count:count,
            detail:detail(trail),rejected:rejected,scope:context)]
        store?.set(key.withUnsafeBytes { Data($0) },forKey:Self.seed)
        if let data = try? JSONEncoder().encode(swipes) { store?.set(data,forKey:Self.examples) }
    }
    mutating func clear() {
        store?.removeObject(forKey:Self.examples)
        store?.removeObject(forKey:Self.list)
        store?.removeObject(forKey:Self.seed)
        self = EditMemory(store)
    }
}

// Aggregate frequencies only. The order of individual messages and the
// spellings of words never go into this store. Use a separate reset key
// so a user can erase usage without losing explicit swipe corrections.
struct TypingHabits {
    private static let list = "ducking.typingHabits.v1"
    private static let seed = "ducking.typingHabits.seed"
    private let store: UserDefaults?
    private let key: SymmetricKey
    private var counts: [String:Int]
    private var completed: Int
    var hasHistory:Bool { !counts.isEmpty }
    // In-memory word candidates only. The persisted model remains the same
    // bounded set of keyed frequency counts used for swipe ranking.
    private var candidates = Set<String>()
    var needsCandidates:Bool { counts.values.lazy.filter { $0 >= 2 }.prefix(2).count == 2 }
    private func count(_ words:[String]) -> Int { counts[fingerprint(words)] ?? 0 }

    // Score vocabulary once off the typing path after a restart. Only
    // retain words common enough to appear in a learned completion.
    func frequentWords(in words:Set<String>) -> Set<String> {
        words.filter { count([$0]) >= 2 }
    }
    mutating func include(_ words:Set<String>) {
        for word in words where count([word]) >= 2 { candidates.insert(word) }
    }

    struct Ending {
        let word:String
        let second:String?
    }

    // Require a repeated, dominant continuation of this exact context.
    // A frequent word alone must never take over the suggestion strip.
    func ending(after prefix:[String]) -> Ending? {
        guard !prefix.isEmpty, !candidates.isEmpty else { return nil }
        func leader(_ context:[String], minimum:Int, share:Double) -> (String,Int)? {
            let exposures = count(context)
            guard exposures >= minimum else { return nil }
            var winner = "", best = 0, next = 0
            for word in candidates {
                let hits = count(context+[word])
                if hits > best { next = best; best = hits; winner = word }
                else if hits > next { next = hits }
            }
            guard best >= minimum, best >= next+2,
                  Double(best) >= share*Double(exposures) else { return nil }
            return (winner,best)
        }
        let cue = Array(prefix.suffix(2))
        guard let (first,hits) = leader(cue,minimum:3,share:cue.count == 1 ? 0.72 : 0.55) else { return nil }
        // Only extend from a single word. The full three-word sequence
        // must have been typed together, never spliced from two pairs.
        if cue.count == 1, hits >= 4,
           let (second,_) = leader(cue+[first],minimum:4,share:0.9),
           first != second, first.utf8.count+second.utf8.count <= 15 {
            return Ending(word:first,second:second)
        }
        return Ending(word:first,second:nil)
    }

    init(_ store:UserDefaults?) {
        self.store = store
        if let data = store?.data(forKey:Self.seed) {
            key = SymmetricKey(data:data)
            counts = store?.dictionary(forKey:Self.list) as? [String:Int] ?? [:]
            completed = counts.removeValue(forKey:"completed") ?? 0
        } else {
            key = SymmetricKey(size:.bits256)
            counts = [:]
            completed = 0
        }
    }

    private func fingerprint(_ words:[String]) -> String {
        let bytes = Data(words.joined(separator:" ").lowercased().utf8)
        return Data(HMAC<SHA256>.authenticationCode(for:bytes,using:key)).base64EncodedString()
    }

    mutating func record(_ window:[String]) {
        guard !window.isEmpty else { return }
        // Decay stale habits and bound the table, including for long sessions.
        if completed >= 512 || counts.count > 1021 {
            counts = counts.filter { $0.value > 1 }.mapValues { $0/2 }
            if counts.count > 768 {
                let keep = counts.sorted { $0.value > $1.value }.prefix(768)
                counts = Dictionary(uniqueKeysWithValues:keep.map { ($0.key,$0.value) })
            }
            completed = 0
            candidates = candidates.filter { count([$0]) >= 2 }
        }
        for length in 1...min(3,window.count) {
            let id = fingerprint(Array(window.suffix(length)))
            counts[id] = min(16,(counts[id] ?? 0)+1)
            if length == 1, (counts[id] ?? 0) >= 2, let word = window.last {
                candidates.insert(word.lowercased())
            }
        }
        completed += 1
        guard let store else { return }
        if store.data(forKey:Self.seed) == nil {
            store.set(key.withUnsafeBytes { Data($0) },forKey:Self.seed)
        }
        var saved = counts
        saved["completed"] = completed
        store.set(saved,forKey:Self.list)
    }

    func bonus(_ word:String, after context:[String]) -> Double {
        guard !counts.isEmpty else { return 0 }
        let window = Array(context.suffix(2))+[word]
        var best = 0.0
        for length in 1...window.count {
            let hits = counts[fingerprint(Array(window.suffix(length)))] ?? 0
            guard hits >= 2 else { continue }
            let weight = [0.28,0.46,0.62][length-1]
            best = max(best,weight*min(1,Double(hits-1)/4))
        }
        return best
    }

    mutating func clear() {
        store?.removeObject(forKey:Self.list)
        store?.removeObject(forKey:Self.seed)
        self = TypingHabits(store)
    }
}

extension Predictor {
    // Short, high-frequency chains only. A b/n/m can stand for a missed space.
    // Common intact words and slang win over any proposed segmentation.
    func splitRun(_ word:String) -> String? {
        let input = word.lowercased()
        guard (5...26).contains(input.count), !Self.protectedCase(word),
              !known.contains(input), !isTerm(input), input.allSatisfy({ $0.isASCII && $0.isLetter })
        else { return nil }
        let chars = Array(input)
        var results = [String:Double]()
        func walk(_ pos:Int, _ parts:[String], _ score:Double) {
            if pos == chars.count {
                if parts.count > 1 { results[parts.joined(separator:" ")] = score }
                return
            }
            guard parts.count < 4 else { return }
            for end in (pos+1)...min(chars.count,pos+14) {
                let part = String(chars[pos..<end])
                guard known.contains(part), part.count > 1 || part == "i" || part == "a" else { continue }
                var next = score
                if let last = parts.last {
                    guard let support = pairs[last]?[part], support >= log(31.0) else { continue }
                    next += support - 4.2
                }
                let chain = parts+[part]
                // Prefer leaving the remainder intact when two parses have
                // comparable support ("soon" versus "so on"). A misplaced
                // bottom-row tap is separate evidence for another break.
                let cost = end < chars.count && chain.count > 1 ? 0.9 : 0
                walk(end,chain,next-cost)
                if end+1 < chars.count, "bnm".contains(chars[end]) {
                    walk(end+1,chain,next+0.2)
                }
            }
        }
        walk(0,[],0)
        let ranked = results.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value >= 0,
              ranked.count == 1 || best.value-ranked[1].value > 0.5 else { return nil }
        return best.key
    }

    private static let contractions = [
        "ill":"I'll","im":"I'm","ive":"I've","id":"I'd","its":"it's","lets":"let's",
        "dont":"don't","cant":"can't","wont":"won't","couldnt":"couldn't","wouldnt":"wouldn't",
        "shouldnt":"shouldn't","didnt":"didn't","doesnt":"doesn't","isnt":"isn't",
        "arent":"aren't","havent":"haven't","wasnt":"wasn't","youre":"you're",
        "youll":"you'll","theyre":"they're","were":"we're","thats":"that's","whats":"what's"
    ]
    // Only offer ambiguous real words for review. Never silently change earlier text.
    func phraseSuggestion(_ input:[String]) -> (original:String, replacement:String)? {
        guard input.count >= 2 else { return nil }
        // Keep a repair visible as the user finishes the rest of the phrase.
        for i in (0..<(input.count-1)).reversed() {
            let raw = input[i], lower = raw.lowercased()
            let next = input[i+1].lowercased()
            guard let expanded = Self.contractions[lower],
                  let support = pairs[expanded.lowercased()]?[next],
                  support >= log(20.0), support > (pairs[lower]?[next] ?? 0)+1.1,
                  !(i > 0 && ["were","ill","its","well","id"].contains(lower)) else { continue }
            let fixed = raw.first?.isUppercase == true ? expanded.prefix(1).uppercased()+expanded.dropFirst() : expanded
            return (input[i...].joined(separator:" "),([fixed]+input[(i+1)...]).joined(separator:" "))
        }
        guard input.allSatisfy({ $0.allSatisfy(\.isLetter) }) else { return nil }
        if let last = input.last, !known.contains(last.lowercased()), !isTerm(last.lowercased()),
           let edges = pairs[input[input.count-2].lowercased()] {
            let candidates = edges.filter { candidate, support in
                support >= log(45.0) && abs(candidate.count-last.count)==1 && last.count>=5 &&
                Self.distance(Array(last.lowercased()),Array(candidate)) == 1
            }
            if candidates.count == 1,let candidate = candidates.first, last.first?.isLowercase == true {
                return (last,candidate.key)
            }
        }
        guard input.count >= 3 else { return nil }
        // Beam search over a short typed suffix. Keep the first word as an
        // anchor. Nearby substitutions require support from adjacent words.
        struct Path {
            var words:[String]
            var score:Double
            var changes:Int
        }
        let tokens = input.map { $0.lowercased() }
        var beam = [Path(words:[tokens[0]],score:0,changes:0)]
        for token in tokens.dropFirst() {
            var next = [Path]()
            let letters = Array(token)
            for path in beam {
                let edges = pairs[path.words.last!] ?? [:]
                let literal = edges[token] ?? 0
                next.append(Path(words:path.words+[token],score:path.score+literal,changes:path.changes))
                guard token.count>1, !isTerm(token), literal<log(12.0) else { continue }
                for (candidate,support) in edges where support >= log(8.0) && candidate != token && candidate.count == letters.count {
                    let other = Array(candidate)
                    var cost=0.0
                    for k in letters.indices where letters[k] != other[k] {
                        guard let a=Layout.centers[letters[k]], let b=Layout.centers[other[k]],
                              a.distance(b) <= 1.3 else { cost = 10; break }
                        cost += a.distance(b)
                        if cost>2.4 { break }
                    }
                    guard cost<=2.4 else { continue }
                    // Several adjacent misses make an additional adjacent-key
                    // typo more plausible than an isolated real-word edit.
                    let penalty = (path.changes >= 2 ? 0.0 : 1.0)+cost*1.2+(recognizes(token) ? 0.7 : 0)
                    next.append(Path(words:path.words+[candidate],score:path.score+support-penalty,changes:path.changes+1))
                }
            }
            beam = Array(next.sorted {
                if $0.score == $1.score { return $0.words.lexicographicallyPrecedes($1.words) }
                return $0.score > $1.score
            }.prefix(6))
        }
        guard let best = beam.first, best.changes>0 else { return nil }
        let originalScore = zip(tokens,tokens.dropFirst()).reduce(0.0) { $0+(pairs[$1.0]?[$1.1] ?? 0) }
        guard best.score >= originalScore+3.0, best.score > (beam.dropFirst().first?.score ?? -.infinity)+0.4 else { return nil }
        var revised = input
        for i in tokens.indices where tokens[i] != best.words[i] {
            if input[i].first?.isUppercase == true { return nil }
            revised[i] = best.words[i]
        }
        return (input.joined(separator:" "),revised.joined(separator:" "))
    }
}
