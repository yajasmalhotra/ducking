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
        let shape: [Point]
    }
    private var words = [Word]()
    private var pairs = [String:[String:Double]]()
    private var known = Set<String>()
    private var recognized = Set<String>()
    private var terms = [String:String]()
    init(_ data: String, directory: URL? = nil) {
        if let directory {
            func read(_ name: String) -> String {
                (try? String(contentsOf:directory.appendingPathComponent(name),encoding:.utf8)) ?? ""
            }
            recognized = Set(read("recognized.txt").split(separator:"\n").filter { !$0.hasPrefix("#") }.map(String.init))
            for word in read("terms.txt").split(whereSeparator: { $0.isWhitespace }) {
                terms[word.lowercased()] = String(word)
            }
        }
        for line in data.split(separator:"\n") {
            let f = line.split(separator:"\t")
            guard let last = f.last, let n = Double(last) else { continue }
            let w = String(f[0])
            if f.count == 3 {
                pairs[w,default:[:]][String(f[1])] = log1p(n)
            } else if f.count == 2 {
                known.insert(w)
                words.append(Word(text:w,letters:Array(w),prior:log1p(n),shape:Self.sample(Layout.path(w))))
            }
        }
        // Supplemental entries can be swiped and suggested, but never
        // become automatic replacements solely because they are listed.
        for term in terms.keys.sorted() where !known.contains(term) && term.count >= 3 && term.allSatisfy({ $0.isLetter }) {
            words.append(Word(text:term,letters:Array(term),prior:log(12.0),shape:Self.sample(Layout.path(term))))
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
    func swipe(_ points: [Point], after previous: String = "") -> [String] {
        let trail = Self.sample(points)
        guard let a = trail.first, let b = trail.last else { return [] }
        return rank(previous) { word in
            guard word.letters.count > 1, let start = word.shape.first, let end = word.shape.last else { return nil }
            let d = start.distance(a), e = end.distance(b)
            guard d < 1.55 && e < 1.55 else { return nil }
            var error = 0.0
            for i in trail.indices { error += trail[i].distance(word.shape[i]) }
            return error/6 + (d+e)*0.85
        }.map { known.contains($0) ? $0 : terms[$0] ?? $0 }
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
        let baseline = score(original)
        return alternatives.dropFirst().filter {
            (pairs[$0.lowercased()]?[next.lowercased()] ?? 0) >= log(10.0) && score($0) > baseline + 0.45
        }.max { score($0) < score($1) }
    }
    func suggest(_ input: String, after previous: String = "") -> [String] {
        let s = input.lowercased(), chars = Array(s)
        guard chars.count <= 24 else { return [] }
        if Self.protectedCase(input) { return [input] }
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
    private func buckets(_ letter: Character, _ center: Point, _ fast: Bool) -> [String] {
        let side = center.x < 5 ? "left" : "right"
        return [side,side+(fast ? ".fast" : ".slow"),String(letter)]
    }
    mutating func learn(_ taps: [Tap], word: String) {
        let letters = word.lowercased()
        guard taps.count == letters.count, !taps.isEmpty else { return }
        for (c,t) in zip(letters,taps) {
            guard let center = Layout.centers[c], t.point.distance(center) < 0.80 else { continue }
            for id in buckets(c,center,t.fast) {
                offsets[id,default:Mean()].add(t.point.x-center.x,t.point.y-center.y)
            }
        }
    }
    func center(_ c: Character, fast: Bool) -> Point? {
        guard let base = Layout.centers[c] else { return nil }
        var x = 0.0, y = 0.0
        for id in buckets(c,base,fast) {
            guard let m = offsets[id] else { continue }
            let weight = m.count/(m.count+10)
            x += (m.x-x)*weight
            y += (m.y-y)*weight
        }
        let scale = 1/max(1,hypot(x,y)/0.24)
        return Point(base.x+x*scale,base.y+y*scale)
    }
    func key(_ raw: Character, tap: Tap) -> Character {
        guard let original = Layout.centers[raw], original.distance(tap.point) > 0.30,
              let adjusted = center(raw,fast:tap.fast) else { return raw }
        var result = raw, best = adjusted.distance(tap.point)-0.035
        for (c,base) in Layout.centers where c != raw && base.distance(tap.point) < 0.78 {
            guard let target = center(c,fast:tap.fast) else { continue }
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
        // An accidental bottom-row tap in place of the space bar.
        if chars.count >= 6 {
            for i in 2..<(chars.count-2) where "bnm".contains(chars[i]) {
                let a = String(chars[..<i]), b = String(chars[(i+1)...])
                if (pairs[a]?[b] ?? 0) >= log(25.0) { return a+" "+b }
            }
        }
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
                    if taps.count == chars.count, let center = profile.center(w[i],fast:taps[i].fast) {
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
