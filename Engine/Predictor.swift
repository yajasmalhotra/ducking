import Accelerate
import Foundation

struct Point: Equatable {
    let x, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    func distance(_ b: Self) -> Double {
        // Coordinates are measured in key widths and rows.
        let dx = x-b.x, dy = y-b.y
        return (dx*dx+dy*dy).squareRoot()
    }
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

// Keep the extended vocabulary file-backed. The header has 677 offsets for
// 26 x 26 endpoint buckets and a sentinel. Training/detail.py writes 16-byte
// records. Only close paths are ever expanded into Swift strings.
private struct DetailIndex {
    private let data: Data
    private let offsets: [Int]
    private static let header = 4+677*4
    static let upperHalfEnd:UInt8 = 125  // 150,000 of the 300,000 source words

    init?(directory:URL) {
        guard let bytes = try? Data(contentsOf:directory.appendingPathComponent("detail.bin"),options:.alwaysMapped),
              bytes.count >= Self.header, bytes.prefix(4).elementsEqual("DSW1".utf8) else { return nil }
        var table = [Int]()
        for i in 1...677 {
            let offset = bytes.withUnsafeBytes { Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:4*i,as:UInt32.self))) }
            guard offset >= (table.last ?? 0) else { return nil }
            table.append(offset)
        }
        guard table.first == 0, Self.header + table[676]*16 == bytes.count else { return nil }
        offsets = table
        data = bytes
    }

    func contains(_ bytes:[UInt8]) -> Bool { rankBand(bytes) != nil }

    // Each band spans 1,200 source ranks (Training/detail.py). Read
    // the existing byte beside the packed spelling without loading
    // the extended vocabulary into the keyboard's heap.
    func rankBand(_ bytes:[UInt8]) -> UInt8? {
        guard (6...14).contains(bytes.count), bytes.allSatisfy({ (97...122).contains($0) }) else { return nil }
        let bucket = Int(bytes[0]-97)*26 + Int(bytes[bytes.count-1]-97)
        var code = UInt64(bytes.count) << 60
        for i in 1..<(bytes.count-1) { code |= UInt64(bytes[i]-97) << (5*(i-1)) }
        return data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
            for i in offsets[bucket]..<offsets[bucket+1] {
                let offset = Self.header+i*16
                if raw.loadUnaligned(fromByteOffset:offset,as:UInt64.self) == code.littleEndian {
                    return raw[offset+11]
                }
            }
            return nil
        }
    }

    // Search the file-backed vocabulary for an ordered set of key
    // activations. Reject impossible spellings before decoding any text.
    func aligned(_ nearby:[(bucket:Int,cost:Double)], masks:KeySequence.Reading.Masks,
                 length:Double, accept:(String,Int)->Void) {
        let low = Int(max(0,length-3.5)*2), high = Int((length*2.6+3)*2)
        data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
            var survivors = 0
            for (bucket,cost) in nearby {
                if cost > 2.1 { break }
                let start = bucket/26, end = bucket%26
                guard masks.start & (1 << start) != 0, masks.end & (1 << end) != 0 else { continue }
                for i in offsets[bucket]..<offsets[bucket+1] {
                    let p = Self.header+i*16
                    let span = Int(raw[p+8])
                    if span < low || span > high { continue }
                    let code = UInt64(littleEndian:raw.loadUnaligned(fromByteOffset:p,as:UInt64.self))
                    let count = Int(code >> 60)
                    guard (6...14).contains(count) else { continue }
                    var bits = code, last = start
                    var available = UInt32.max << (masks.keys[start].trailingZeroBitCount+1)
                    for _ in 1..<(count-1) {
                        let key = Int(bits & 31)
                        bits >>= 5
                        if key == last { continue }
                        if key >= 26 { available = 0; break }
                        available = UInt32.max << ((masks.keys[key] & available).trailingZeroBitCount+1)
                        if available == 0 { break }
                        last = key
                    }
                    guard available != 0, last == end || masks.keys[end] & available != 0 else { continue }
                    var letters = [UInt8(start+97)]
                    for j in 0..<(count-2) { letters.append(UInt8((code >> (j*5)) & 31)+97) }
                    letters.append(UInt8(end+97))
                    accept(String(decoding:letters,as:UTF8.self),Int(raw[p+11]))
                    survivors += 1
                    if survivors == 48 { return }
                }
            }
        }
    }

    func search(_ nearby:[(bucket:Int,cost:Double)], trail:[Point], length:Double, radius:Double,
                keys:[Point], inspect:(_ path:[Point],_ cutoff:Double)->Double?)
                -> [(word:String,cost:Double,rank:Int)] {
        let x0 = Int(trail[5].x*16), x1 = Int(trail[9].x*16)
        let x2 = Int(trail[14].x*16), x3 = Int(trail[18].x*16)
        var minX = trail[0].x, maxX = minX
        for pt in trail { minX = min(minX,pt.x); maxX = max(maxX,pt.x) }
        let left = Int((minX+1.2)*2), right = Int(ceil((maxX-1.2)*2))
        let low = Int((length-3)*2), high = Int((length*2.3+2)*2)
        let tolerance = Int(min(104,56+length*2))
        var path = [Point]()
        var hits = [(word:String,cost:Double,rank:Int)]()
        data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
            for (bucket,endpoints) in nearby {
                if endpoints > radius { break }
                let first = bucket/26, last = bucket%26
                for i in offsets[bucket]..<offsets[bucket+1] {
                    let p = Self.header+i*16
                    let span = Int(raw[p+8])
                    if span < low || span > high || raw[p+9] > left || raw[p+10] < right { continue }
                    let dx = abs(x0-Int(raw[p+12]))+abs(x1-Int(raw[p+13]))
                    if dx+abs(x2-Int(raw[p+14]))+abs(x3-Int(raw[p+15])) > tolerance { continue }
                    let code = UInt64(littleEndian:raw.loadUnaligned(fromByteOffset:p,as:UInt64.self))
                    let count = Int(code >> 60)
                    guard (6...14).contains(count) else { continue }
                    let rank = Int(raw[p+11])
                    let bias = endpoints + 0.001*Double(rank)
                    let cutoff = hits.count < 4 ? Double.infinity : hits[3].cost-bias
                    if cutoff <= 0 { continue }
                    path.removeAll(keepingCapacity:true)
                    path.append(keys[first])
                    var bits = code
                    for _ in 1..<(count-1) {
                        let letter = Int(bits & 31)
                        if letter >= 26 { break }
                        path.append(keys[letter])
                        bits >>= 5
                    }
                    guard path.count == count-1 else { continue }
                    path.append(keys[last])
                    guard let error = inspect(path,cutoff), error < cutoff else { continue }
                    let cost = error+bias
                    var letters = [UInt8(first+97)]
                    for j in 0..<(count-2) { letters.append(UInt8((code >> (j*5)) & 31)+97) }
                    letters.append(UInt8(last+97))
                    hits.append((String(decoding:letters,as:UTF8.self),cost,rank))
                    hits.sort { $0.cost < $1.cost }
                    if hits.count > 4 { hits.removeLast() }
                }
            }
        }
        return hits
    }
}

final class Predictor {
    private var detailIndex: DetailIndex?
    // The historical supplement includes forms that would be particularly
    // disruptive as guesses. Require a precise trace for these new entries.
    // Personal entries, the original vocabulary and typing are independent.
    private static let deliberateOnly = Set("""
        suicidally suicidalness suicidality suicidology suicided suicidio
        nonsuicidal parasuicide parasuicidal incestuously molestations molests
        murderousness murderously genocides overdosing pedophilia paedophilia
        pedophilic pornographers niggah niggard niggardliness fagging fagged
        muthafucka sonuvabitch sumbitch fucken sluttish bitchiness bitched
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))

    private struct Word {
        let text: String
        let letters: [Character]
        let prior: Double

        init(text:String,prior:Double) {
            self.text = text
            self.prior = prior
            letters = Array(text)
        }

        // Each edit can add or remove at most one distinct letter.
        // Ignore non-ASCII graphemes to keep this a lower bound.
        static func letterMask(_ chars:[Character]) -> UInt32 {
            var mask:UInt32 = 0
            for c in chars {
                if let byte = c.asciiValue, (97...122).contains(byte) {
                    mask |= 1 << (byte-97)
                }
            }
            return mask
        }
    }
    private var words = [Word]()
    private var openingWords = [Word]()
    // Keep the rejection mask next to the index. Scanning these two
    // compact lists avoids fetching a full Word for every rejected entry.
    private struct TapEntry {
        let index:Int32
        // Letter presence needs 26 bits. The upper six store a saturated
        // length, so the endpoint lists still occupy eight bytes per entry.
        let packed:UInt32
        var count:Int { Int(packed >> 26) }
        var mask:UInt32 { packed & 0x03ff_ffff }
    }
    private var starting = [Character:[TapEntry]]()
    private var ending = [Character:[TapEntry]]()
    private var language: SwipeLanguage?
    private var nextRows = [(index:Int,word:String,prior:Double)]()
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
    // Limit two-key promotions to ordinary words and common shortcuts.
    private static let everydayPairs = Set("""
        am an as at be by do go he hi if ig ik in is it me my no of oh ok on or
        rn so to up us we ya yo fr
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))

    // Books and subtitles undercount these everyday message openings.
    private static let openDeterminers:Set<String> = ["a","an","the","this","that","his","my","her","our","your","their"]

    private static let frequentMessages = Set("""
        ig idk ikr rn tbh ngl btw brb lmk lol omg smh wyd omw
        ok hi imma finna tryna fr frfr nah yep pls thx wtf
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
        tab tabs url pdf cpu gpu ram usb sim vpn bot bots sync blog repo emoji menu link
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
    // Everyday objects and actions that are easy to lose to the
    // subtitle frequency cutoff. This list only affects swipes.
    private static let compactWords = Set("""
        typo typos text edit edits undo redo font fonts bold italic cursor paste link links
        clip clips copy draft drafts note notes memo file files docs form forms logo logos
        crop blur blurbs zoom feed post posts poll polls pics photo video voice audio
        code debug build diff fork forks push pull fixes sync patch merge port
        perk perks rank ranks grip knot worm silk fold rail quiz mint bulb mask plug cord
        cable lamp lens lock desk spoon plate bowl soap sink cups food snack lime milk
        tram fare flight curb route trip ride lane park bike tire yoga lift hike
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))

    private enum SwipeBonus: UInt8 {
        case none = 0, term = 15, shorthand = 23, common = 24, personal = 32
        var value:Double { Double(rawValue) / 100 }
    }

    // Keyed by first and last letter. Extra entries stay out of tap autocorrection.
    private struct Stroke {
        let text: String
        let prior: Double
        let span: Float
        let parity: UInt32
        // Store the two row indices together and the five swipe weights
        // in hundredths so the spelling filter fits the same 40 bytes.
        let left, right, rows: UInt8
        let bonus: SwipeBonus
        var top: UInt8 { rows >> 4 }
        var bottom: UInt8 { rows & 15 }
        init(text:String,prior:Double,bonus:SwipeBonus) {
            self.text = text
            self.prior = prior
            self.bonus = bonus
            var bits:UInt32 = 0
            var last:Point?, length = 0.0
            var x0 = 19.0, x1 = 0.0, y0 = 2.0, y1 = 0.0
            for byte in text.utf8 where (97...122).contains(byte) {
                bits ^= 1 << (byte-97)
                let here = Predictor.keys[Int(byte-97)]
                if let last { length += here.distance(last) }
                x0 = min(x0,2*here.x)
                x1 = max(x1,2*here.x)
                y0 = min(y0,here.y-0.5)
                y1 = max(y1,here.y-0.5)
                last = here
            }
            span = Float(length)
            left = UInt8(x0)
            right = UInt8(x1)
            rows = (UInt8(y0) << 4) | UInt8(y1)
            parity = bits
        }
    }
    // Reference the swipe vocabulary without duplicating its strings or
    // adding the extended vocabulary to automatic spelling correction.
    private struct Completion {
        let bucket, index: UInt16
        let frequency: Float
    }
    private var completionsByStart: [[Completion]]
    // Two-key spellings of high-frequency words with one swap, adjacent
    // miss or omitted key. Only the suggestion bar can use these entries.
    private var shortNeighbors = [Int:[String]]()
    func twoKeyAlternative(_ raw:String, _ candidate:String) -> Bool {
        let s = raw.lowercased(), word = candidate.lowercased()
        guard s.utf8.count == 2, let bucket = Self.prefixBucket(s,2),
              personal[s] == nil, terms[s] == nil, !Self.shorthand.contains(s),
              optionalContractions[s] == nil, !Self.protectedCase(raw) else { return false }
        return shortNeighbors[bucket]?.contains(word) == true
    }
    private func indexShortNeighbor(_ text:String) {
        guard (2...3).contains(text.utf8.count),
              known.contains(text), !Self.shorthand.contains(text), terms[text] == nil,
              !Self.fragments.contains(text), text.utf8.allSatisfy({ (97...122).contains($0) }) else { return }
        let letters = Array(text)
        func insert(_ raw:String) {
            guard !text.hasPrefix(raw), let index = Self.prefixBucket(raw,2),
                  shortNeighbors[index]?.contains(text) != true else { return }
            shortNeighbors[index,default:[]].append(text)
            shortNeighbors[index]?.sort()
        }
        if letters.count == 3 {
            insert(String(letters.dropFirst()))
            insert(String([letters[0],letters[2]]))
        } else {
            insert(String(letters.reversed()))
            for i in letters.indices {
                guard let center = Layout.centers[letters[i]] else { continue }
                for (key,point) in Layout.centers where point.distance(center) <= 1.13 {
                    var raw = letters
                    raw[i] = key
                    insert(String(raw))
                }
            }
        }
    }
    private var baseCounts = [Int]()
    private var strokes: [[Stroke]]
    private var personal = [String:String]()
    private var extra = [Int:[Stroke]]()
    func canPromoteName(_ spelling:String) -> Bool {
        let key = spelling.lowercased()
        return !known.contains(key) && !common.contains(key) && !Self.shorthand.contains(key)
    }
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
                extra[bucket,default:[]].append(Stroke(text:text,prior:8,bonus:.personal))
            }
        }
    }
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
    private static let keys = alphabet.map { Layout.centers[$0]! }
    private func index(_ text:String, prior:Double, rank:UInt16?, bonus:SwipeBonus) {
        guard !Self.clippedNegatives.contains(text) else { return }
        guard let a = text.utf8.first, let b = text.utf8.last,
              (97...122).contains(a), (97...122).contains(b), text.utf8.count > 1 else { return }
        let bucket = Int(a-97)*26+Int(b-97)
        let index = strokes[bucket].count
        strokes[bucket].append(Stroke(text:text,prior:prior,bonus:bonus))
        guard language != nil, let slot = UInt16(exactly:index),
              !Self.deliberateOnly.contains(text) else { return }
        if (2...4).contains(text.utf8.count), (rank ?? .max) < 220 || text == "hi",
           !Self.shorthand.contains(text), terms[text] == nil, !Self.fragments.contains(text),
           text.utf8.allSatisfy({ (97...122).contains($0) }) {
            shortPaths.append((text,prior,Self.sample(Layout.path(text))))
        }
        let ranked = rank.map { log(12000/Double(Int($0)+1))+2.7 }
        let frequency = max(prior,ranked ?? prior)
        let item = Completion(bucket:UInt16(bucket),index:slot,frequency:Float(frequency))
        if frequency >= 5 || language?.candidates[text] != nil {
            completionsByStart[Int(a-97)].append(item)
        }
        if let rank, rank < 500 { indexShortNeighbor(text) }
        // Derive both prefix buckets in one pass through the same bytes.
        guard text.utf8.count > 2 else { return }
        var it = text.utf8.makeIterator()
        _ = it.next()
        guard let second = it.next(), (97...122).contains(second) else { return }
        let pair = Int(a-96)*26 + Int(second-97)
        if frequency >= 2 { completionsByStart[pair].append(item) }
        if text.utf8.count > 3, let third = it.next(), (97...122).contains(third) {
            completionsByStart[(pair+1)*26+Int(third-97)].append(item)
        }
    }

    // Base-26 digits 1...26 give disjoint ranges for one, two and
    // three letters. Apostrophes fall back to the spelling shortlist.
    private static func prefixBucket(_ text:String,_ count:Int) -> Int? {
        var key = 0, used = 0
        for byte in text.utf8.prefix(count) {
            guard (97...122).contains(byte) else { return nil }
            key = key*26+Int(byte-97)+1
            used += 1
        }
        return used == count ? key-1 : nil
    }
    private(set) var pairs = [String:[String:Double]]()
    private(set) var known = Set<String>()
    private var recognized = [String:UInt16]()
    private var contractionsByLetters = [String:String]()
    // Suggestions and automatic apostrophes deliberately use separate
    // dictionaries. Both sides of a contraction can be legitimate words.
    private var optionalContractions = [String:String]()
    private var leadingContractions = Set<String>()
    func contractionOption(_ input:String) -> String? {
        let key = input.lowercased()
        guard let value = optionalContractions[key], personal[key] == nil,
              !Self.protectedCase(input) else { return nil }
        return Self.restoreCase(value,like:input)
    }
    func apostropheRepair(_ input:String) -> String? {
        let key = input.lowercased()
        guard !Self.protectedCase(input), personal[key] == nil else { return nil }
        return contractionsByLetters[key]
    }
    private var common = Set<String>()
    private var shortPaths = [(word:String,prior:Double,path:[Point])]()
    private var spoken = [String:Double]()
    private var preferredDoubles = Set<String>()
    private var terms = [String:String]()
    // Bundled tables are UTF-8 with ASCII separators. Scan the bytes
    // once and consume each row immediately, without an array of lines.
    private static func rows(_ text:String, _ visit:(ArraySlice<UInt8>) -> Void) {
        let bytes = Array(text.utf8)
        var start = 0
        for end in bytes.indices where bytes[end] == 10 {
            if start < end { visit(bytes[start..<end]) }
            start = end+1
        }
        if start < bytes.count { visit(bytes[start...]) }
    }

    // Use Swift's copy-on-write collections and immutable model weights
    // across controllers. Each editor owns its personal and extra entries.
    init(base:Predictor) {
        detailIndex = base.detailIndex
        words = base.words
        openingWords = base.openingWords
        starting = base.starting
        ending = base.ending
        language = base.language
        nextRows = base.nextRows
        completionsByStart = base.completionsByStart
        shortNeighbors = base.shortNeighbors
        baseCounts = base.baseCounts
        strokes = base.strokes
        pairs = base.pairs
        known = base.known
        recognized = base.recognized
        contractionsByLetters = base.contractionsByLetters
        optionalContractions = base.optionalContractions
        leadingContractions = base.leadingContractions
        common = base.common
        shortPaths = base.shortPaths
        spoken = base.spoken
        preferredDoubles = base.preferredDoubles
        terms = base.terms
    }

    // This table and its stable swipe order depend only on the bundled
    // frequency list. Build them alongside the model and tap indexes.
    private struct RankedVocabulary {
        var recognized = [String:UInt16]()
        var spoken = [String:Double]()
        var common = Set<String>()
        var preferredDoubles = Set<String>()
        var ordered = [String]()

        init(_ ranked:String) {
            recognized.reserveCapacity(ranked.utf8.count / 8)
            spoken.reserveCapacity(4096)
            common.reserveCapacity(12000)
            var rank = 0
            Predictor.rows(ranked) { row in
                guard row.first != 35 else { return } // License comment
                let word = String(decoding:row,as:UTF8.self)
                recognized[word] = UInt16(clamping:rank)
                defer { rank += 1 }
                // Allow a broader vocabulary for longer, more distinctive paths.
                guard rank < 12000 else { return }
                if rank < 4096 { spoken[word] = log(4097/Double(rank+1)) }
                let limit: Int
                switch word.utf8.count {
                case 0,1: return
                case 2: limit = 300
                case 3: limit = 1500
                case 4: limit = 4000
                case 5: limit = 6000
                default: limit = 12000
                }
                if rank < limit {
                    if (4...6).contains(word.utf8.count) {
                        var simple = ""
                        for letter in word where simple.last != letter { simple.append(letter) }
                        if simple != word && !common.contains(simple) { preferredDoubles.insert(word) }
                    }
                    common.insert(word)
                }
            }
            // Only words starting with a keyboard letter enter the swipe
            // index. Sort smaller runs by two-byte prefix, leaving slots
            // on either side of a...z for apostrophes and other bytes.
            var runs = Array(repeating:[String](),count:26*28)
            func collect(_ word:String) {
                var bytes = word.utf8.makeIterator()
                guard let first = bytes.next(), (97...122).contains(first) else { return }
                let second = min(27,max(0,Int(bytes.next() ?? 0)-96))
                runs[Int(first-97)*28+second].append(word)
            }
            for word in recognized.keys { collect(word) }
            for word in Predictor.everyday where recognized[word] == nil { collect(word) }
            ordered.reserveCapacity(recognized.count + Predictor.everyday.count)
            for i in runs.indices where !runs[i].isEmpty {
                runs[i].sort()
                ordered.append(contentsOf:runs[i])
            }
        }
    }

    init(_ data: String, directory: URL? = nil) {
        completionsByStart = Array(repeating:[Completion](),count:26+26*26+26*26*26)
        strokes = Array(repeating:[Stroke](),count:26*26)
        #if !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_LANGUAGE
        // Decoding the weights is independent of the text tables. Only
        // hand them to the predictor after the background load finishes.
        var decoded:SwipeLanguage?
        let load = directory.map { directory in
            DispatchWorkItem { decoded = SwipeLanguage(directory:directory) }
        }
        if let load { DispatchQueue.global(qos:.userInitiated).async(execute:load) }
        #endif
        var vocabulary:RankedVocabulary?
        let loadVocabulary = directory.map { directory in
            DispatchWorkItem {
                let url = directory.appendingPathComponent("recognized.txt")
                vocabulary = RankedVocabulary((try? String(contentsOf:url,encoding:.utf8)) ?? "")
            }
        }
        if let loadVocabulary { DispatchQueue.global(qos:.userInitiated).async(execute:loadVocabulary) }
        if let directory, let data = try? String(contentsOf:directory.appendingPathComponent("terms.txt"),encoding:.utf8) {
            for word in data.split(whereSeparator: { $0.isWhitespace }) {
                terms[word.lowercased()] = String(word)
            }
        }
        for token in Self.shorthand where terms[token] == nil { terms[token] = token }
        Self.rows(data) { line in
            guard let first = line.firstIndex(of:9), first > line.startIndex else { return }
            let rest = line[(first+1)...]
            let second = rest.firstIndex(of:9)
            let count = line[((second ?? first)+1)...]
            guard let n = Double(String(decoding:count,as:UTF8.self)) else { return }
            let w = String(decoding:line[..<first],as:UTF8.self)
            if let second {
                guard second > rest.startIndex else { return }
                pairs[w,default:[:]][String(decoding:rest[..<second],as:UTF8.self)] = log1p(n)
            } else {
                known.insert(w)
                words.append(Word(text:w,prior:log1p(n)))
            }
        }
        // Subtitle spellings often omit the apostrophe. Use only contractions
        // supported by the bundled lexicon. A word with a separate meaning
        // (such as "shell" or "cant") must remain literal.
        for form in known.union(terms.keys) where form.contains("'") {
            let letters = form.replacingOccurrences(of:"'",with:"")
            guard letters.utf8.count+1 == form.utf8.count,
                  terms[letters] == nil, !Self.shorthand.contains(letters) else { continue }
            let negative = form.hasSuffix("n't") && Self.fragments.contains(String(form.dropLast(2)))
            let ending = form.hasSuffix("'re") || form.hasSuffix("'ve") || form.hasSuffix("'ll")
            if !known.contains(letters), negative || (ending && letters.utf8.count >= 5) {
                contractionsByLetters[letters] = form
            } else if let stem = form.split(separator:"'").first {
                // Exclude possessive nouns. Only pronouns, question words,
                // locatives and the imperative "let" can introduce 's here.
                let copula = form.hasSuffix("'s") && [
                    "it","he","she","that","who","what","when","where","why","how","there","here","let"
                ].contains(stem)
                if copula || ending || form.hasSuffix("n't") || form.hasSuffix("'m") || form.hasSuffix("'d") {
                    optionalContractions[letters] = form
                }
            }
        }
        // Supplemental entries can be swiped and suggested, but never
        // become automatic replacements solely because they are listed.
        for term in terms.keys.sorted() where !known.contains(term) && term.count >= 2 && term.allSatisfy({ $0.isLetter }) {
            words.append(Word(text:term,prior:log(12.0)))
        }
        for (i,word) in words.enumerated() {
            if let first = word.letters.first, let last = word.letters.last {
                let length = UInt32(min(63,word.letters.count))
                let entry = TapEntry(index:Int32(i),packed:Word.letterMask(word.letters) | (length << 26))
                starting[first,default:[]].append(entry)
                ending[last,default:[]].append(entry)
            }
        }
        // The empty field and sentence boundaries share a context-free
        // shortlist. Build it once on the model loader, before publication.
        openingWords = rank("",chars:[]) { _ in 0 }
        // At sentence start, allow a much more frequent contracted form
        // to lead. Keep real words intact when committing with Space.
        for (letters,form) in optionalContractions {
            guard let first = letters.first, let bucket = starting[first] else { continue }
            func prior(_ key:String) -> Double {
                guard let i = bucket.first(where:{ words[Int($0.index)].text == key }) else { return 0 }
                return words[Int(i.index)].prior
            }
            if prior(form)-prior(letters) >= log(4.0) { leadingContractions.insert(letters) }
        }
        // The swipe and prefix indexes share these ranks. They must
        // not whitelist a tapped misspelling for automatic correction.
        loadVocabulary?.wait()
        let remaining: [String]
        if let table = vocabulary {
            recognized = table.recognized
            common = table.common
            spoken = table.spoken
            preferredDoubles = table.preferredDoubles
            remaining = table.ordered
            vocabulary = nil
        } else {
            remaining = Self.everyday.sorted()
        }
        // Model-only builds lack the ranked resource. Keep the base model usable.
        if recognized.isEmpty { common = known }
        common.formUnion(Self.everyday)
        common.formUnion(Self.compactWords)
        // Everyday words omitted by the short subtitle-frequency cutoff.
        common.formUnion(["oil","fed","ate","pot","tie","pie","pig","shy","spy","fox",
                          "web","via","bay","aid","led","row","bud","rat","rip","sec"])
        var general = [String:Double]()
        var supplement = [String]()
        #if !DUCKING_TRAINING && !DUCKING_SKIP_LEXICON
        if let directory, let data = try? String(contentsOf:directory.appendingPathComponent("lexicon.txt"),encoding:.utf8) {
            var first = true
            Self.rows(data) { row in
                guard row.first != 35 else { return }
                if first {
                    first = false
                    for (i,word) in row.split(separator:32).enumerated() {
                        let text = String(decoding:word,as:UTF8.self)
                        general[text] = log(200000.0/Double(i+1))
                        if word.count >= 4 && i < 2500 { common.insert(text) }
                    }
                } else {
                    supplement.append(String(decoding:row,as:UTF8.self))
                }
            }
        }
        #endif
        #if !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_LANGUAGE
        load?.wait()
        language = decoded
        if let language {
            // Visit output weights in memory order. Resolve static vocabulary
            // checks once, leaving the phrase-specific cues for each edit.
            nextRows = language.candidates.compactMap { word,prior -> (index:Int,word:String,prior:Double)? in
                guard !Self.clippedNegatives.contains(word), let index = language.output[word] else { return nil }
                return (index,word,prior)
            }.sorted { $0.index < $1.index }
        }
        #if DUCKING_TRAIN_DETAIL
        if let directory { detailIndex = DetailIndex(directory:directory) }
        #elseif !DUCKING_SKIP_LEXICON
        if let directory, language?.detail != nil { detailIndex = DetailIndex(directory:directory) }
        #endif
        #endif
        func adjusted(_ text:String,_ prior:Double) -> Double {
            guard let broad = general[text] else { return prior }
            let factor = text.utf8.count <= 3 || prior < 0 ? 0.75 : 0.63
            return max(prior,(1-factor)*max(0,prior)+factor*broad)
        }
        for w in words {
            let prior = Self.specialistTerms.contains(w.text) ? -3 : w.prior
            index(w.text,prior:adjusted(w.text,prior),rank:recognized[w.text],bonus:everydayBonus(w.text))
        }
        // Include conversational two-letter words such as "hi". Other
        // two-letter subtitle fragments stay out even in full vocabulary mode.
        // Filtering after sorting leaves the same order for tied scores.
        for w in remaining where !known.contains(w) && terms[w] == nil {
            let frequent = common.contains(w)
            guard (3...18).contains(w.utf8.count) || (w.utf8.count == 2 && frequent) else { continue }
            index(w,prior:adjusted(w,frequent ? log(12.0) : -3),rank:recognized[w],bonus:frequent ? .common : .none)
        }
        baseCounts = strokes.map(\.count)
        for text in supplement {
            guard !known.contains(text), recognized[text] == nil, terms[text] == nil else { continue }
            let frequent = common.contains(text)
            // Every everyday spelling is common and was indexed above.
            if frequent && Self.everyday.contains(text) { continue }
            index(text,prior:-3,rank:nil,bonus:frequent ? .common : .none)
        }
    }
    static func sample(_ points: [Point]) -> [Point] {
        guard let first = points.first else { return [] }
        var result = Array(repeating:first,count:24)
        resample(points,into:&result)
        return result
    }

    // A template needs just one cumulative distance per key. Let Swift use
    // temporary stack storage for short inputs and handle longer traces too.
    private static func resample(_ points:[Point],into result:inout [Point]) {
        withUnsafeTemporaryAllocation(of:Double.self,capacity:points.count) { length in
            length[0] = 0
            var total = 0.0
            for i in 1..<points.count {
                total += points[i-1].distance(points[i])
                length[i] = total
            }
            guard total > 0 else {
                for i in result.indices { result[i] = points[0] }
                return
            }
            var j = 1
            for i in result.indices {
                let target = total*Double(i)/23
                while j < points.count-1 && length[j] <= target { j += 1 }
                let a = points[j-1], b = points[j]
                let t = (target-length[j-1])/max(0.000001,length[j]-length[j-1])
                result[i] = Point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
            }
        }
    }
    // Prefix completions and corrections must share at least one endpoint.
    // Merge in vocabulary order so tied scores keep the same winner.
    private func tapWords(_ chars:[Character], limit:Int, completions:Bool = false,
                          _ visit:(Word)->Void) {
        guard let first = chars.first, let last = chars.last else {
            words.forEach(visit)
            return
        }
        let a = starting[first] ?? [], b = chars.count > 1 ? ending[last] ?? [] : []
        // Check the distinct letters before copying a Word or comparing
        // its characters. A swap changes neither set. An interrupted swap
        // adds one letter. A completion can add any number but lose none.
        let mask = Word.letterMask(chars)
        let count = min(63,chars.count)
        // Reject before merging. The ending list needs only repairs,
        // since every literal completion already occurs in the first list.
        func next(_ entries:[TapEntry],_ cursor:inout Int,allowPrefix:Bool) -> Int32 {
            while cursor < entries.count {
                let item = entries[cursor]
                cursor += 1
                let missing = mask & ~item.mask
                if allowPrefix && missing == 0 && item.count >= count { return item.index }
                if abs(item.count-count) <= limit && missing.nonzeroBitCount <= limit && (item.mask & ~mask).nonzeroBitCount <= limit {
                    return item.index
                }
            }
            return .max
        }
        var i = 0, j = 0
        var x = next(a,&i,allowPrefix:completions)
        var y = next(b,&j,allowPrefix:false)
        while x != .max || y != .max {
            let index = min(x,y)
            visit(words[Int(index)])
            if x == index { x = next(a,&i,allowPrefix:completions) }
            if y == index { y = next(b,&j,allowPrefix:false) }
        }
    }
    private func rank(_ previous: String, chars:[Character], edits:Int = 0, _ cost: (Word)->Double?) -> [Word] {
        let context = pairs[previous.lowercased()]
        let limit = language != nil && chars.count >= 3 ? 8 : 3
        var best = [(Word,Double)]()
        tapWords(chars,limit:edits,completions:true) { word in
            guard let distance = cost(word) else { return }
            let score = distance - word.prior*0.065 - (context?[word.text] ?? 0)*0.19
            if best.count == limit && best[limit-1].1 <= score { return }
            best.append((word,score))
            best.sort { $0.1 < $1.1 }
            if best.count > limit { best.removeLast() }
        }
        return best.map { $0.0 }
    }
    // Banded dynamic time warping lets one rounded or overshot corner
    // shift the next turn without moving the rest of the word out of phase.
    // Fit each interior key to a distinct part of the raw motion. A
    // thumb can round one turn and hit the next key directly. A candidate
    // that crosses the right keys in the wrong order still pays a cost.
    private static func landmarks(_ word:String, path:[Point]) -> [Double] {
        let keys = VisitRanker.path(word)
        guard keys.count >= 3 else { return [0,0,0,0,0] }
        let n = path.count, m = keys.count-2
        var prior = [Double](repeating:0,count:n)
        var row = prior
        var peaks = 0.0, direct = 0.0, worst = 0.0
        for j in 1...m {
            let left = keys[j-1], key = keys[j], right = keys[j+1]
            let ux = key.x-left.x, uy = key.y-left.y
            let vx = right.x-key.x, vy = right.y-key.y
            let inLength = key.distance(left), outLength = right.distance(key)
            let turn = 1-(ux*vx+uy*vy)/(inLength*outLength)
            let bx = (vx-ux)*0.17, by = (vy-uy)*0.17
            let norm = max(0.01,bx*bx+by*by)
            var nearest = 10.0, best = 10.0, running = 1e4
            row[0] = running
            for i in 1..<(n-1) {
                let dx = path[i].x-key.x, dy = path[i].y-key.y
                nearest = min(nearest,dx*dx+dy*dy)
                let t = min(1,max(0,(dx*bx+dy*by)/norm))
                let ex = dx-bx*t, ey = dy-by*t
                let error = ex*ex+ey*ey+0.06*t*t
                best = min(best,error)
                let step = min(3,max(1,n/keys.count/3))
                let a = path[max(0,i-step)], b = path[min(n-1,i+step)]
                let incoming = ((path[i].x-a.x)*ux+(path[i].y-a.y)*uy)/(inLength*max(0.05,path[i].distance(a)))
                let outgoing = ((b.x-path[i].x)*vx+(b.y-path[i].y)*vy)/(outLength*max(0.05,path[i].distance(b)))
                let alignment = error + (0.08+0.08*turn)*max(0,2-incoming-outgoing)
                running = min(running,min(prior[i-1],prior[i]+0.65)+alignment)
                row[i] = running
            }
            swap(&prior,&row)
            peaks += best
            direct += nearest
            worst = max(worst,best)
        }
        return [min(20,prior[n-2]/Double(m)),min(20,prior[n-2]),
                peaks/Double(m),direct/Double(m),worst]
    }

    private static func flexibleFit(_ trail:[Point],keys:[Point]) -> Double {
        let n = trail.count
        var prior = Array(repeating:Double.infinity,count:n+1)
        var row = prior
        var best = Double.infinity
        var shape = keys
        var reference = Array(repeating:keys[0],count:24)
        for rounding in [0.0,0.08,0.16] {
            if keys.count < 3 && rounding > 0 { break }
            if rounding > 0 {
                for i in 1..<(keys.count-1) {
                    let a = keys[i-1], b = keys[i], c = keys[i+1]
                    shape[i] = Point(b.x+rounding*(a.x+c.x-2*b.x),b.y+rounding*(a.y+c.y-2*b.y))
                }
            }
            resample(shape,into:&reference)
            prior[0] = 0
            for j in 1...n { prior[j] = .infinity }
            for i in 1...n {
                let lo = max(1,i-3), hi = min(n,i+3)
                row[lo-1] = .infinity
                if hi < n { row[hi+1] = .infinity }
                for j in lo...hi {
                    let dx = trail[i-1].x-reference[j-1].x
                    let dy = trail[i-1].y-reference[j-1].y
                    let squared = dx*dx+dy*dy
                    let cost = squared < 0.1225 ? squared/0.7 : squared.squareRoot()-0.175
                    row[j] = cost + min(prior[j-1],min(prior[j],row[j-1])+0.1)
                }
                swap(&row,&prior)
            }
            best = min(best,prior[n]/4.5+rounding*0.85)
        }
        let ends = trail[0].distance(keys[0])+trail[n-1].distance(keys[keys.count-1])
        return best + 0.38*ends
    }

    // A correction can name something the dictionary has never seen.
    // Keep the example and spelling together in RAM for this draft only.
    struct DraftSwipes {
        private struct Example {
            let spelling, token:String
            let keys:[Point]
            let correction:(rejected:String,sample:[Point])?
            var inferred = false
        }
        private var examples = [Example]()
        // Keep only process-local fingerprints for first occurrences.
        // Never index arbitrary text read from the host.
        private var pending = [Int]()
        mutating func discardPending() { pending.removeAll() }

        mutating func observe(_ spelling:String, before:Substring) {
            guard Self.eligible(spelling), spelling.utf8.count >= 6,
                  !contains(spelling), spelling.contains(where: { $0.isLowercase }) else { return }
            let id = spelling.hashValue
            guard pending.contains(id) else {
                if pending.count == 8 { pending.removeFirst() }
                pending.append(id)
                return
            }
            // Require both unchanged occurrences in the same recent draft.
            // If iOS truncated the earlier word, wait for a later example.
            guard before.suffix(256).split(whereSeparator:{ $0.isWhitespace }).contains(Substring(spelling)) else { return }
            pending.removeAll { $0 == id }
            if examples.count == 6 {
                guard let i = examples.firstIndex(where:{ $0.inferred }) else { return }
                examples.remove(at:i)
            }
            let token = spelling.lowercased()
            examples.append(Example(spelling:spelling,token:token,keys:Layout.path(token),correction:nil,inferred:true))
        }
        var isEmpty:Bool { examples.isEmpty }

        func contains(_ word:String) -> Bool {
            !examples.isEmpty && examples.contains { $0.token == word.lowercased() }
        }
        func completion(_ token:String) -> String? {
            guard !examples.isEmpty, token.utf8.count >= 3 else { return nil }
            let prefix = token.lowercased()
            return examples.last { $0.token.hasPrefix(prefix) && $0.token != prefix }?.spelling
        }
        mutating func forget(_ word:String) {
            let token = word.lowercased()
            examples.removeAll { $0.token == token }
        }

        static func eligible(_ spelling:String) -> Bool {
            (5...24).contains(spelling.utf8.count) &&
                spelling.allSatisfy { $0.isASCII && $0.isLetter } &&
                Set(spelling.lowercased()).count >= 4
        }

        mutating func clearTyped() {
            discardPending()
            examples.removeAll { $0.correction == nil }
        }

        // A quoted spelling can supply a key sequence before its first
        // swipe. Never manufacture a gesture or overwrite a real example.
        @discardableResult
        mutating func confirm(_ spelling:String) -> Bool {
            guard Self.eligible(spelling), !contains(spelling) else { return false }
            if examples.count == 6 {
                guard let index = examples.firstIndex(where:{ $0.inferred }) ??
                    examples.firstIndex(where:{ $0.correction == nil }) else { return false }
                examples.remove(at:index)
            }
            let token = spelling.lowercased()
            examples.append(Example(spelling:spelling,token:token,keys:Layout.path(token),correction:nil))
            return true
        }

        @discardableResult
        mutating func teach(_ spelling:String, rejected:String, trail:[Point]) -> Bool {
            guard Self.eligible(spelling), trail.count == 24 else { return false }
            let token = spelling.lowercased(), keys = Layout.path(token)
            guard token != rejected.lowercased(),
                  trail[0].distance(keys[0]) <= 1.45, trail[23].distance(keys.last!) <= 1.45,
                  Predictor.flexibleFit(trail,keys:keys) < 4.1 else { return false }
            forget(token)
            if examples.count == 6 {
                examples.remove(at:examples.firstIndex(where:{ $0.inferred }) ??
                    examples.firstIndex(where:{ $0.correction == nil }) ?? 0)
            }
            examples.append(Example(spelling:spelling,token:token,keys:keys,correction:(rejected.lowercased(),trail)))
            return true
        }

        // The neural readers collapse double letters. Use the same
        // definition of a key visit when measuring spelling differences.
        private static func visits(_ word:String) -> [Character] {
            word.reduce(into:[]) { keys,c in
                if c.isLetter && keys.last != c { keys.append(c) }
            }
        }

        private static func advantage(_ reader:KeySequence?, points:[Point],
                                      name:String, word:String) -> Double? {
            guard let reading = reader?.read(points),
                  let x = reading.likelihood(name), x.isFinite,
                  let y = reading.likelihood(word), y.isFinite else { return nil }
            return x-y
        }

        // Logistic model fitted by Training/quoted.py. A typed example
        // has no motion evidence of its own. Compare the two spellings
        // against the full current stroke, including the timing of turns.
        private static let weights = [1.812073, 0.004029, 2.974314, 0.249373, 0.180938,
                                      0.967850, 1.078587, -0.039883, -0.910792, -1.272007]
        private enum Decision { case insert, offer, skip }
        private static func typedDecision(_ name:String, _ word:String, fit:Double, other:Double,
                                          points:[Point], model:Predictor, inferred:Bool) -> Decision {
            if name == word { return .insert }
            if word.isEmpty { return fit < 3.1 ? .insert : .skip }
            let a = visits(name), b = visits(word)
            guard a != b, !b.isEmpty else { return .offer }
            guard points.count >= 7,
                  let spatial = advantage(model.language?.sequence,points:points,name:name,word:word),
                  let temporal = advantage(model.language?.temporal,points:points,name:name,word:word)
            else { return fit < 2.4 && fit+1.3 < other ? .insert : .offer }
            let shape = max(-20,min(20,spatial)), timing = max(-20,min(20,temporal))
            let x:[Double] = [fit,min(6,other)-fit,shape,timing,Double(a.count-b.count),
                              Double(min(5,Predictor.distance(a,b))),Double(a.count),
                              a.first == b.first ? 1 : 0,a.last == b.last ? 1 : 0]
            #if DUCKING_TRAIN_TYPED
            print("typed",name,word,x.map { String(Int(($0*1000).rounded())) }.joined(separator:","),separator:"\t")
            #endif
            let score = zip(weights.dropFirst(),x).reduce(weights[0]) { $0+$1.0*$1.1 }
            // Do not let a poor reference path overrule both readers.
            if inferred {
                // The competing decoder results may all be weak. Relative
                // odds alone are insufficient when the trace misses corners.
                guard fit < 2.2, fit + 0.15 < other else { return score < -2.5 ? .skip : .offer }
                if fit < 0.8, fit + 0.75 < other { return .insert }
            }
            if score > 5.5 && shape+timing > -12 { return .insert }
            return score < -2.5 ? .skip : .offer
        }

        // Compare a new gesture against both the spelling and the user's
        // example. Only displace the decoder's choice on a clear match.
        func rank(_ choices:[String], points:[Point], trail:[Point], model:Predictor) -> [String] {
            guard !examples.isEmpty, trail.count == 24 else { return choices }
            var best:(example:Example,cost:Double,fit:Double,distance:Double)?
            for example in examples {
                guard trail[0].distance(example.keys[0]) <= 1.4,
                      trail[23].distance(example.keys.last!) <= 1.4 else { continue }
                let fit = Predictor.flexibleFit(trail,keys:example.keys)
                guard fit < 3.8 else { continue }
                let distance = example.correction.map { correction in
                    zip(trail,correction.sample).reduce(0.0) { $0+$1.0.distance($1.1) }/24
                } ?? 0.65
                let cost = fit+min(1.4,distance)
                if cost < (best?.cost ?? .infinity) { best = (example,cost,fit,distance) }
            }
            guard let best else { return choices }
            let item = best.example, winner = choices.first?.lowercased() ?? ""
            let rival = Layout.path(winner)
            let other = rival.isEmpty ? Double.infinity : Predictor.flexibleFit(trail,keys:rival)
            var lead:Bool
            if let correction = item.correction {
                let replay = winner == correction.rejected && best.distance < 0.28
                lead = winner == item.token || replay || (best.fit < 3.1 && best.fit+0.55 < other)
                if !lead, best.fit <= other+1.15, points.count >= 7, winner.utf8.count >= 4,
                   let shape = Self.advantage(model.language?.sequence,points:points,name:item.token,word:winner),
                   let timing = Self.advantage(model.language?.temporal,points:points,name:item.token,word:winner) {
                    lead = shape+timing > 1 && min(shape,timing) > -2.5
                }
            } else {
                if !winner.isEmpty && winner.utf8.count <= 3 { return choices }
                let decision = Self.typedDecision(item.token,winner,fit:best.fit,other:other,points:points,model:model,inferred:item.inferred)
                if decision == .skip { return choices }
                lead = decision == .insert
                // Repetition is weaker evidence than an explicit choice.
                // Protect nearby familiar spellings until the user selects.
                if item.inferred, !winner.isEmpty, winner != item.token {
                    let keys = Self.visits(item.token)
                    if Predictor.distance(keys,Self.visits(winner)) <= 1 { lead = false }
                    // An identical route to a familiar spelling is ambiguous
                    // even when that spelling didn't win the original swipe.
                    if choices.dropFirst().contains(where:{ $0.lowercased() != item.token &&
                        Self.visits($0.lowercased()) == keys }) { lead = false }
                    if choices.count == 3, !lead, !choices.contains(where:{ $0.lowercased() == item.token }),
                       Predictor.distance(keys,Self.visits(choices[2].lowercased())) <= 1 {
                        return choices
                    }
                }
            }
            guard lead || (best.fit < 3.5 && best.fit <= other+1.15) else { return choices }
            var result = choices.filter { $0.lowercased() != item.token }
            // Keep the original first choice and the closest spelling
            // alternative. For Cloudsy, retain cloudy ahead of court.
            if result.count == 3 {
                func shared(_ other:String) -> Int {
                    zip(item.token,other.lowercased()).prefix { $0 == $1 }.count
                }
                let last = shared(result[2])
                if last >= 3 && last > shared(result[1]) { result.swapAt(1,2) }
            }
            result.insert(item.spelling,at:lead ? 0 : min(1,result.count))
            return Array(result.prefix(3))
        }
    }

    // Recognize these less familiar senses in text, but require the
    // same swipe evidence as the wider vocabulary (pinger vs pioneer).
    private static let specialistTerms:Set<String> = ["pinger","pingers"]

    // A zero bonus marks a full-vocabulary entry. Short technical terms
    // compete only when common in conversation or personally learned.
    private func everydayBonus(_ word:String) -> SwipeBonus {
        if personal[word] != nil { return .personal }
        if Self.shorthand.contains(word) { return .shorthand }
        if common.contains(word) { return .common }
        if word.utf8.count >= 4, !Self.specialistTerms.contains(word), let term = terms[word] {
            // Unfamiliar acronyms make poor suggestions for short paths.
            // A lowercase vendor prefix (e.g. vLLM) still precedes an
            // initialism. Keep plural forms such as APIs available.
            if word.utf8.count == 4 && term.dropFirst().allSatisfy({ $0.isUppercase }) { return .none }
            return .term
        }
        return .none
    }

    // Back off from two words of conversational context to one. A row's
    // contribution is capped so even a strong association can lose to shape.
    private static let conversationText = """
        i'll be there soon. i'll be there in five. i'm on my way. i'm running late
        i don't know. let me know. thanks for letting me know. hope you feel better
        what time works for you? would you mind. do you have a minute? let's catch up
        as soon as possible. looking forward to it. have a great day. keep me posted
        please let me know. give me a call. how's it going? take care of yourself
        are you free today? how are you doing? how do you know? how was your day?
        hi, how are you? hey, how are you? hello, how are you? hi, what's up? hey, what's up?
        can we talk? can we go. if we can. do we have time? are we there yet?
        i think we should go. when can we meet? let's meet for lunch. nice to meet you
        can you help me? could you send it. would you like to. i can do it
        do you want to come over? how about we go? what's up with you
        what do you think? let me see. let me check. let us know
        can you get the door. send the details. get the link. check the calendar
        in the morning. at the station. on the train. to the store. for the first time
        i need to go. i have to go. i'll be right there. i'll see you then
        i miss you. i love you. see you in a bit. call you back
        thanks so much. thank you so much. have a nice day. have a good one
        sounds good to me. pretty good so far. very good idea. so good
        a good time. good luck. good evening. good to know. good to see you
        we met before. they met yesterday. i met her. have we met. when we met
        we should meet. can we meet. want to meet. where to meet. meet me there
        take off your shoes. take it off. get off work. drop off the package
        one of us. a lot of people. part of the team. made of glass
        turn off my alarm. turn on the tv. switch off your phone. get off the bus
        log in now. log out of the app. sign in with a passkey. sign up for the beta
        a cup of coffee. grab coffee with me. order some coffee. buy a coffee
        olive oil. cooking oil. oil change. fed up. mountain dew. morning dew
        apple pie. web browser. first aid. give me a sec. tie my shoes
        that's odd. seems odd. left ear. right ear. ear buds
        i hope so. i guess so. is it ok. it is what it is. if you want
        idk if i can. ig we could. lmk if you need me. i got you. be right back
        text me when you get home. in a minute. in an hour. on my phone
        looks like rain. pick me up. thanks for your help. can i ask you
        i should be there. how soon can you come. are you on your way
        be back soon. talk to you soon. as soon as possible. soon as i can
        meeting at work. open a pull request. check out the repo. run the tests
        ai agent. ai agents. ai slop. vibe coding. vibe coded. vibe coder
        prompt engineering. context engineering. harness engineering. agentic coding
        hydration break. hydration breaks. ghost job. ghost jobs. scroll fatigue
        clipping economy. dead internet theory. weather whiplash. engagement pod
        ultraprocessed time. global weirding. postliterate society. friendslop games
        agentic commerce. predictive shopping. searchless retail. annoyance economy
        graduation creep. rejection cake. fall curriculum. dopamine site
        digital detox. chronically online. doom spending. parallel worktrees
        take a screenshot. take screenshots. takes screenshots. share screenshots
        tool sprawl. shadow ai. vibe revenue. clip farming. nuisance streamer
        burnout blocking. functional freeze. competence hangover. bedtime stacking
        agentic workflows. coding agent. model context protocol. large language model
        context compaction. context window. tool calling. reasoning model
        try vibe coding. agent orchestration. evaluation harness
        pull requests. merge conflicts. parallel subagents. semantic search
        generative ai. ai slop. recommendation algorithm. neural network
        parasocial relationship. rage baiting. friction maxxing
        machine learning. deep learning. test flight. git commit. git push
        lock in. locked in. clock it. stop glazing. this is rage bait
        context window. context windows. agent skills. coding agents. ai agents
        inference time. prompt caching. code review. review comments. latest build
        left a comment. fix a bug. file a bug. report a bug. software bug
        book a table. book a flight. catch a train. take the train. make a call
        the big game. a big deal. the last time. this song. favorite song
        there you go. oh my god. that's so good. feel good. get food
        remember when we met. last time we met. did we meet? we met last year
        are you sure? see you later. check the comments. take your time
        rage bait. aura farming. brain rot. doom scrolling. group chat. low key
        assign a task. finish the task. delegate a task. split the work. take a break
        pick a date. set a deadline. book a meeting. plan a trip. fix the issue
        send the invite. share a link. send an email. attach a file. deploy an app
        pick a time. give it a try. have a look. how about lunch? what about you?
        are you here? come over here. still here. just got here. it's here
        what happened to you. it happened here. this happened before. almost there
        have you eaten yet? have you seen it? have you tried. what did you eat
        have you heard. what have you done. how have you been? has been a while
        he has a point. she has been. it has to be. had a good time. as far as
        as long as. as well as. same as before. as much as. as a result
        on its way. in its own. at its best. it's been a while. it's time to go
        one of them. some of the. end of the day. top of the list. in front of
        instead of. because of. kind of. sort of. side of. couple of days
        we were just talking. they were here. you were right. there were a few
        here we go. is it working? what is it. all of us. both of us
        with the team. with me. with you. with a friend. with my family
        """
    // Punctuation belongs to explicit text completions only. Preserve the
    // original words and sentence boundaries for swipe and tap scoring.
    private static let corpus = conversationText.replacingOccurrences(of:",",with:"")
        .replacingOccurrences(of:"? ",with:". ").replacingOccurrences(of:"?",with:"")

    // Index short utterances once. Only offer a complete phrase at the
    // start of a sentence, never extrapolate from the final word alone.
    private static let phraseTails:[String:[String]] = {
        var result = [String:[String]]()
        let sentences = conversationText.replacingOccurrences(of:"? ",with:"?\n")
        for line in sentences.split(whereSeparator:{ $0 == "." || $0.isNewline }) {
            let words = line.split(separator:" ")
            guard (2...5).contains(words.count) else { continue }
            for n in 1..<words.count where words.count-n <= 3 {
                let start = words.prefix(n).joined(separator:" ")
                let key = start.last == "," ? String(start.dropLast()) : start
                let rest = words.dropFirst(n).map { $0 == "i" ? "I" : String($0) }.joined(separator:" ")
                let tail = (start.last == "," ? ", " : " ") + rest
                guard key.utf8.count >= 4, key.utf8.count + tail.utf8.count <= 20 else { continue }
                result[key,default:[]].append(tail)
            }
        }
        for phrase in conversationalEndings.keys.sorted() {
            let pair = phrase.split(separator:" ")
            guard pair.count == 2, pair[0].count >= 4, pair[1].count >= 3 else { continue }
            result[String(pair[0]),default:[]].append(" "+pair[1])
        }
        return result
    }()

    func phraseTail(after start:String,word:String) -> String? {
        guard let tails = Self.phraseTails[start], commonForm(word),
              !Self.shorthand.contains(word), personal[word] == nil else { return nil }
        // Single words are ambiguous. Require an attested bigram as
        // well, unless the opening uniquely identifies a question.
        let single = start == word
        var result:String?, best = -Double.infinity
        for tail in tails {
            let parts = tail.lowercased().split(whereSeparator:{ !$0.isLetter && $0 != "'" })
            guard let first = parts.first, !parts.contains(where:{ personal[String($0)] != nil }) else { continue }
            let pair = pairs[word]?[String(first)] ?? 0
            if single {
                if tails.count > 1 && parts.count > 1 { continue }
                if pair < 4 && !(tails.count == 1 && tail.hasSuffix("?")) { continue }
            }
            let score = pair - 0.08*Double(tail.utf8.count)
            if score > best { best = score; result = tail }
        }
        return result
    }

    // Count actual openings separately. A continuation seen after a
    // modal ("can we meet") needn't be the default after a bare "we".
    private static let openings: [String:[String:Int]] = {
        var starts = [String:[String:Int]]()
        for sentence in corpus.split(whereSeparator:{ $0 == "." || $0.isNewline }) {
            let words = sentence.split(separator:" ").prefix(2).map(String.init)
            if words.count == 2 { starts[words[0],default:[:]][words[1],default:0] += 1 }
        }
        return starts
    }()
    private static let chat: [String:[String:Double]] = {
        var counts = [String:[String:Double]]()
        for sentence in corpus.split(whereSeparator:{ $0 == "." || $0.isNewline }) {
            let words = sentence.split(separator:" ").map(String.init)
            for i in words.indices.dropFirst() {
                for n in 1...min(2,i) {
                    let prefix = words[(i-n)..<i].joined(separator:" ")
                    counts[prefix,default:[:]][words[i],default:0] += 1
                }
            }
        }
        return counts.mapValues { row in
            let total = row.values.reduce(0,+)
            return row.mapValues { min(1,0.42+0.58*sqrt($0/total)) }
        }
    }()
    // A completion must actually occur after both prefix words in the
    // same sentence. Abstain when the corpus gives competing endings.
    private static let completions: [String:String] = {
        var endings = [String:Set<String>]()
        for sentence in corpus.split(whereSeparator:{ $0 == "." || $0.isNewline }) {
            let words = sentence.split(separator:" ")
            for i in words.indices.dropFirst(2) {
                let key = words[(i-2)..<i].joined(separator:" ")
                let phrase = words[i...].prefix(3).map { $0 == "i" ? "I" : String($0) }.joined(separator:" ")
                endings[key,default:[]].insert(phrase)
            }
        }
        return endings.compactMapValues { choices in
            guard choices.count == 1, let phrase = choices.first, phrase.contains(" ") else { return nil }
            return phrase
        }
    }()
    func continuation(after text:String) -> String? {
        guard text.last == " " else { return nil }
        let tail = text.suffix(64).reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" || $0 == " " }
        let key = String(tail.reversed()).lowercased().replacingOccurrences(of:"’",with:"'")
            .split(separator:" ").suffix(2).joined(separator:" ")
        guard let result = Self.completions[key],
              !result.split(separator:" ").contains(where:{ personal[$0.lowercased()] != nil }) else { return nil }
        return result
    }

    // These are retrieval cues, not replacements. Even a strong cue needs
    // a matching stroke. Broad cues can expose an alternative only.
    private static let acronymCues: [String:[String]] = [
        "generative":["ai"], "responsible":["ai"], "applied":["ai","ml"],
        "frontier":["ai"], "multimodal":["ai","llm"], "openai":["api","sdk","cli"],
        "anthropic":["api","sdk"], "claude":["api","cli"], "codex":["cli","sdk"],
        "local":["llm","ai"], "hosted":["llm"], "smaller":["llm"],
        "train an":["llm"], "run an":["llm"], "running an":["llm"],
        "query an":["llm","api"], "call an":["api","llm"], "call the":["api"],
        "open an":["api","ide"], "public":["api"], "rest":["api"], "graphql":["api"],
        "external":["api","gpu"], "private":["api"], "internal":["api"],
        "install the":["sdk","cli"], "installing the":["sdk","cli"],
        "update the":["sdk","cli","ui"], "configure":["mcp","dns","ssh","sso"],
        "add an":["mcp","api"], "use an":["mcp","llm","api","ide","sdk"],
        "set up":["mcp","dns","ssh","sso"], "enable":["mcp","ssh","sso","mfa"],
        "merge":["pr"], "merge the":["pr"], "merge my":["pr"], "merged the":["pr"],
        "review the":["pr","ui"], "review my":["pr"], "open a":["pr","pdf"],
        "create a":["pr","pdf"], "submit a":["pr"],
        "dedicated":["gpu"], "integrated":["gpu"], "nvidia":["gpu"],
        "amd":["gpu","cpu"], "intel":["cpu","gpu"], "apple silicon":["gpu","cpu"],
        "redesign the":["ui","ux"], "improve the":["ux","ui"],
        "design the":["ui"], "new":["ui","gpu"], "better":["ux","ui"],
        "scan the":["qr"], "scan a":["qr"], "scanning a":["qr"],
        "copy the":["url"], "paste the":["url","json"], "shorten the":["url"],
        "as a":["pdf","png","csv"], "as an":["svg"], "save a":["pdf"],
        "export to":["pdf","csv","json"], "convert to":["pdf","json","csv"],
        "attach a":["pdf"], "connect to":["vpn"], "using a":["vpn","gpu"],
        "write a":["sql"], "run the":["sql","cli"], "execute a":["sql"],
        "valid":["json","html","url"], "parse":["json","html","csv"],
        "parse the":["json","html","csv"], "raw":["json","html"], "nested":["json"],
        "open your":["ide"], "in my":["ide"], "in your":["ide"],
        "ios":["sdk","ui","api"], "android":["sdk","ui"], "using":["ai","ml"],
        "vector":["db"], "an existing":["pr","api","mcp"]
    ]
    private static let weakCues: [String:[String]] = [
        "an":["llm","mcp","ide","api","sdk"], "your":["ide","vpn"],
        "the":["ui","api","cpu","gpu"], "a":["qr","vpn","pr"],
        "on":["ios"], "for":["ios"]
    ]
    private static func initialisms(after prev:String,prefix:[String]) -> (words:[String], weak:Bool)? {
        if prefix.count >= 2, let matches = acronymCues[prefix.suffix(2).joined(separator:" ").lowercased()] {
            return (matches,false)
        }
        if let matches = acronymCues[prev] { return (matches,false) }
        if let matches = weakCues[prev] { return (matches,true) }
        return nil
    }

    private func conversation(_ previous:String, prefix:[String]) -> [String:Double] {
        let article = previous == "the" || previous == "a" || previous == "an"
        // An article alone tells us little. Back off across articles only
        // when no exact two-word context is available, e.g. "book a" can
        // suggest some of the same nouns as "book the".
        var result = Self.chat[previous] ?? [:]
        if article { result = result.mapValues { $0*0.25 } }
        if prefix.count == 1, !article, let row = Self.openings[previous] {
            for (word,count) in row where count >= 2 {
                result[word,default:0] += 0.78
            }
        }
        if prefix.count >= 2 {
            let pair = prefix.suffix(2).map { $0.lowercased() }
            if let row = Self.chat[pair.joined(separator:" ")] {
                // Distinguish identical paths in "can we meet" and "when we met".
                result = result.mapValues { $0*0.35 }
                for (word,strength) in row { result[word] = 1.4*strength }
            } else if article {
                for other in ["a","an","the"] where other != previous {
                    guard let row = Self.chat[pair[0]+" "+other] else { continue }
                    for (word,strength) in row { result[word] = max(result[word] ?? 0,0.85*strength) }
                }
            }
        }
        return result
    }

    #if DUCKING_TRAINING || DUCKING_TRAIN_JOINT || DUCKING_TRAIN_LIFT || DUCKING_TRAIN_DIRECT || DUCKING_TRAIN_TIMING
    var trainingRow: ((String,[Double]) -> Void)?
    #endif
    private struct TemplateFit {
        let trail:[Point]
        // Reuse one buffer across candidates and rounding passes. Keep the
        // cumulative distance beside its point so a segment needs two reads.
        private struct Waypoint {
            var point = Point(0,0)
            var length = 0.0
        }
        private var template = Array(repeating:Waypoint(),count:24)

        init(trail:[Point]) { self.trail = trail }

        // A rounded path pays a fixed penalty even with a perfect fit.
        // Stop once the remaining budget cannot improve on the best score.
        mutating func bestError(_ path:[Point], limit:Double) -> Double {
            var best = error(path,0,cutoff:limit)
            guard path.count > 2 else { return best }
            // Round the pruning threshold outwards to keep ties eligible.
            for (rounding,penalty) in [(0.095,0.07),(0.18,0.19)] {
                let budget = min(limit,best)
                if budget < penalty { break }
                let cutoff = (budget.nextUp-penalty).nextUp
                best = min(best,error(path,rounding,cutoff:cutoff)+penalty)
            }
            return best
        }

        private mutating func error(_ path:[Point],_ rounding:Double, cutoff:Double) -> Double {
            if path.count > template.count {
                template = Array(repeating:Waypoint(),count:path.count)
            }
            let trail = self.trail
            return template.withUnsafeMutableBufferPointer { buffer in
                var previous = path[0], length = 0.0
                buffer[0] = Waypoint(point:previous)
                for i in 1..<path.count {
                    var q = path[i]
                    if rounding > 0 && i+1 < path.count {
                        let before = path[i-1], after = path[i+1]
                        q = Point(q.x+(before.x+after.x-2*q.x)*rounding,q.y+(before.y+after.y-2*q.y)*rounding)
                    }
                    length += previous.distance(q)
                    buffer[i] = Waypoint(point:q,length:length)
                    previous = q
                }
                // Advance the segment only at a boundary. Most adjacent
                // samples share both endpoints and the same denominator.
                let step = length/Double(trail.count-1)
                var i = 1, total = 0.0
                var start = buffer[0]
                for j in 1..<path.count {
                    let end = buffer[j]
                    let span = max(0.000001,end.length-start.length)
                    let u = start.point, v = end.point
                    let dx = v.x-u.x, dy = v.y-u.y
                    while i < trail.count-1 {
                        let target = step*Double(i)
                        if target >= end.length && j < path.count-1 { break }
                        let t = (target-start.length)/span
                        let x = u.x+dx*t-trail[i].x, y = u.y+dy*t-trail[i].y
                        total += (x*x+y*y).squareRoot()
                        if total >= cutoff*5 { return total/5 }
                        i += 1
                    }
                    if i == trail.count-1 { break }
                    start = end
                }
                return total/5
            }
        }
    }

    func swipe(_ points: [Point], after previous: String = "", memory:EditMemory? = nil, preferCommon:Bool = true,
               habits:TypingHabits? = nil, phrasePrefix:[String] = [],
               closeMatches: ((Int)->Void)? = nil) -> [String] {
        let trail = Self.sample(points)
        guard let a = trail.first, let b = trail.last else { return [] }
        let prev = previous.lowercased()
        let context = pairs[prev]
        // Articles precede so many words that a single frequent bigram
        // would drown out distinctive turns in the next word.
        let pairWeight = prev == "the" || prev == "an" || prev == "a" ? 0.6 : 1.0
        let chat = conversation(prev,prefix:phrasePrefix)
        // Several ranking stages use the same two words. Compute their
        // embedding at most once, and only when a stage requests it.
        lazy var swipeContext = language?.encode(previous:prev,prefix:phrasePrefix)
        let length = zip(trail,trail.dropFirst()).reduce(0.0) { $0 + $1.0.distance($1.1) }
        let detail = min(1,max(0,(length-9)/9))
        let shortlist = 18
        let learned = memory?.matchingSwipes(trail,prefix:phrasePrefix) ?? [:]
        let pending = habits?.needsCandidates == true || !learned.isEmpty
        func match(_ word:String) -> EditMemory.SwipeMatch? {
            guard !learned.isEmpty, let memory else { return nil }
            return learned[memory.swipeID(word)]
        }
        typealias Match = (text:String,score:Double,prior:Double)
        var best = [Match](), restrictedMatches = [Match]()
        // Keep one near miss outside the normal shortlist. These candidates
        // never displace a common word during geometry and context ranking.
        var reserve:Match?
        #if DUCKING_TRAIN_RECOVERY
        let allowRecovery = preferCommon
        #else
        let allowRecovery = preferCommon && language?.recovery != nil
        #endif
        func ordered(_ lhs:Match,_ rhs:Match) -> Bool {
            lhs.score == rhs.score ? lhs.text < rhs.text : lhs.score < rhs.score
        }
        // Keep two bounded queues, even with a long history or a large
        // personal dictionary. Avoid sorting an entire bucket on every lift.
        func offer(_ hit:Match, to queue:inout [Match]) {
            var lo = 0, hi = queue.count
            while lo < hi {
                let mid = (lo+hi)/2
                if ordered(hit,queue[mid]) { hi = mid } else { lo = mid+1 }
            }
            guard lo < shortlist else { return }
            if queue.count == shortlist { queue.removeLast() }
            queue.insert(hit,at:lo)
        }
        var path = [Point]()
        path.reserveCapacity(24)
        var alignment = TemplateFit(trail:trail)
        // Every rounded template stays inside its keys' bounding box.
        // Distance outside either axis lower-bounds the full shape error,
        // so entire candidates can be dismissed without building a path.
        var left = Array(repeating:0.0,count:20), right = left
        var top = Array(repeating:0.0,count:3), bottom = top
        for pt in trail.dropFirst().dropLast() {
            for i in 1...19 {
                let delta = Double(i)*0.5-pt.x
                left[i] += max(0,delta)
                right[i] -= min(0,delta)
            }
            for i in 0...2 {
                let delta = Double(i)+0.5-pt.y
                top[i] += max(0,delta)
                bottom[i] -= min(0,delta)
            }
        }
        // The nearest endpoints usually fill the shortlist first. A tight
        // cutoff then prunes distant paths before template alignment.
        var nearby = [(bucket:Int,cost:Double)]()
        for (i,start) in Self.keys.enumerated() where start.distance(a) < 1.45 {
            for (j,end) in Self.keys.enumerated() where end.distance(b) < 1.45 {
                let endpoints = (start.distance(a)+end.distance(b))*0.94
                nearby.append((i*26+j,endpoints))
            }
        }
        nearby.sort { $0.cost < $1.cost }
        for (bucket,endpoints) in nearby {
            // Supplementary words cannot have normal tap history unless
            // the user adds them. Skip the entire tail for short paths.
            let baseOnly = preferCommon && personal.isEmpty && learned.isEmpty &&
                (length <= 5 || endpoints >= 1.68)
            let candidates = extra[bucket].map { strokes[bucket] + $0 } ?? strokes[bucket]
            let count = baseOnly ? baseCounts[bucket] : candidates.count
            let familiar = habits?.mayContain(bucket:bucket) == true
            for stroke in candidates.prefix(count) {
                let restricted = preferCommon && stroke.bonus == .none && (personal.isEmpty || personal[stroke.text] == nil)
                // Long paths with multiple turns can identify specialist
                // words. A less common short word needs a strong phrase cue
                // as well as close endpoints, as in “morning dew”.
                let letters = stroke.text.utf8.count
                let specific = restricted && (
                    (letters >= 5 && length > 5 && endpoints < (letters >= 7 ? 1.68 : 1.20)) ||
                    (letters == 3 && endpoints < 0.95 && (chat[stroke.text] ?? 0) >= 0.85)
                )
                // Shorter spellings stay behind the common-word filter.
                // Longer spellings already qualify under the shape test.
                let recovery = allowRecovery && restricted && (4...6).contains(letters) &&
                    length > 2.35 && endpoints < 1.50
                let hasHistory = pending || (restricted && familiar && habits?.frequent(stroke.text) == true)
                if restricted {
                    if !hasHistory && !specific && !recovery { continue }
                    // A rounded path can be much shorter than its template.
                    // Discard only implausible spans before the full fit.
                    if Double(stroke.span)+3 < length || Double(stroke.span) > length*2.6+4 { continue }
                }
                let language = stroke.prior*0.055 + (restricted ? 0 : (context?[stroke.text] ?? 0)*0.14*pairWeight)
                let bias = endpoints + 0.035*Double(letters) - language - (preferCommon ? stroke.bonus.value : 0)
                var limit = best.count < shortlist ? Double.infinity : best[shortlist-1].score-bias
                let shapeLimit = (letters >= 7 ? 2.2 : 1.65)+2.6*detail
                let recoveryLimit = 2.65+2.5*detail
                if restricted && !hasHistory {
                    // A cheap alignment can stop as soon as it fails both
                    // the ordinary cutoff and the best reserve score.
                    let cap = recovery ? min(recoveryLimit, (reserve?.score ?? .infinity)-bias) : 0
                    limit = min(limit, max(specific ? shapeLimit : 0, cap))
                }
                if restricted && !specific && restrictedMatches.count == shortlist {
                    limit = min(limit,restrictedMatches[shortlist-1].score-bias)
                }
                guard limit > 0,
                      left[Int(stroke.left)] + right[Int(stroke.right)] <= limit*5,
                      top[Int(stroke.top)] + bottom[Int(stroke.bottom)] <= limit*5 else { continue }
                path.removeAll(keepingCapacity:true)
                for byte in stroke.text.utf8 where (97...122).contains(byte) {
                    path.append(Self.keys[Int(byte-97)])
                }
                let cost = alignment.bestError(path,limit:limit)
                let score = bias + cost
                if best.count == shortlist && score >= best[shortlist-1].score { continue }
                if specific && cost < shapeLimit {
                    offer((stroke.text,score+0.36,stroke.prior),to:&best)
                    continue
                }
                if recovery, cost < recoveryLimit,
                   score < (reserve?.score ?? .infinity) {
                    reserve = (stroke.text,score,stroke.prior)
                }
                if restricted && hasHistory {
                    offer((stroke.text,score,stroke.prior),to:&restrictedMatches)
                    continue
                }
                if !restricted { offer((stroke.text,score,stroke.prior),to:&best) }
            }
        }
        // A second shortlist keeps dictionary noise from crowding out
        // everyday words and bounds the number of local history lookups.
        if !restrictedMatches.isEmpty {
            for hit in restrictedMatches {
                if best.count == shortlist && hit.score > best[shortlist-1].score { break }
                if habits?.frequent(hit.text) == true || match(hit.text) != nil {
                    offer(hit,to:&best)
                }
            }
        }
        // Only run the more expensive alignment on plausible candidates.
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
        var boosts = [Double]()
        var fits = [Double]()
        var exact = false
        var directLifts = IndexSet()
        var personalMatches = IndexSet()
        for i in best.indices {
            let keys = Layout.path(best[i].text)
            let fit = Self.flexibleFit(trail,keys:keys)
            fits.append(fit)
            #if DUCKING_TRAINING
            trainingRow?(best[i].text,GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit))
            #endif
            let evidence = min(0.65,(context?[best[i].text] ?? 0)*0.1)*pairWeight
            // Conversational priors help on short, uncertain strokes. Ease off
            // when landmarks agree or the path supplies its own evidence.
            let uncertainty = keys.count <= 4 ? min(1,fit/1.4)*(1-detail) : 0
            let frequency = best[i].prior * (0.052-0.027*short)
            if fit < 0.12 { exact = true }
            let informal = Self.shorthand.contains(best[i].text) ? 0.07 : 0
            let word = best[i].text
            if personal[word] != nil { personalMatches.insert(i) }
            let everyday = preferCommon ? everydayBonus(word).value * min(1,fit*2) * (1-0.75*short) : 0
            var cost = (0.22+short*0.15)*best[i].score + fit
            // Repeated letters share the same path ("bf" and "bff").
            if preferCommon, let start = keys.first, let end = keys.last,
               start != end, keys.drop(while:{ $0 == start }).allSatisfy({ $0 == end }) {
                let miss = max(a.distance(start),b.distance(end))
                let tolerance = keys.count == 2 && a.distance(b) < 1.65 ? 0.76 : 0.68
                cost -= straight * max(0,min(1,(tolerance-miss)/0.25)) * 1.15
                // A very short sweep between adjacent keys often coasts
                // into the following key. Only favor frequent short words
                // if the start was precise and the lift was ambiguous.
                if keys.count == 2 && best[i].prior > 7 && start.distance(end) <= 1.1 &&
                   a.distance(start) < 0.44 && b.distance(end) < 0.91 && length < 1.93 {
                    cost -= straight*min(1.25,1.6*b.distance(end))
                }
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
                        if liftCost < cost {
                            cost = liftCost
                            directLifts.insert(i)
                        }
                    }
                }
            }
            let prior = chat[word,default:0] * (1.03-0.68*detail)
            let repeatBias = preferredDoubles.contains(word)
                ? 0.22 * min(1,fit*2) * max(0,min(1,(0.86-a.distance(keys[0]))/0.5)) : 0
            best[i].score = cost - frequency - evidence - informal - everyday
            let commonBoost = keys.count <= 2 ? best[i].prior*0.037*uncertainty : max(0,best[i].prior-7)*0.08*uncertainty
            boosts.append(prior + (previous.isEmpty && keys.count > 2 ? 0 : commonBoost) + repeatBias)
        }
        if !exact {
            for i in best.indices { best[i].score -= boosts[i] }
            #if DUCKING_TRAIN_JOINT
            if points.count > 4, length > 0.7 {
                let hidden = swipeContext
                for i in best.indices.sorted(by:{ ordered(best[$0],best[$1]) }).prefix(6) {
                    let hit = best[i], word = hit.text
                    let features = jointFeatures(word,trail:trail,points:points,length:length,fit:fits[i],
                        prior:hit.prior,pair:context?[word] ?? 0,hint:chat[word] ?? 0,hidden:hidden)
                    trainingRow?(word,features)
                }
            }
            #elseif !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL
            if preferCommon {
                for i in best.indices where Self.frequentMessages.contains(best[i].text) {
                    best[i].score -= 0.18
                }
            }
            var shapes = Array<[Double]?>(repeating:nil,count:best.count)
            // Re-evaluate only plausible readings. Replace part of the
            // geometric cost, keeping context and local corrections intact.
            if points.count > 4, length > 0.7,
               let leader = best.indices.min(by:{ ordered(best[$0],best[$1]) }),
               !directLifts.contains(leader) {
                let floor = best[leader].score
                // Tangent estimates need more than isolated key landmarks.
                let support = min(1,(Double(points.count)-4)/max(8,length*0.75))
                let weight = 0.74 * support
                let uncertainty = min(1,max(0,(fits[leader]-0.4)/1.3))
                // Avoid undoing explicit phrase evidence on ambiguous
                // paths ("off" vs "of"). Use frequency as a fallback.
                let contextual = best.contains { $0.score-floor < 1 && chat[$0.text] != nil }
                let priorWeight = preferCommon && !contextual ? 0.09 * uncertainty * (1-detail) : 0
                for i in best.indices where best[i].score-floor < 2.4 {
                    let keys = Layout.path(best[i].text)
                    let shape = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fits[i])
                    shapes[i] = shape
                    let logit = GestureRanker.score(shape)
                    // Calibrate this model's output to the scale of the
                    // alignment cost. Bound its influence on any one word.
                    let correction = fits[i] + (logit-18)*0.22
                    best[i].score -= support * priorWeight * max(0,min(5,best[i].prior-3))
                    best[i].score -= weight * max(-1.4,min(1.4,correction))
                }
            }
            #endif
            // Share the two-word encoding across both final passes.
            let hidden = preferCommon ? swipeContext : nil
            if preferCommon, !prev.isEmpty, detail < 1, let language,
               let leader = best.indices.min(by:{ ordered(best[$0],best[$1]) }),
               !directLifts.contains(leader), fits[leader] > 0.3,
               let hidden {
                let floor = best[leader].score
                let targeted = best.contains { $0.score-floor < 1 && (chat[$0.text] ?? 0) > 0.65 }
                let weight = (targeted ? 0.12 : 0.3) * (1-detail) * min(1,(fits[leader]-0.3)/0.85)
                for i in best.indices where best[i].score-floor < 1.25 {
                    best[i].score -= weight * language.lift(best[i].text,after:hidden)
                }
            }
            #if !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL && !DUCKING_TRAIN_JOINT && !DUCKING_SKIP_JOINT
            if preferCommon, points.count > 5, length > 0.7,
               let leader = best.indices.min(by:{ ordered(best[$0],best[$1]) }),
               !directLifts.contains(leader) {
                let floor = best[leader].score
                let rivals = best.indices.filter { best[$0].score-floor < 2.35 }
                // Strong conversational evidence and straight short swipes
                // need less help from a model trained partly on formal prose.
                let targeted = rivals.contains { best[$0].score-floor < 0.7 && (chat[best[$0].text] ?? 0) >= 0.6 }
                let winner = best[leader].text
                let clearLine = winner.utf8.count == 2 && (straight > 0.35 || prev.isEmpty)
                let familiar = Self.frequentMessages.contains(winner) && fits[leader] < 2.3
                if rivals.count > 1 && !rivals.contains(where:personalMatches.contains) && !targeted && !clearLine && !familiar {
                    // Repeated letters can trace identical keys (meet/met).
                    // Score each path once and keep the existing difference
                    // between its spellings for phrase and personal ranking.
                    var representatives = [String:Int]()
                    let paths = rivals.map { i -> String in
                        var spelling = ""
                        for c in best[i].text where c.isLetter && spelling.last != c { spelling.append(c) }
                        if let old = representatives[spelling], ordered(best[old],best[i]) { return spelling }
                        representatives[spelling] = i
                        return spelling
                    }
                    if representatives.count > 1 {
                        let logits = representatives.mapValues { i -> Double in
                            let hit = best[i], word = hit.text
                            let features = jointFeatures(word,trail:trail,points:points,length:length,
                                fit:fits[i],prior:hit.prior,pair:context?[word] ?? 0,hint:chat[word] ?? 0,
                                hidden:hidden,shape:shapes[i])
                            return JointRanker.score(features)
                        }
                        let top = logits.values.max()!
                        let support = min(1,(Double(points.count)-5)/max(7,length*0.6))
                        let weight = support * 0.74
                        let changes = representatives.mapValues { best[$0].score-floor }
                        for (i,path) in zip(rivals,paths) {
                            let delta = min(2.25,(top-logits[path]!)*0.26)
                            best[i].score += weight*(delta-changes[path]!)
                        }
                    }
                }
            }
            #if !DUCKING_SKIP_LIFT
            // Compare close readings of shorter gestures. Use the actual
            // samples near both endpoints and the earlier ranking margin.
            if preferCommon, points.count >= 6, length > 0.7, length < 16, best.count >= 2 {
                let order = best.indices.sorted { ordered(best[$0],best[$1]) }
                let lead = order[0], floor = best[lead].score
                func endpointFeatures(_ i:Int) -> [Double] {
                    let hit = best[i], word = hit.text
                    var features = jointFeatures(word,trail:trail,points:points,length:length,
                        fit:fits[i],prior:hit.prior,pair:context?[word] ?? 0,hint:chat[word] ?? 0,
                        hidden:hidden,shape:shapes[i])
                    features += [hit.score-floor,prev.isEmpty ? 0 : 1,
                                 min(120,Double(points.count)),Self.shorthand.contains(word) ? 1 : 0]
                    Self.endpoints(&features,keys:Layout.path(word),points:points)
                    return features
                }
                if best[order[1]].score-floor < 2.2 && best[lead].text.utf8.count <= 7 {
                    #if DUCKING_TRAIN_LIFT
                    for i in order.prefix(4) { trainingRow?(best[i].text,endpointFeatures(i)) }
                    #else
                    let close = order.prefix(4).prefix { best[$0].score-floor < 1.5 }
                    let protected = directLifts.contains(lead) ||
                        (prev.isEmpty && best[lead].text.utf8.count == 2) ||
                        Self.frequentMessages.contains(best[lead].text) ||
                        close.contains { personalMatches.contains($0) || (chat[best[$0].text] ?? 0) >= 0.6 }
                    if close.count > 1 && !protected {
                        // Identical sequences of keys carry no extra evidence
                        // for a repeated letter. Keep those spellings together.
                        var deltas = [String:Double]()
                        let scale = prev.isEmpty ? 0.14 : 0.36
                        let base = LiftRanker.score(endpointFeatures(lead))
                        for i in close {
                            var path = ""
                            for c in best[i].text where c.isLetter && path.last != c { path.append(c) }
                            if let change = deltas[path] { best[i].score += change; continue }
                            let logit = i == lead ? base : LiftRanker.score(endpointFeatures(i))
                            // Promote evidence for a different winner. Demoting
                            // every runner-up would remove useful alternatives
                            // such as “ig” from the visible three choices.
                            let boost = min(1.5,(logit-base)*scale)
                            let change = boost > best[i].score-floor ? -boost : 0
                            deltas[path] = change
                            best[i].score += change
                        }
                    }
                    #endif
                }
            }
            #endif
            #endif
            #if !DUCKING_TRAINING && !DUCKING_TRAIN_JOINT && !DUCKING_TRAIN_LIFT && !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_DIRECT
            // A shared offset at both ends points to a shifted thumb.
            // A late lift is more likely along the motion than across it.
            if preferCommon, points.count >= 6, length < 6.8, deviation < 0.62, best.count >= 4 {
                let order = best.indices.sorted { ordered(best[$0],best[$1]) }
                let lead = order[0], floor = best[lead].score
                if best[order[1]].score-floor < 2.6, best[lead].text.utf8.count <= 4,
                   order.prefix(3).contains(where:{best[$0].text.utf8.count == 2}),
                   !order.prefix(4).contains(where:personalMatches.contains) {
                    func directFeatures(_ i:Int) -> DirectRanker.Input {
                        let hit = best[i], word = hit.text
                        let keys = Layout.path(word)
                        let start = keys[0], end = keys[keys.count-1]
                        let span = max(0.25,start.distance(end))
                        let dx = (end.x-start.x)/span, dy = (end.y-start.y)/span
                        let sx = a.x-start.x, sy = a.y-start.y
                        let ex = b.x-end.x, ey = b.y-end.y
                        let along = ex*dx + ey*dy, across = ey*dx - ex*dy
                        let shift = Point(ex-0.35*sx,ey-0.35*sy)
                        let forward = shift.x*dx + shift.y*dy
                        let lateral = shift.y*dx - shift.x*dy
                        let offset = a.distance(start)
                        let early = points[points.count/6].distance(start)
                        let late = points[points.count-1-points.count/6].distance(end)
                        return DirectRanker.Input(values:[hit.score-floor, fits[i], hit.prior, spoken[word] ?? 0,
                                context?[word] ?? 0, chat[word] ?? 0,
                                hidden.flatMap { language?.lift(word,after:$0) } ?? 0,
                                prev.isEmpty ? 0 : 1, Self.shorthand.contains(word) ? 1 : 0,
                                Self.frequentMessages.contains(word) ? 1 : 0,
                                Double(keys.count), Double(word.utf8.count), length, deviation,
                                offset, b.distance(end), abs(along), abs(across), along,
                                offset*offset, (forward-0.12)*(forward-0.12), lateral*lateral,
                                early, late, length-span, directLifts.contains(i) ? 1 : 0],
                                startError:offset,endError:b.distance(end))
                    }
                    #if DUCKING_TRAIN_DIRECT
                    for i in order.prefix(4) { trainingRow?(best[i].text,directFeatures(i).values) }
                    #else
                    // Preserve a well-centered direct stroke and any evidence
                    // for extra letters, including a repeated terminal key.
                    let winner = best[lead].text
                    if winner.utf8.count == 2 || winner.contains("'") {
                        let base = directFeatures(lead)
                        let original = winner.contains("'") ? winner.filter(\.isLetter) : winner
                        if max(base.startError,base.endError) > 0.42 || winner.contains("'") {
                            let score = DirectRanker.score(base.values)
                            for i in order.dropFirst().prefix(3) where best[i].text.utf8.count == 2 &&
                                best[i].score-floor < 1.65 {
                                guard best[i].text != original else { continue }
                                let input = directFeatures(i)
                                guard input.startError < 0.9, input.endError < 1.15 else { continue }
                                let boost = min(1.65,0.55*(DirectRanker.score(input.values)-score))
                                if boost > best[i].score-floor { best[i].score -= boost }
                            }
                        }
                    }
                    #endif
                }
            }
            #endif
            #if !DUCKING_TRAINING && !DUCKING_TRAIN_JOINT && !DUCKING_TRAIN_LIFT && !DUCKING_TRAIN_DIRECT && !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_TIMING
            // Compare the rhythm of a sustained stroke only when longer
            // words are plausible. Share shape and context with earlier passes.
            if preferCommon, points.count >= 10, length > 4.2, best.count >= 4 {
                let order = best.indices.sorted { ordered(best[$0],best[$1]) }
                let floor = best[order[0]].score
                if best[order[1]].score-floor < 3, order.prefix(3).contains(where:{ best[$0].text.utf8.count >= 5 }) {
                    func timingFeatures(_ i:Int) -> [Double] {
                        let hit = best[i], word = hit.text
                        var values = jointFeatures(word,trail:trail,points:points,length:length,
                            fit:fits[i],prior:hit.prior,pair:context?[word] ?? 0,hint:chat[word] ?? 0,
                            hidden:hidden,shape:shapes[i])
                        let keys = Layout.path(word)
                        Self.endpoints(&values,keys:keys,points:points)
                        values += [min(5,hit.score-floor),min(120,Double(points.count)),
                                   everydayBonus(word).value,Double(keys.count)/length]
                        TimingRanker.append(&values,points:points,keys:keys)
                        return values
                    }
                    #if DUCKING_TRAIN_TIMING
                    for i in order.prefix(6) { trainingRow?(best[i].text,timingFeatures(i)) }
                    #else
                    let leader = order[0], winner = best[leader].text
                    let close = order.prefix(6).prefix { best[$0].score-floor < 2.4 }
                    if close.count > 1, winner.utf8.count >= 3, !directLifts.contains(leader),
                       !Self.shorthand.contains(winner), !close.contains(where:personalMatches.contains),
                       (chat[winner] ?? 0) < 0.65 {
                        var base: Double?
                        let original = VisitRanker.path(winner)
                        for i in close.dropFirst() {
                            let word = best[i].text
                            guard word.utf8.count >= 4, max(word.utf8.count,winner.utf8.count) >= 5,
                                  !Self.shorthand.contains(word) else { continue }
                            let path = VisitRanker.path(word)
                            guard path != original else { continue }
                            if base == nil { base = TimingRanker.score(timingFeatures(leader)) }
                            guard let base else { continue }
                            let edge = TimingRanker.score(timingFeatures(i))-base
                            let gap = best[i].score-floor
                            let boost = min(2.4,0.26*edge)
                            if boost > gap { best[i].score -= boost }
                        }
                    }
                    #endif
                }
            }
            #endif
        } else if !chat.isEmpty {
            // Distinct spellings like "of" and "off" trace the same keys.
            // Context can break that tie even with an exact gesture.
            for i in best.indices where chat[best[i].text] != nil {
                let keys = Layout.path(best[i].text)
                if Self.sample(keys) == trail { best[i].score -= boosts[i] }
            }
        }
        best.sort(by:ordered)
        #if !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_VISITS
        // Only reopen a common short reading for a deliberate interior
        // visit. Preserve exact paths, shorthand and personal spellings.
        if preferCommon, !exact, points.count >= 9, length < 21,
           let lead = best.first, (2...6).contains(lead.text.utf8.count),
           common.contains(lead.text), personal[lead.text] == nil,
           !Self.shorthand.contains(lead.text), (chat[lead.text] ?? 0) < 0.65 {
            let first = VisitRanker.path(lead.text)
            var seen = [[Point]]()
            var choice = 0, margin = 0.0
            for i in best.indices.dropFirst().prefix(8) {
                let hit = best[i], word = hit.text
                let gap = hit.score-lead.score
                guard gap < 2.2 else { break }
                guard word.utf8.first == lead.text.utf8.first,
                      word.utf8.last == lead.text.utf8.last, word.utf8.count <= 7,
                      personal[word] == nil, common.contains(word), !Self.shorthand.contains(word) else { continue }
                let path = VisitRanker.path(word)
                guard path.count <= 6, let j = VisitRanker.extra(first,path),
                      !seen.contains(path) else { continue }
                // Preserve the existing ordering of spellings sharing a path.
                seen.append(path)
                guard spoken[word,default:0] >= 1 else { continue }
                let motion = VisitRanker.score(VisitRanker.features(points,first,path,j))
                guard motion > 0 else { continue }
                var threshold = 1.1 + 1.4*gap
                if let language, let state = swipeContext,
                   let prior = language.evidence(lead.text,after:state),
                   let next = language.evidence(word,after:state) {
                    // Only a strong language cue can lower the bar, and
                    // only with some evidence of a visit in the gesture.
                    threshold += max(-1.5,min(2,(prior-next)*0.35))
                }
                let advantage = motion-max(0.35,threshold)
                if advantage > margin { choice = i; margin = advantage }
            }
            if choice != 0 {
                var chosen = best.remove(at:choice)
                chosen.score = lead.score-min(0.6,0.1+0.12*margin)
                best.insert(chosen,at:0)
            }
        }
        #endif
        // R and T share the same approach and release in are/ate.
        // Estimate the reach of the turn after removing shared thumb drift.
        // A strongly predictive subject can settle an undershot corner.
        if preferCommon, !exact, points.count >= 6, !prev.isEmpty,
           let lead = best.first, lead.text == "are" || lead.text == "ate",
           personal["are"] == nil, personal["ate"] == nil,
           let bridge = language?.bridge, let state = bridge.context(left:prev),
           let ate = bridge.evidence("ate",after:state), let are = bridge.evidence("are",after:state) {
            let reach = trail.reduce(0.0) { max($0,$1.x) } - 0.55*(a.x-1) - 0.18*(b.x-2.5)
            // Human strokes often overshoot R by half a key. Preserve
            // the common reading for ambiguous subjects until the next
            // word arrives, unless the turn actually reached T.
            let cue = ate-are
            let target: String
            if cue > 3, reach >= 3.48 {
                target = "ate"
            } else if cue < -2 || (cue < 1 && reach < 4.35) {
                target = "are"
            } else {
                target = lead.text
            }
            if lead.text != target, let i = best.firstIndex(where:{ $0.text == target }),
               best[i].score-lead.score < 2.65 {
                var chosen = best.remove(at:i)
                chosen.score = lead.score-0.18
                best.insert(chosen,at:0)
            }
        }
        // Resolve a boundary lift between a word and an everyday
        // abbreviation. Keep clear hits and explicit phrase cues intact.
        if preferCommon, !exact, points.count >= 6, straight > 0.5, length < 6,
           let lead = best.first, lead.text.utf8.count == 2, personal[lead.text] == nil,
           (chat[lead.text] ?? 0) < 0.6,
           !(lead.text == "if" && Self.conditionalCues.contains(prev)),
           let i = best.indices.dropFirst().prefix(2).first(where:{
               let hit = best[$0]
               return hit.score-lead.score < 1.2 && personal[hit.text] == nil &&
                      Self.neighboringShortcut(hit.text,over:lead.text,from:a,to:b)
           }) {
            var chosen = best.remove(at:i)
            chosen.score = lead.score - 0.12
            best.insert(chosen,at:0)
        }
        // Repeated letters don't add a turn. Give the grammatical reading
        // a narrow lead, preserving the original as a selectable alternative.
        if preferCommon, let lead = best.first, !prev.isEmpty, personal[lead.text] == nil,
           let form = Self.repeatedLetterForm(lead.text,after:prev,prefix:phrasePrefix),
           form != lead.text, personal[form] == nil,
           let index = best.firstIndex(where:{ $0.text == form }) {
            var chosen = best.remove(at:index)
            chosen.score = lead.score-0.16
            best.insert(chosen,at:0)
        }
        #if !DUCKING_SKIP_RECOGNITION
        // The classifier sees the complete path even if the correct
        // spelling fell outside the endpoint search. Compare both readings
        // before applying personal corrections and phrase preferences.
        func eligible(_ w:String) -> Bool {
            #if DUCKING_TRAIN_SELECTION
            return true
            #else
            // Leave the subject-sensitive are/ate decision and explicit
            // user choices to the models that have that information.
            if !prev.isEmpty && (w == "are" || w == "ate") { return false }
            return w.utf8.count <= 6 && personal[w] == nil && !Self.frequentMessages.contains(w) &&
                   (chat[w] ?? 0) < 0.60 && !(w == "if" && Self.conditionalCues.contains(prev))
            #endif
        }
        func canPropose(_ w:String) -> Bool {
            #if DUCKING_TRAIN_SELECTION
            return true
            #else
            return personal[w] == nil && (common.contains(w) || Self.shorthand.contains(w)) &&
                !w.contains("'") && !Self.fragments.contains(w)
            #endif
        }
        if preferCommon, !exact, let lead = best.first, eligible(lead.text), let language,
           let recognizer = language.recognizer,
           let vote = recognizer.recognize(points,trail:trail,length:length),
           lead.text != vote.word, canPropose(vote.word), VisitRanker.path(lead.text) != VisitRanker.path(vote.word) {
            let w = lead.text, c = vote.word
            let state = swipeContext
            let i = best.firstIndex(where:{$0.text == c})
            let diff = i.map { best[$0].score-lead.score } ?? 5
            let gap = best.count > 1 ? best[1].score-lead.score : 5
            var values = [vote.margin,diff,gap,length,straight,Double(points.count)]
            for text in [w,c] {
                let keys = Layout.path(text)
                let fit = Self.flexibleFit(trail,keys:keys)
                let g = GestureRanker.score(GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit))
                values += [fit,g,spoken[text] ?? 0,chat[text] ?? 0,context?[text] ?? 0]
                values += [state.map{language.lift(text,after:$0)} ?? 0,
                           keys[0].distance(a),keys.last!.distance(b),Self.shorthand.contains(text) ? 1:0,
                           Self.frequentMessages.contains(text) ? 1:0,common.contains(text) ? 1:0]
            }
            #if DUCKING_TRAIN_SELECTION
            print("vote",w,c,values.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
            #else
            let confidence = recognizer.confidence(values,original:w,candidate:c)
            // Require more evidence to turn a frequent word into a
            // shortcut. Keep close alternatives for a one-tap correction.
            let shortcut = Self.shorthand.contains(c) && !Self.shorthand.contains(w)
            var threshold = shortcut && spoken[w,default:0] > 3.5 ? 2.0 : 1.1
            if w.utf8.count >= 3, w.dropLast() == c.dropLast() {
                // Endpoints of neighboring words like "buy" and "but"
                // are easy to blur. Avoid reversing a plausible lift.
                threshold = max(threshold,1.9)
            }
            let protect = recognizer.preserveSpecific(w,over:c,listed:terms[w] != nil)
            if !protect, confidence > threshold, values[6] >= 0.30 {
                if let i { best.remove(at:i) }
                let score = lead.score-min(0.55,0.10+0.1*(confidence-threshold))
                best.insert((c,score,0),at:0)
            } else if confidence > 0, vote.margin > 1, values[6] >= 0.30,
                      (i ?? best.count) >= 3, best[2].score-lead.score > 0.74 {
                if let i { best.remove(at:i) }
                let score = (max(best[1].score,lead.score+0.74)+best[2].score)*0.5
                best.insert((c,score,0),at:2)
            }
            #endif
        }
        #endif
        // Only a close challenger warrants the additional alignment. Compare
        // the two paths after ordinary ranking, before personal corrections.
        if let alt = reserve, let lead = best.first, !exact, alt.score-lead.score < 1.91,
           personal[lead.text] == nil, !best.contains(where: { $0.text == alt.text }) {
            let hidden = swipeContext
            var features = [length,straight,Double(points.count),alt.score,lead.score,
                            best.count >= 2 ? best[1].score-lead.score : 5]
            // Six shared features followed by two groups of sixteen. The
            // joint scorer supplies timed key distances and language lift.
            let firstFit = features.count
            let alternateFit = firstFit + 16
            for hit in [lead,alt] {
                let word = hit.text, keys = Layout.path(word)
                let fit = Self.flexibleFit(trail,keys:keys)
                let shape = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
                let pair = context?[word] ?? 0, hint = chat[word] ?? 0
                let joint = jointFeatures(word,trail:trail,points:points,length:length,fit:fit,prior:hit.prior,
                                          pair:pair,hint:hint,hidden:hidden,shape:shape)
                features += [fit,GestureRanker.score(shape),JointRanker.score(joint),Double(keys.count),
                             a.distance(keys[0]),b.distance(keys.last!),hit.prior,spoken[word] ?? 0,
                             pair,hint,common.contains(word) ? 1:0,terms[word] != nil ? 1:0,
                             Self.shorthand.contains(word) ? 1:0,joint[41],joint[42],joint[38]]
            }
            for j in 0..<6 { features.append(features[firstFit+j]-features[alternateFit+j]) }
            #if DUCKING_TRAIN_RECOVERY
            if points.count >= 6 {
                print("reserve",lead.text,alt.text,features.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
            }
            #else
            let rank = recognized[alt.text] ?? 65000
            features.append(log(65536 / Double(Int(rank)+1)))
            let score = language?.recovery?.score(features) ?? -.infinity
            // Keep a clear trace for a specific word. For fuzzy traces,
            // demand more evidence against conversational and saved forms.
            let precise = features[alternateFit] < 0.12
            let protect = terms[lead.text] != nil || Self.frequentMessages.contains(lead.text)
                || (chat[lead.text] ?? 0) >= 0.60
            // If only the lift differs, a slight overshoot should usually
            // leave a familiar spelling intact (e.g. Alex vs Alec).
            let sameStem = lead.text.dropLast() == alt.text.dropLast()
            let frequency = spoken[lead.text] ?? 0
            var threshold = max(1.45,0.8+0.7*frequency)
            if lead.text.utf8.count <= 3 { threshold = max(threshold,2.5) }
            if sameStem && frequency > 0 { threshold = max(threshold,3.1) }
            if protect { threshold = max(threshold,3.5) }
            if precise || (points.count >= 6 && score > threshold) {
                best.insert((alt.text,lead.score-0.18,alt.prior),at:0)
            } else if points.count >= 6, score > -1.5, !protect, best.count >= 3,
                      best[2].score-lead.score > 0.74 {
                let cost = (max(best[1].score,lead.score+0.74)+best[2].score)*0.5
                best.insert((alt.text,cost,alt.prior),at:2)
            }
            #endif
        }
        // A short word and a much more detailed stroke can share both
        // endpoints. Recheck the rhythm against a small set of alternatives.
        #if DUCKING_TRAIN_PHRASING
        let compare = true
        #else
        let compare = language?.phrasing != nil
        #endif
        if compare, preferCommon, !exact, points.count >= 6, length >= 1.7, length <= 18,
           let lead = best.first, lead.text.utf8.count <= 6, personal[lead.text] == nil {
            let root = lead.text
            #if !DUCKING_TRAIN_PHRASING
            let revisit = !Self.shorthand.contains(root) && !Self.frequentMessages.contains(root)
                && (chat[root] ?? 0) <= 0.65 && !(root == "if" && Self.conditionalCues.contains(prev))
            let short = root.utf8.count == 2
            let expanded = Self.compactWords.contains(root)
            #endif
            let candidates = best.indices.dropFirst().prefix(4).filter { i in
                let word = best[i].text
                guard (2...6).contains(word.utf8.count), max(root.utf8.count,word.utf8.count) >= 4,
                      word.utf8.first == root.utf8.first, personal[word] == nil else { return false }
                #if DUCKING_TRAIN_PHRASING
                // Include harder negatives in the offline training set.
                guard best[i].score-lead.score < 3.5,
                      common.contains(word) || Self.shorthand.contains(word) else { return false }
                #else
                guard revisit, best[i].score-lead.score < 2.5, common.contains(word),
                      short || expanded || Self.compactWords.contains(word),
                      !Self.shorthand.contains(word) else { return false }
                #endif
                return VisitRanker.path(root) != VisitRanker.path(word)
            }
            if !candidates.isEmpty {
                let state = swipeContext
                func reading(_ i:Int) -> [Double] {
                    let hit = best[i], word = hit.text
                    let keys = Layout.path(word)
                    let fit = Self.flexibleFit(trail,keys:keys)
                    let path = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
                    var x = jointFeatures(word,trail:trail,points:points,length:length,fit:fit,prior:hit.prior,
                        pair:context?[word] ?? 0,hint:chat[word] ?? 0,hidden:state,shape:path)
                    let joint = JointRanker.score(x)
                    Self.endpoints(&x,keys:keys,points:points)
                    x += [min(5,hit.score-lead.score),min(120,Double(points.count)),
                          everydayBonus(word).value,Double(keys.count)/length]
                    TimingRanker.append(&x,points:points,keys:keys)
                    // Each word contributes 22 values. Reuse the joint and timing
                    // inputs for key proximity, dwell, lift and language evidence.
                    var features = [fit,GestureRanker.score(path),joint,TimingRanker.score(x)]
                    features += [Double(keys.count),a.distance(keys[0]),b.distance(keys.last!)]
                    features += [x[41],x[42],x[43],x[44],x[54],x[55],x[57],x[58]]
                    features += [hit.prior,spoken[word] ?? 0,x[36],x[37],x[38],
                                 common.contains(word) ? 1:0, Self.shorthand.contains(word) ? 1:0]
                    return features
                }
                let original = reading(0)
                #if !DUCKING_TRAIN_PHRASING
                var choice = 0, margin = 0.0
                #endif
                for i in candidates {
                    let hit = best[i], word = hit.text
                    var inputs = [length,straight,Double(points.count),deviation,lead.score,hit.score-lead.score,
                                  Double(i),root.last == word.last ? 1:0]
                    let other = reading(i)
                    inputs += original + other
                    for j in 0..<10 { inputs.append(original[j]-other[j]) }
                    #if DUCKING_TRAIN_PHRASING
                    print("compare",root,word,inputs.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                    #else
                    // A stronger reading is needed to change a common word
                    // or to reach past the visible alternatives.
                    var threshold = Self.compactWords.contains(word) ? 0.55 : 1.4
                    if !short && (spoken[root] ?? 0) > 3.5 { threshold += 0.8 }
                    if i >= 3 { threshold += 0.3 }
                    if short && (spoken[root] ?? 0) > 4 && (chat[root] ?? 0) > 0 { threshold += 0.75 }
                    let advantage = (language?.phrasing?.score(inputs) ?? -.infinity) - threshold
                    if advantage > margin { choice = i; margin = advantage }
                    #endif
                }
                #if !DUCKING_TRAIN_PHRASING
                if choice != 0 {
                    var chosen = best.remove(at:choice)
                    chosen.score = lead.score-0.15
                    best.insert(chosen,at:0)
                }
                #endif
            }
        }
        // A long stroke can carry enough information for a word outside
        // the general dictionary. Leave direct, short and personal readings
        // alone. Compare a bounded set before applying the user's feedback.
        if !exact, length >= 7, deviation > 1.4, let index = detailIndex,
           let lead = best.first, personal[lead.text] == nil {
            let initial = Self.flexibleFit(trail,keys:Layout.path(lead.text))
            #if DUCKING_TRAIN_DETAIL
            let explore = initial > 0.58, radius = 1.75
            #else
            // The extended list contains names and specialist terminology.
            // Skip its buckets when a familiar reading already fits well.
            let miss = nearby.first?.cost ?? 1
            // A very direct trace can still be mistaken for a shorter
            // word with a different ending. Only search the nearest
            // endpoint bucket when the initial reading is otherwise good.
            let precise = miss < 0.10 || (miss < 0.46 && length >= 12 && initial > 1.05 && lead.score > 1.3)
            let uncertain = length >= 9 && lead.score > 1.8 && initial > 1.65 &&
                terms[lead.text] == nil && (chat[lead.text] ?? 0) < 0.6
            let explore = precise || uncertain, radius = uncertain ? 1.75 : 0.46
            #endif
            if explore {
                let hits = index.search(nearby,trail:trail,length:length,radius:radius,keys:Self.keys) { path,cutoff in
                    let limit = min(cutoff,2.8+2.8*detail)
                    let cost = alignment.bestError(path,limit:limit)
                    guard cost < limit else { return nil }
                    return cost
                }
                if !hits.isEmpty {
                    let state = swipeContext
                    func features(_ w:String,fit:Double,prior:Double) -> [Double] {
                        let keys = Layout.path(w)
                        let motion = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
                        let joint = jointFeatures(w,trail:trail,points:points,length:length,fit:fit,prior:prior,
                            pair:context?[w] ?? 0,hint:chat[w] ?? 0,hidden:state,shape:motion)
                        return [fit,GestureRanker.score(motion),JointRanker.score(joint),Double(keys.count),
                                a.distance(keys[0]),b.distance(keys.last!),joint[41],joint[42],joint[43],joint[44]]
                    }
                    let original = features(lead.text,fit:initial,prior:lead.prior)
                    #if !DUCKING_TRAIN_DETAIL
                    var choice:String?, margin = -Double.infinity
                    #endif
                    for (i,hit) in hits.enumerated() where personal[hit.word] == nil {
                        let fit = Self.flexibleFit(trail,keys:Layout.path(hit.word))
                        #if !DUCKING_TRAIN_DETAIL
                        // Passing close to both endpoints alone cannot override
                        // a common reading such as "some" or explicit intent.
                        if fit >= 0.12 && Self.deliberateOnly.contains(hit.word) { continue }
                        let traced = fit < 0.12 || (precise && fit < 0.46 && fit+0.70 < initial &&
                            !common.contains(lead.text) && (chat[lead.text] ?? 0) < 0.6)
                        if !uncertain && !traced { continue }
                        guard fit < 3.4, fit < initial-0.12 else { continue }
                        #endif
                        let other = features(hit.word,fit:fit,prior:-3)
                        var x = [length,deviation,Double(points.count),lead.score,lead.prior,
                                 spoken[lead.text] ?? 0,context?[lead.text] ?? 0,chat[lead.text] ?? 0,
                                 common.contains(lead.text) ? 1.0:0,terms[lead.text] != nil ? 1.0:0,
                                 Double(i),Double(hit.rank),hit.cost,hit.cost-hits[0].cost]
                        x += original + other
                        for j in 0..<original.count { x.append(original[j]-other[j]) }
                        #if DUCKING_TRAIN_DETAIL
                        print("detail",lead.text,hit.word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                        #else
                        let score = language?.detail?.score(x) ?? -.infinity
                        var penalty = max(0,lead.prior-3)*0.45 + (common.contains(lead.text) ? 1.0 : 0)
                        penalty += Double(max(0,8-hit.word.utf8.count))*0.35
                        // A nearly identical spelling (especially an added
                        // plural) needs its own distinct turn or a precise fit.
                        if score > penalty, abs(hit.word.utf8.count-lead.text.utf8.count) <= 1,
                           Self.distance(Array(lead.text),Array(hit.word)) <= 1 {
                            penalty += 4.0
                        }
                        let advantage = traced ? 10-fit : score-penalty
                        // A small fit difference should keep the established
                        // word in front, even when the alternate is plausible.
                        if !traced && initial-fit < 0.55 && recognized[lead.text] != nil { continue }
                        if advantage > margin { choice = hit.word; margin = advantage }
                        #endif
                    }
                    #if !DUCKING_TRAIN_DETAIL
                    if let choice, margin > 2.3 {
                        best.insert((choice,lead.score-0.18,-3),at:0)
                    } else if let choice, margin > 0.75, best.count >= 3, best[2].score-lead.score > 0.74 {
                        best.insert((choice,best[2].score,-3),at:2)
                    }
                    #endif
                }
            }
        }
        // A saved short spelling can already be in the base dictionary.
        // Give it priority only when the stroke starts on the same key
        // and finishes clearly closer to its own last letter.
        if !personalMatches.isEmpty, !exact, learned.isEmpty, deviation < 0.6,
           let lead = best.first, lead.text.utf8.count == 2, personal[lead.text] == nil,
           let first = lead.text.first, let start = Layout.centers[first], a.distance(start) < 0.7,
           let end = lead.text.last.flatMap({ Layout.centers[$0] }),
           let index = best.indices.dropFirst().prefix(5).first(where:{ i in
               let hit = best[i]
               guard hit.text.utf8.count == 2, hit.text.first == first,
                     personal[hit.text] != nil, hit.score-lead.score < 3,
                     let last = hit.text.last.flatMap({ Layout.centers[$0] }) else { return false }
               return b.distance(last) < 0.48 && b.distance(last)+0.2 < b.distance(end)
           }) {
            var hit = best.remove(at:index)
            hit.score = lead.score-0.1
            best.insert(hit,at:0)
        }
        // A nearly straight swipe can look like several two-key words.
        // Compare start and lift offsets in the direction of each stroke
        // while both preceding words are still available to the ranker.
        #if DUCKING_TRAIN_DIAGONAL
        let compareEnds = true
        #elseif DUCKING_SKIP_NEURAL
        let compareEnds = false
        #else
        let compareEnds = language?.diagonal != nil
        #endif
        let directStroke = points.count >= 5 && deviation < 0.72
        #if DUCKING_TRAIN_CUE
        let usePairContext = true
        #else
        let usePairContext = !prev.isEmpty && learned.isEmpty && language?.pairContext != nil
        #endif
        if compareEnds, preferCommon, !exact, directStroke || (usePairContext && points.count >= 4 && deviation < 0.82),
           let lead = best.first, lead.text.utf8.count == 2, personal[lead.text] == nil,
           habits?.frequent(lead.text) != true, let language {
            func endpoints(_ word:String) -> (Point,Point)? {
                guard let first = word.first, let last = word.last, first != last,
                      let start = Layout.centers[first], let end = Layout.centers[last] else { return nil }
                return (start,end)
            }
            if let (start,end) = endpoints(lead.text),
               max(a.distance(start),b.distance(end)) > (usePairContext ? 0.32 : 0.40) {
                let useMotion = directStroke && max(a.distance(start),b.distance(end)) > 0.40
                #if !DUCKING_TRAIN_DIAGONAL
                let protect = Self.frequentMessages.contains(lead.text) || Self.shorthand.contains(lead.text)
                var choice = 0, margin = 0.0
                #endif
                lazy var bridge = prev.isEmpty ? nil : language.bridge?.context(left:prev)
                func readings(_ hit:Match, _ first:Point, _ last:Point) -> (features:[Double], cue:Double) {
                    let word = hit.text
                    let span = first.distance(last)
                    let dx = (last.x-first.x)/span, dy = (last.y-first.y)/span
                    let sx = a.x-first.x, sy = a.y-first.y
                    let ex = b.x-last.x, ey = b.y-last.y
                    let along = (ex-0.35*sx)*dx + (ey-0.35*sy)*dy
                    let across = (ey-0.35*sy)*dx - (ex-0.35*sx)*dy
                    let early = points[points.count/6], late = points[points.count-1-points.count/6]
                    let phrase = min(4,max(-4,swipeContext.flatMap { language.evidence(word,after:$0) } ?? 0))
                    let pair = min(4,max(-4,bridge.flatMap { language.bridge?.evidence(word,after:$0) } ?? 0))
                    return ([a.distance(first), b.distance(last), early.distance(first), late.distance(last),
                            sx,sy,ex,ey,along,abs(along-0.1),abs(across),length-span,
                            max(a.distance(first),b.distance(last)),phrase,pair,
                            context?[word] ?? 0,chat[word] ?? 0,spoken[word] ?? 0,hit.prior,
                            Self.shorthand.contains(word) ? 1:0,Self.frequentMessages.contains(word) ? 1:0],
                            phrase+pair)
                }
                lazy var original = readings(lead,start,end)
                for i in best.indices.dropFirst().prefix(5) {
                    let alt = best[i]
                    guard alt.score-lead.score < 3.0, alt.text.utf8.count == 2, personal[alt.text] == nil,
                          let (first,last) = endpoints(alt.text),
                          a.distance(first) < 1.05, b.distance(last) < 1.35 else { continue }
                    #if !DUCKING_TRAIN_DIAGONAL
                    guard Self.everydayPairs.contains(alt.text) else { continue }
                    // A direct start is more reliable than the lift. Leave
                    // a wider margin at the first key's shared boundary.
                    if prev.isEmpty, a.distance(first) < 0.40, b.distance(last) < 0.48 {
                        choice = i
                        break
                    }
                    #endif
                    let candidate = readings(alt,first,last)
                    let input = original.features, other = candidate.features
                    var x = [length,deviation,Double(min(60,points.count)),lead.score,alt.score-lead.score,
                             Double(i),prev.isEmpty ? 0:1,start == first ? 1:0,end == last ? 1:0]
                    x += input + other
                    for j in input.indices { x.append(input[j]-other[j]) }
                    #if DUCKING_TRAIN_DIAGONAL
                    print("ends",lead.text,alt.text,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                    #else
                    // A common phrase can resist an adjacent-key error.
                    // Require extra confidence to replace a message shortcut.
                    let advantage = original.cue-candidate.cue
                    let motion = language.diagonal?.score(x) ?? -.infinity
                    #if DUCKING_TRAIN_CUE
                    guard motion.isFinite else { continue }
                    let features = x + [motion,phrasePrefix.count < 2 ? 1.0 : 0.0]
                    print("ends",lead.text,alt.text,features.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                    #endif
                    let threshold = (protect ? 1.6 : 1.0) + 0.20*max(0,advantage-1)
                    var score = useMotion && (max(a.distance(first),b.distance(last)) < 1 || advantage < -2)
                        ? motion-threshold : -Double.infinity
                    if usePairContext, motion.isFinite, let cues = language.pairContext {
                        score = max(score,cues.margin(lead.text,alt.text,previous:prev,opening:phrasePrefix.count < 2,
                            original:input,candidate:other,comparison:x,motion:motion,protected:protect))
                    }
                    if score > margin { margin = score; choice = i }
                    #endif
                }
                #if !DUCKING_TRAIN_DIAGONAL
                if choice > 0 {
                    var chosen = best.remove(at:choice)
                    chosen.score = lead.score-0.15
                    best.insert(chosen,at:0)
                }
                #endif
            }
        }
        // A second reading of the movement can distinguish a clipped turn
        // from a key passed en route. Preserve explicit vocabulary choices.
        #if DUCKING_TRAIN_SEQUENCE
        let checkSequence = true
        #else
        let checkSequence = best.first.map { hit in
            deviation >= 0.8 && hit.score >= 1.2 && (chat[hit.text] ?? 0) < 0.6 &&
            habits?.frequent(hit.text) != true && language?.sequenceChoice != nil
        } ?? false
        #endif
        lazy var sequenceReading = language?.sequence?.read(points)
        lazy var temporalReading = language?.temporal?.read(points)
        if checkSequence, preferCommon, !exact, let lead = best.first, best.count > 1,
           personal[lead.text] == nil, learned.isEmpty,
           !Self.shorthand.contains(lead.text), terms[lead.text] == nil,
           best[1].score-lead.score < 3.5, let language,
           let reading = sequenceReading,
           let original = reading.likelihood(lead.text) {
            let hidden = swipeContext
            func cues(_ hit:Match) -> [Double] {
                let word = hit.text
                let keys = VisitRanker.path(word)
                let prior = hidden.flatMap { language.evidence(word,after:$0) } ?? 0
                return [Double(keys.count),a.distance(keys[0]),b.distance(keys.last!),
                        hit.prior,spoken[word] ?? 0,context?[word] ?? 0,chat[word] ?? 0,
                        min(6,max(-6,prior)),common.contains(word) ? 1:0]
            }
            lazy var first = cues(lead)
            #if !DUCKING_TRAIN_SEQUENCE
            let selector = language.sequenceChoice
            var choice = 0, margin = -1.0
            #endif
            for i in best.indices.dropFirst().prefix(5) {
                let alt = best[i], word = alt.text
                guard alt.score-lead.score < 3.5, personal[word] == nil, terms[word] == nil,
                      !Self.shorthand.contains(word), !Self.deliberateOnly.contains(word),
                      let score = reading.likelihood(word), score > original+0.25 else { continue }
                let other = cues(alt)
                var x = [min(50,score-original),max(-60,original),max(-60,score),
                         length,deviation,Double(min(150,points.count)),lead.score,alt.score-lead.score,
                         Double(i),word.first == lead.text.first ? 1:0, word.last == lead.text.last ? 1:0]
                x += first + other
                for j in first.indices { x.append(other[j]-first[j]) }
                #if DUCKING_TRAIN_SEQUENCE
                print("ctc",lead.text,word,x.map { String(Int(($0*1000).rounded())) }.joined(separator:","),separator:"\t")
                #else
                guard let selector else { break }
                let n = Int(first[0]), m = Int(other[0])
                let familiar = common.contains(lead.text)
                // Avoid promoting obscure short words and preserve cues
                // for two-key gestures, abbreviations and learned phrases.
                guard max(n,m) >= 4, n > 3 || m > 4 || !familiar,
                      m > 4 || common.contains(word),
                      max(other[1],other[2]) < 1.1 else { continue }
                // A relative win between two poor alignments can still be
                // noise. Require independent support for an unfamiliar word.
                guard score >= -Double(m*2+3),
                      score >= -Double(m) || score-original >= Double(m)*0.5 else { continue }
                if !common.contains(word) && (familiar || (context?[lead.text] ?? 0) > 0) {
                    guard length >= 11, points.count >= 6*m, max(other[1],other[2]) < 0.8 else { continue }
                }
                var threshold = 0.55
                if n <= 3 && familiar { threshold += 0.4 }
                if points.count < 6*max(n,m) { threshold += 1.25 }
                if n >= 6 && n > m+1 { threshold += 0.9*Double(n-m) }
                if lead.text.first == word.first && lead.text.last == word.last && score-original < 6 {
                    threshold += 1.15
                }
                let value = selector.score(x)-threshold
                if value > margin { margin = value; choice = i }
                #endif
            }
            #if !DUCKING_TRAIN_SEQUENCE
            if margin > 0, !isSpellingFragment(best[choice].text,of:lead.text) {
                var hit = best.remove(at:choice)
                hit.score = lead.score-0.15
                best.insert(hit,at:0)
            } else if choice >= 3, best[2].score-lead.score > 0.74 {
                // Surface a plausible alternative without replacing a close
                // suggestion or changing the text inserted on lift.
                var hit = best.remove(at:choice)
                hit.score = best[2].score
                best.insert(hit,at:2)
            }
            #endif
        }
        // Estimate how well the motion distinguishes two short readings
        // before applying the local evidence for a repeated phrase.
        func comparison(_ lead:Match, _ other:Match, rank:Int) -> (features:[Double], supported:Bool) {
            let hidden = swipeContext
            func evidence(_ hit:Match) -> [Double] {
                let w = hit.text, keys = Layout.path(w)
                let fit = Self.flexibleFit(trail,keys:keys)
                let shape = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
                let joint = jointFeatures(w,trail:trail,points:points,length:length,fit:fit,prior:hit.prior,
                    pair:context?[w] ?? 0,hint:chat[w] ?? 0,hidden:hidden,shape:shape)
                return [fit,GestureRanker.score(shape),JointRanker.score(joint),Double(keys.count),
                        a.distance(keys[0]),b.distance(keys.last!),joint[41],joint[42],joint[43],
                        hit.prior,spoken[w] ?? 0,joint[36],joint[37],joint[38],
                        Self.shorthand.contains(w) ? 1:0, common.contains(w) ? 1:0]
            }
            let first = evidence(lead), second = evidence(other)
            var x = [length,deviation,straight,Double(points.count),lead.score,other.score-lead.score,
                     Double(rank),lead.text.first == other.text.first ? 1:0,
                     lead.text.last == other.text.last ? 1:0]
            x += first + second
            for j in 0..<9 { x.append(first[j]-second[j]) }
            // Require a better path fit, or a vote from at least one
            // ranker without giving up 0.4 key widths at either end.
            let endpoints = second[4]-first[4] < 0.4 && second[5]-first[5] < 0.4
            let vote = second[1] > first[1] || second[2] > first[2]
            return (x, second[0] < first[0] || (endpoints && vote))
        }
        #if DUCKING_TRAIN_PREFERENCE
        if !exact, let lead = best.first, lead.text.utf8.count <= 7 {
            for i in best.indices.dropFirst().prefix(7) {
                let alt = best[i]
                guard alt.score-lead.score < 3.0, alt.text.utf8.count <= 6,
                      VisitRanker.path(alt.text) != VisitRanker.path(lead.text) else { continue }
                let x = comparison(lead,alt,rank:i).features
                print("prior",lead.text,alt.text,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
            }
        }
        #endif
        // Compare the candidate with the actual decoder winner before
        // personal corrections. Keep nonmatching terms out of the search.
        if preferCommon, let lead = best.first, points.count >= 2, length <= 23,
           personal[lead.text] == nil, learned.isEmpty,
           let cue = Self.initialisms(after:prev,prefix:phrasePrefix) {
            var winner: (word:String,score:Double,promote:Bool)?
            lazy var original = VisitRanker.path(lead.text)
            func shapeEvidence(_ keys:[Point]) -> [Double] {
                let fit = Self.flexibleFit(trail,keys:keys)
                let values = GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
                return values+[GestureRanker.score(values)]
            }
            lazy var incumbent = shapeEvidence(original)
            for word in cue.words where lead.text != word && terms[word] != nil && personal[word] == nil {
                guard let start = word.first, let end = word.last,
                      let first = Layout.centers[start], let last = Layout.centers[end],
                      a.distance(first) <= 1.3, b.distance(last) <= 1.35 else { continue }
                let path = VisitRanker.path(word)
                guard path.count >= 2, original.count >= 2, original != path else { continue }
                let x = shapeEvidence(path) + incumbent + [Double(min(60,points.count)),deviation]
                #if DUCKING_TRAIN_INITIALS
                print("initial",word,lead.text,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let confidence = language?.initials?.score(x) else { continue }
                // A straight two-key stroke may run through another letter
                // on the same row, e.g. P to R also passes O in "poor".
                let direct = path.count == 2 && straight > 0.8 &&
                    max(a.distance(first),b.distance(last)) < 0.44
                let score = direct ? max(2,confidence) : confidence
                guard score > (winner?.score ?? (cue.weak ? 1.0 : -0.8)) else { continue }
                // Do not promote a technical initialism over a short word
                // at a shared edge without a clear lift on the intended key.
                let uncertain = path.count == 2 && original.count == 2 &&
                    start == lead.text.first && b.distance(last) >= 0.5
                let protected = common.contains(word) || habits?.frequent(lead.text) == true
                let threshold = protected || (exact && !direct) ? 3.5 :
                    (Self.shorthand.contains(lead.text) ? 2.5 : 1.55)
                winner = (word,score,!cue.weak && !uncertain && score > threshold)
                #endif
            }
            if let winner {
                let promote = winner.promote
                if promote || !best.prefix(3).contains(where: { $0.text == winner.word }) {
                    best.removeAll { $0.text == winner.word }
                    let gap = best.count > 1 ? min(0.55,(best[1].score-lead.score)/2) : 0.55
                    let hit = (winner.word,lead.score + (promote ? -0.1 : gap),log(12.0))
                    best.insert(hit,at:promote ? 0 : 1)
                }
            }
        }
        // Personal usage only settles close calls. Keep explicit corrections
        // stronger and never promote a word with a distant gesture.
        if let habits, habits.hasHistory, let lead = best.first {
            var choice = 0, margin = 0.0
            if !exact, let model = language?.preference, !phrasePrefix.isEmpty,
               lead.text.utf8.count <= 7, personal[lead.text] == nil,
               !Self.shorthand.contains(lead.text), !habits.frequent(lead.text) {
                for i in best.indices.dropFirst().prefix(7) {
                    let alt = best[i]
                    guard alt.score-lead.score < 3, alt.text.utf8.count <= 6,
                          habits.frequent(alt.text), personal[alt.text] == nil else { continue }
                    let prior = habits.preference(alt.text,over:lead.text,after:phrasePrefix)
                    guard prior > 0, VisitRanker.path(lead.text) != VisitRanker.path(alt.text) else { continue }
                    let evidence = comparison(lead,alt,rank:i)
                    guard evidence.supported else { continue }
                    let confidence = model.score(evidence.features)
                    // Outside the ordinary bonus range, require another
                    // two logit units of evidence to displace the winner.
                    let score = confidence+prior-0.75
                    guard alt.score-lead.score < 0.62 || score > 2 else { continue }
                    if score > margin { choice = i; margin = score }
                }
            }
            for i in best.indices where best[i].score-lead.score < 0.62 {
                guard habits.frequent(best[i].text) else { continue }
                best[i].score -= habits.bonus(best[i].text,after:phrasePrefix)
            }
            // Keep any alternative that already won on ordinary usage.
            if choice > 0, best.min(by:ordered)?.text == lead.text {
                best[choice].score = best[0].score-0.14
            }
            best.sort(by:ordered)
        }
        // Resolve close suffixes before personal feedback. "They" can
        // favor "streamed" over "streamer", but a clean trace wins.
        if !exact, let lead = best.first, lead.text.utf8.count >= 5,
           let term = terms[lead.text], term == lead.text, personal[lead.text] == nil,
           let wanted = Self.inflection(of:lead.text,after:prev),
           let index = best.prefix(3).firstIndex(where:{ $0.text == wanted }),
           best[index].score-lead.score < 0.68, personal[wanted] == nil,
           (habits?.bonus(lead.text,after:phrasePrefix) ?? 0) == 0, recognizes(wanted) {
            best[index].score = lead.score-0.1
            best.sort(by:ordered)
        }
        #if DUCKING_TRAIN_ENDINGS
        if !exact, let lead = best.first, lead.text.utf8.count >= 4, let language {
            let key = lead.text.utf8.prefix(3)
            let same = best.prefix(6).filter { $0.text.utf8.count >= 4 && $0.text.utf8.starts(with:key) }
            if same.count > 1, let reading = language.sequence?.read(points) {
                var info = [String]()
                for hit in same {
                    guard let end = Layout.path(hit.text).last else { continue }
                    let d = b.distance(end)
                    let value = reading.likelihood(hit.text) ?? -100
                    let v = value.isFinite ? value : -100
                    let row = [hit.score,hit.prior,d,v,spoken[hit.text] ?? 0,chat[hit.text] ?? 0]
                    info.append(hit.text+":"+row.map{ String(Int(($0*1000).rounded())) }.joined(separator:","))
                }
                print("detail",info.joined(separator:" "),separator:"\t")
            }
        }
        #else
        // Compare endings only on a close call. Share the sequence
        // reading with the broader spelling check and run before memory.
        if !exact, preferCommon, learned.isEmpty, let lead = best.first,
           lead.text.utf8.count >= 4, best.count > 1, best[1].score-lead.score < 2.5,
           let endings = language?.endings, personal[lead.text] == nil,
           !Self.shorthand.contains(lead.text), habits?.frequent(lead.text) != true,
           (chat[lead.text] ?? 0) < 0.6 {
            let key = lead.text.utf8.prefix(3)
            func details(_ hit:Match,_ form:Int) -> SwipeEnding.Reading? {
                guard let score = sequenceReading?.likelihood(hit.text), score.isFinite,
                      let end = hit.text.last.flatMap({ Layout.centers[$0] }) else { return nil }
                return .init(word:hit.text,score:hit.score,prior:hit.prior,distance:b.distance(end),
                             likelihood:score,frequency:spoken[hit.text] ?? 0,phrase:chat[hit.text] ?? 0,form:form)
            }
            lazy var root = SwipeEnding.split(lead.text)
            lazy var first = root.flatMap { details(lead,$0.form) }
            var index = 0, margin = 0.85
            for i in best.indices.dropFirst().prefix(5) {
                let alt = best[i], word = alt.text
                guard alt.score-lead.score < 2.5, word.utf8.count >= 4, word.utf8.starts(with:key),
                      let base = root, let other = SwipeEnding.split(word),
                      base.stem == other.stem, base.form != other.form,
                      personal[word] == nil, !Self.shorthand.contains(word),
                      !Self.deliberateOnly.contains(word), recognizes(word), spelling(word) == word,
                      spelling(lead.text) == lead.text, let a = first,
                      let b = details(alt,other.form) else { continue }
                let score = endings.score(a,b,after:prev)
                if score > margin { margin = score; index = i }
            }
            if index > 0 {
                var hit = best.remove(at:index)
                hit.score = lead.score-0.1
                best.insert(hit,at:0)
            }
        }
        #endif
        // Reconsider rounded turns only when a word has enough samples
        // to distinguish nearby keys. Leave aliases and learned choices alone.
        #if DUCKING_TRAIN_TURNS
        let useTurns = true
        let minimumSamples = 14
        #else
        let useTurns = language?.turnChoice != nil
        let minimumSamples = 5*max(4,best.first?.text.utf8.count ?? 0)
        #endif
        if useTurns, preferCommon, !exact, learned.isEmpty, let lead = best.first,
           best.count > 1, best[1].score-lead.score < 3.5, length > 3,
           deviation >= 0.75, points.count >= minimumSamples, lead.text.utf8.count >= 3,
           personal[lead.text] == nil, habits?.frequent(lead.text) != true,
           !Self.shorthand.contains(lead.text), terms[lead.text] == nil,
           (chat[lead.text] ?? 0) < 0.6 || (lead.text.utf8.count <= 4 && length >= 6),
           let reading = temporalReading,
           let primary = reading.likelihood(lead.text), primary.isFinite {
            let phrase = (chat[lead.text] ?? 0) >= 0.6
            lazy var baseline = sequenceReading?.likelihood(lead.text)
            #if !DUCKING_TRAIN_TURNS
            var choice = 0, margin = 0.0
            #endif
            for i in best.indices.dropFirst().prefix(6) {
                let alt = best[i], word = alt.text
                let m = word.utf8.count
                #if DUCKING_TRAIN_TURNS
                if phrase { break }
                #else
                let n = lead.text.utf8.count
                guard points.count >= 5*max(n,m),
                      (phrase && m >= n+2) || !word.hasPrefix(lead.text),
                      !lead.text.hasPrefix(word) else { continue }
                #endif
                guard alt.score-lead.score < 3.5, m >= 4,
                      personal[word] == nil, terms[word] == nil, !Self.shorthand.contains(word),
                      !Self.deliberateOnly.contains(word), !isSpellingFragment(word,of:lead.text),
                      let score = reading.likelihood(word), score.isFinite,
                      score > primary + 0.5, score > -2.5*Double(m),
                      let old = baseline, old.isFinite,
                      let other = sequenceReading?.likelihood(word), other.isFinite else { continue }
                #if !DUCKING_TRAIN_TURNS
                // With a strong phrase cue, a short word like “the” can
                // hide the extra turn in “these”. Require both sequence
                // models to agree on a familiar, longer alternative.
                if phrase {
                    guard i <= 3, m > n, m >= 5, common.contains(word),
                          score-primary > 6, score > -Double(m), other > old,
                          let first = word.first.flatMap({ Layout.centers[$0] }),
                          let last = word.last.flatMap({ Layout.centers[$0] }),
                          max(a.distance(first),b.distance(last)) < 1 else { continue }
                    let value = score-primary
                    if value > margin { margin = value; choice = i }
                    continue
                }
                guard other-old >= -3, max(score-primary,other-old) >= 2,
                      n > 3 || (m >= 5 && score-primary >= 3) else { continue }
                #endif
                var row = comparison(lead,alt,rank:i).features
                row += [max(-60,primary),score,min(50,score-primary),
                        max(-60,old),max(-60,other),min(50,max(-50,other-old))]
                #if DUCKING_TRAIN_TURNS
                print("turn",lead.text,word,row.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let selector = language?.turnChoice else { break }
                // The shared comparison has nine gesture features followed
                // by two 16-value readings in winner, alternative order.
                let first = 9, second = first+16
                let endError = max(row[second+4],row[second+5])
                guard endError < 1.12 else { continue }
                if !common.contains(word) {
                    guard m >= 5, !common.contains(lead.text) ||
                        (m >= 6 && length >= 11 && endError <= 0.85) else { continue }
                }
                // Avoid throwing away a clear long path on weak alignment.
                if row[second] > row[first]+0.3 && (abs(n-m)>2 || row[first]<1.3) { continue }
                var threshold = 0.6
                if points.count < 6*max(n,m) { threshold += 1.25 }
                if lead.score < 1.2 { threshold += 0.5 }
                if (spoken[lead.text] ?? 0) > 2, spoken[word] == nil, alt.prior < lead.prior-2 {
                    threshold += 1.5
                }
                let value = selector.score(row)-threshold
                if value > margin { margin = value; choice = i }
                #endif
            }
            #if !DUCKING_TRAIN_TURNS
            if choice > 0 {
                var hit = best.remove(at:choice)
                hit.score = lead.score-0.1
                best.insert(hit,at:0)
            }
            #endif
        }
        // A stop near an interior key can distinguish short, nearly
        // collinear words even when the start and lift are ambiguous.
        #if DUCKING_TRAIN_BRIEF
        let checkBrief = true
        #else
        let checkBrief = language?.brief != nil
        #endif
        if checkBrief, preferCommon, !exact, learned.isEmpty, best.count > 1,
           let lead = best.first, (2...4).contains(lead.text.utf8.count),
           points.count >= 6, length < 18, best[1].score-lead.score <= 2,
           !Self.shorthand.contains(lead.text), personal[lead.text] == nil,
           terms[lead.text] == nil, spelling(lead.text) == lead.text,
           VisitRanker.path(lead.text).count >= 2,
           habits?.frequent(lead.text) != true, let language {
            let primary = VisitRanker.path(lead.text)
            lazy var middle = language.bridge?.context(left:prev)
            func reading(_ hit:Match) -> [Double] {
                let word = hit.text, keys = VisitRanker.path(word)
                let first = keys[0], last = keys[keys.count-1]
                let prior = middle.flatMap { language.bridge?.evidence(word,after:$0) } ?? 0
                let local = sequenceReading?.likelihood(word) ?? -45
                let joint = temporalReading?.likelihood(word) ?? -45
                var values = [Double(keys.count), min(6,max(-6,prior)), max(-45,local), max(-45,joint),
                              a.x-first.x,a.y-first.y,b.x-last.x,b.y-last.y]
                // Earliest and latest frames can include a landing or a slip.
                // Compare each key with the rest of the stroke as well.
                var worst = 0.0, linger = 0.0, mass = 0.0
                for (j,key) in keys.enumerated() {
                    var near = 10.0, dwell = 0.0
                    for p in points {
                        let d = key.distance(p)
                        near = min(near,d)
                        dwell += max(0,1-d/0.8)
                    }
                    dwell /= Double(points.count)
                    worst = max(worst,near)
                    if j == 0 || j+1 == keys.count {
                        values += [near,dwell]
                    } else {
                        linger = max(linger,dwell)
                        mass += dwell
                    }
                }
                return values + [worst,linger,mass]
            }
            lazy var first = reading(lead)
            #if !DUCKING_TRAIN_BRIEF
            // The subject-aware are/ate decision above uses explicit
            // grammar. Keep it through this pass and allow feedback below.
            let keepTense = !prev.isEmpty && (lead.text == "are" || lead.text == "ate")
            var choice = 0, margin = 0.75
            #endif
            for i in best.indices.dropFirst().prefix(4) {
                let alt = best[i], word = alt.text
                guard (2...4).contains(word.utf8.count),
                      max(word.utf8.count,lead.text.utf8.count) >= 3,
                      alt.score-lead.score <= 2, personal[word] == nil,
                      common.contains(word), !Self.shorthand.contains(word),
                      !Self.deliberateOnly.contains(word), spelling(word) == word,
                      terms[word] == nil else { continue }
                let keys = VisitRanker.path(word)
                guard keys.count >= 2, keys != primary, a.distance(keys[0]) < 1.1,
                      b.distance(keys[keys.count-1]) < 1.1 else { continue }
                let other = reading(alt)
                guard min(other[2]-first[2],other[3]-first[3]) > -10 else { continue }
                var x = comparison(lead,alt,rank:i).features
                x += first + other
                for j in first.indices { x.append(other[j]-first[j]) }
                #if DUCKING_TRAIN_BRIEF
                print("brief",lead.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let selector = language.brief else { break }
                if keepTense { break }
                // Never introduce a sensitive word on an uncertain path.
                // Deliberate spellings and personal vocabulary still work.
                if ["ass","sex","fuck","shit","dick","cock","cunt","porn","slut"].contains(word) { continue }
                var value = selector.score(x)
                // Subject agreement breaks a tie even if the lift drifts
                // toward S. A singular subject can take either tense.
                if lead.text == "has", word == "had" {
                    let subject = ["both","all"].contains(prev) ? phrasePrefix.dropLast().last : prev
                    if let subject, ["we","you","they","i"].contains(subject) {
                        value = max(value,1)
                    }
                }
                // A request followed by a stroke reaching D is more likely
                // to be a verb than the conjunction on the shorter path.
                if lead.text == "as", word == "add", other[10] < 0.72,
                   prev == "please" || (prev == "you" && ["can","could","would","will"].contains(phrasePrefix.dropLast().last ?? "")) {
                    value = max(value,1)
                }
                if value > margin { margin = value; choice = i }
                #endif
            }
            #if !DUCKING_TRAIN_BRIEF
            if choice > 0 {
                var hit = best.remove(at:choice)
                hit.score = lead.score-0.1
                best.insert(hit,at:0)
            }
            #endif
        }
        lazy var keyMasks = temporalReading?.alignmentMasks()
        var recovered = false
        // The geometric shortlist can miss the entire word when a user
        // cuts several corners or slips on the first or last letter.
        #if DUCKING_TRAIN_SEARCH
        let useSearch = true
        #else
        let useSearch = language?.search != nil && best.first.map {
            $0.score >= 1.3 && (chat[$0.text] ?? 0) < 0.6
        } == true
        #endif
        if useSearch, preferCommon, learned.isEmpty, !exact, best.count >= 3,
           let lead = best.first, let language, points.count >= 11, length > 4.2,
           deviation > 0.82, personal[lead.text] == nil, terms[lead.text] == nil,
           !Self.shorthand.contains(lead.text), habits?.frequent(lead.text) != true,
           let reading = temporalReading, let current = reading.likelihood(lead.text),
           current < -1.5, let masks = keyMasks {
            let top = best.prefix(3)
            var hypotheses = [(hit:Match,score:Double,raw:Double)]()
            var examined = 0
            search: for (bucket,_) in nearby {
                let start = bucket/26, end = bucket%26
                guard masks.start & (1 << start) != 0, masks.end & (1 << end) != 0 else { continue }
                for stroke in strokes[bucket] {
                    let word = stroke.text, count = word.utf8.count
                    guard (4...16).contains(count), count >= 6 || stroke.bonus != .none,
                          masks.accepts(word), !top.contains(where:{ $0.text == word }),
                          !Self.shorthand.contains(word), personal[word] == nil, terms[word] == nil,
                          !Self.deliberateOnly.contains(word), !isSpellingFragment(word,of:lead.text),
                          count >= 6 || common.contains(word) else { continue }
                    examined += 1
                    if examined > 72 { break search }
                    guard let raw = reading.likelihood(word), raw > current+0.5, raw > -Double(2*count+3) else { continue }
                    let score = raw + 0.28*stroke.prior + (common.contains(word) ? 0.75:0)
                    let hit:Match = (word,lead.score,stroke.prior)
                    if let i = hypotheses.firstIndex(where:{ $0.score < score }) {
                        hypotheses.insert((hit,score,raw),at:i)
                        if hypotheses.count > 3 { hypotheses.removeLast() }
                    } else if hypotheses.count < 3 {
                        hypotheses.append((hit,score,raw))
                    }
                }
            }
            if !hypotheses.isEmpty, let local = sequenceReading,
               let baseline = local.likelihood(lead.text) {
                let third = best[2]
                let original = max(-80,current), old = max(-80,baseline)
                #if !DUCKING_TRAIN_SEARCH
                var choice:Match?, margin = -1.45, preserve = false
                #endif
                for (index,item) in hypotheses.enumerated() {
                    let alt = item.hit, word = alt.text
                    guard let other = local.likelihood(word), other >= baseline-8 else { continue }
                    let prior = max(-80,other)
                    let rank = best.firstIndex(where:{ $0.text == word })
                    let gap = rank.map { min(6,best[$0].score-lead.score) } ?? 6
                    var x = comparison(lead,(word,lead.score+gap,alt.prior),rank:rank ?? 18).features
                    x += [original,item.raw,item.raw-original,old,prior,prior-old,Double(index),
                          item.score-hypotheses[0].score,Double(hypotheses.count),
                          min(6,third.score-lead.score),common.contains(third.text) ? 1:0,
                          max(-80,reading.likelihood(third.text) ?? -80),
                          max(-80,local.likelihood(third.text) ?? -80),
                          Double(lead.text.utf8.count),Double(word.utf8.count),
                          min(8,Double(points.count)/Double(word.utf8.count))]
                    #if DUCKING_TRAIN_SEARCH
                    print("search",lead.text,third.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                    #else
                    guard let selector = language.search,
                          !["fuck","shit","dick","cock","cunt","porn","slut"].contains(word) else { continue }
                    // Sparse motion and a much worse geometric fit can give
                    // false confidence to a common word with fewer turns.
                    let rate = Double(points.count)/max(x[63],x[64])
                    var value = selector.score(x) - 1.8*min(1,max(0,(8-rate)/3))
                    if common.contains(lead.text) || lead.prior > 2 { value -= 0.75 }
                    if !common.contains(word) && alt.prior < 0 { value -= 1 }
                    if other < baseline { value -= 0.9 }
                    if x[9] < 1.85 && x[25] > x[9]+0.30 { value -= 3.75 }
                    // For a short common word, keep the original when
                    // the thumb landed much closer to its endpoint. Sparse
                    // traces sharing both endpoints can also lose a turn.
                    if common.contains(lead.text), x[63] <= 5, x[64] <= 5,
                       max(x[29]-x[13],x[30]-x[14]) > 0.55 ||
                       (rate < 7 && x[7] == 1 && x[8] == 1 && x[25] > x[9]) {
                        value = min(value,0)
                    }
                    guard value > margin else { continue }
                    choice = alt
                    margin = value
                    #if !DUCKING_TRAIN_ANCHORS
                    // Decide after ranking. Rejecting the strongest match
                    // should not promote the next, even less likely word.
                    preserve = false
                    // Keep a longer reading when a replacement loses an
                    // endpoint or contradicts both ends of a sparse trace.
                    if x[12] >= 6, x[25] >= x[9] {
                        let lostEnd = max(x[29],x[30]) > 1.2 &&
                            max(x[29]-x[13],x[30]-x[14]) > 0.6 && x[52] < 3
                        let changedBoth = x[7]+x[8] == 0 && x[28] <= x[12] &&
                            rate < 10 && (x[25]-x[9] > 1 || (alt.prior < 0 && x[26]-x[10] > 2))
                        preserve = lostEnd || changedBoth
                    }
                    #endif
                    #endif
                }
                #if !DUCKING_TRAIN_SEARCH
                if var hit = choice {
                    // A weaker reading can occupy the last slot. Keep a
                    // close third option and any personally learned word.
                    let promote = margin > 0.45 && !preserve
                    if personal[third.text] == nil, habits?.frequent(third.text) != true,
                       !Self.shorthand.contains(third.text), promote || third.score-lead.score > 0.74 {
                        if let i = best.firstIndex(where:{ $0.text == hit.text }) { best.remove(at:i) }
                        recovered = promote
                        hit.score = promote ? lead.score-0.12 : third.score
                        best.insert(hit,at:promote ? 0:2)
                    }
                }
                #endif
            }
        }
        #if DUCKING_TRAIN_ANCHORS
        let useAnchors = true
        #else
        let useAnchors = language?.anchors != nil && !recovered && best.first.map {
            $0.score >= 1.6 && (chat[$0.text] ?? 0) < 0.6
        } == true
        #endif
        if useAnchors, preferCommon, learned.isEmpty, !exact, best.count >= 3,
           let lead = best.first, let language, points.count >= 12, length > 6,
           deviation > 1.1, lead.score > 1.15, personal[lead.text] == nil, terms[lead.text] == nil,
           !Self.shorthand.contains(lead.text), habits?.frequent(lead.text) != true,
           let reading = temporalReading, let current = reading.likelihood(lead.text),
           current < -0.75, let local = sequenceReading, let base = local.likelihood(lead.text) {
            var picks = [(hit:Match,position:Int,rank:Int,score:Double)]()
            let first = VisitRanker.path(lead.text)
            for i in best.indices.dropFirst().prefix(5) {
                let hit = best[i], word = hit.text
                guard word.utf8.count >= 4, max(word.utf8.count,lead.text.utf8.count) >= 6,
                      personal[word] == nil, terms[word] == nil, !Self.shorthand.contains(word),
                      !Self.deliberateOnly.contains(word), VisitRanker.path(word) != first,
                      let score = reading.likelihood(word), score > current-4 || (recovered && i == 1) else { continue }
                picks.append((hit,i,-1,score))
            }
            if length >= 8, lead.score > 1.7, current < -3, let index = detailIndex, let masks = keyMasks {
                var hits = [(word:String,rank:Int,score:Double)]()
                index.aligned(nearby,masks:masks,length:length) { word,rank in
                    guard personal[word] == nil, terms[word] == nil, !Self.deliberateOnly.contains(word),
                          !best.prefix(6).contains(where:{ $0.text == word }),
                          let score = reading.likelihood(word), score > current+0.5,
                          score > -Double(2*word.utf8.count+3) else { return }
                    let i = hits.firstIndex(where:{ $0.score < score }) ?? hits.count
                    if i < 2 {
                        hits.insert((word,rank,score),at:i)
                        if hits.count > 2 { hits.removeLast() }
                    }
                }
                for item in hits { picks.append(((item.word,lead.score+5,-3),18,item.rank,item.score)) }
            }
            lazy var motion = points.count <= 64 ? points : (0..<64).map { points[$0*(points.count-1)/63] }
            lazy var anchors = Self.landmarks(lead.text,path:motion)
            #if !DUCKING_TRAIN_ANCHORS
            var selection:Match?, strongest = -1.6, offerOnly = false
            #endif
            for item in picks {
                let hit = item.hit, word = hit.text
                guard let other = local.likelihood(word), other > base-8 || (recovered && item.position == 1) else { continue }
                #if !DUCKING_TRAIN_ANCHORS
                if item.score < current || (lead.text.utf8.count <= 4 && common.contains(lead.text) && length < 10) { continue }
                #endif
                var x = comparison(lead,hit,rank:item.position).features
                x += [max(-80,current),max(-80,item.score),max(-80,item.score)-max(-80,current),
                      max(-80,base),max(-80,other),max(-80,other)-max(-80,base),
                      recovered ? 1:0,Double(item.rank),Double(picks.count)]
                let second = Self.landmarks(word,path:motion)
                x += anchors + second
                for j in anchors.indices { x.append(second[j]-anchors[j]) }
                #if DUCKING_TRAIN_ANCHORS
                print("anchor",lead.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let selector = language.anchors else { break }
                let extended = item.rank >= 0
                if x[25] > x[9] && x[12] > x[28] { continue }
                let density = Double(points.count)/max(x[12],x[28])
                let sparse = min(1,max(0,(8-density)/3))
                var penalty = 1.5 + 1.35*sparse
                if extended {
                    penalty = 1.4 + 1.15*sparse
                    if common.contains(lead.text) || lead.prior > 2 { penalty += 0.9 }
                    if x[28] < 7 { penalty += 0.65 }
                    if x[25] > x[9]+0.8 { penalty += 0.8 }
                    if x[25] > 3 { penalty += 0.8 }
                    // Word lists include typos and spelling variants.
                    // A one-letter difference alone is too easy to invent.
                    if abs(word.utf8.count-lead.text.utf8.count) < 2,
                       Self.distance(Array(word),Array(lead.text)) <= 1 { continue }
                }
                if common.contains(lead.text) && !common.contains(word) && x[28] <= x[12] { penalty += 0.6 }
                let value = selector.score(x)-penalty
                if value > strongest && (value > 0 || item.position >= 3) {
                    selection = hit
                    strongest = value
                    // A shorter specialist spelling may miss a turn.
                    // Check the winner only. Withholding it must never
                    // promote a weaker alternative by elimination.
                    // A distant lift or a strong phrase cue also favors
                    // keeping an established word ahead of a rare name.
                    let missedLift = x[30] > 1.1 && x[30]-x[14] > 0.65 && x[28] <= x[12]
                    offerOnly = extended && ((x[28] < x[12] && x[64] > x[59]+0.08) ||
                        (known.contains(lead.text) && (missedLift ||
                        (x[24] > 0 && x[28] <= x[12]+1 && x[30]+0.25 >= x[14] &&
                         language.classLift(lead.text,after:prev) > 1.5))))
                }
                #endif
            }
            #if !DUCKING_TRAIN_ANCHORS
            if var choice = selection {
                let promote = strongest > 0 && !offerOnly
                let third = best[2]
                let alreadyShown = best.prefix(3).contains { $0.text == choice.text }
                if alreadyShown || (personal[third.text] == nil && !Self.shorthand.contains(third.text)
                    && habits?.frequent(third.text) != true && (promote || third.score-lead.score > 0.74)) {
                    best.removeAll { $0.text == choice.text }
                    choice.score = promote ? lead.score-0.12 : third.score
                    best.insert(choice,at:promote ? 0:2)
                }
            }
            #endif
        }
        // A short ambiguous stroke can put a grammatically unlikely
        // word ahead of the right one. Revisit only visible alternatives.
        #if DUCKING_TRAIN_FLUENCY
        let checkPhrase = true
        #else
        let checkPhrase = language?.fluency != nil && best.first.map {
            $0.text.utf8.count <= 7 && (terms[$0.text] == nil || Self.shorthand.contains($0.text))
        } == true && !Self.openDeterminers.contains(prev)
        #endif
        if checkPhrase, preferCommon, !exact, !prev.isEmpty, learned.isEmpty, best.count >= 2,
           let lead = best.first, personal[lead.text] == nil, habits?.frequent(lead.text) != true,
           (chat[lead.text] ?? 0) < 0.6, let language {
            lazy var left = language.bridge?.context(left:prev)
            func signals(_ hit:Match) -> [Double] {
                let w = hit.text
                let phrase = swipeContext.flatMap { language.evidence(w,after:$0) } ?? 0
                let pair = left.flatMap { language.bridge?.evidence(w,after:$0) } ?? 0
                let frequency = recognized[w].map { log(60000 / (Double($0)+1)) } ?? 0
                return [min(6,max(-6,phrase)),min(6,max(-6,pair)),frequency,
                        context?[w] ?? 0,chat[w] ?? 0,known.contains(w) ? 1:0,terms[w] != nil ? 1:0,
                        max(-40,sequenceReading?.likelihood(w) ?? -40),
                        max(-40,temporalReading?.likelihood(w) ?? -40)]
            }
            lazy var first = signals(lead)
            #if !DUCKING_TRAIN_FLUENCY
            let shortcut = Self.shorthand.contains(lead.text)
            lazy var original = language.classLift(lead.text,after:prev)
            var winner = 0, margin = 0.0
            #endif
            for i in best.indices.dropFirst().prefix(2) {
                let alt = best[i], word = alt.text
                guard personal[word] == nil, alt.score-lead.score < 2.5, common.contains(word) || known.contains(word),
                      !Self.deliberateOnly.contains(word), !Self.shorthand.contains(word),
                      VisitRanker.path(lead.text) != VisitRanker.path(word) else { continue }
                #if !DUCKING_TRAIN_FLUENCY
                guard common.contains(word), word.utf8.count <= 7, let model = language.fluency else { continue }
                let cue = language.classLift(word,after:prev), lift = cue-original
                guard shortcut ? (cue >= 0.85 && lift >= 0.85)
                    : (cue >= -0.1 && original <= 0.45 && lift >= -0.1 && (cue != 0 || original != 0))
                else { continue }
                #endif
                var x = comparison(lead,alt,rank:i).features
                #if !DUCKING_TRAIN_FLUENCY
                guard max(x[12],x[28]) <= 6, abs(x[12]-x[28]) <= 2 else { continue }
                #endif
                let second = signals(alt)
                x += first + second
                for j in first.indices { x.append(second[j]-first[j]) }
                #if DUCKING_TRAIN_FLUENCY
                print("fluent",lead.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                x += [original,cue,lift]
                let value = model.margin(x,cue:cue,lift:lift,shortcut:shortcut)
                if value > margin { winner = i; margin = value }
                #endif
            }
            #if !DUCKING_TRAIN_FLUENCY
            if winner != 0 {
                var hit = best.remove(at:winner)
                hit.score = lead.score-0.12
                best.insert(hit,at:0)
            }
            #endif
        }
        // Endpoint pruning can drop a very common short word completely.
        // Compare at most two paths outside the three visible readings,
        // including words with a start or lift in the neighboring column.
        #if DUCKING_TRAIN_DRIFT
        let checkDrift = true
        #else
        let checkDrift = language?.drift != nil
        #endif
        if checkDrift, preferCommon, !exact, learned.isEmpty, best.count >= 3, let language,
           let lead = best.first, (2...4).contains(lead.text.utf8.count),
           points.count >= 5, length <= 15, !recovered, habits?.needsCandidates != true,
           best.prefix(3).allSatisfy({ personal[$0.text] == nil && habits?.frequent($0.text) != true }),
           !Self.shorthand.contains(lead.text), terms[lead.text] == nil {
            let third = best[2]
            var candidates = [(hit:Match,cost:Double)]()
            for item in shortPaths {
                let word = item.word
                guard a.distance(item.path[0]) <= 1.85, b.distance(item.path[23]) <= 1.85,
                      !best.prefix(3).contains(where:{ $0.text == word }), personal[word] == nil else { continue }
                var error = 0.0
                for j in stride(from:1,to:24,by:3) { error += trail[j].distance(item.path[j]) }
                guard error <= 8.8 else { continue }
                let cost = error - 0.25*(spoken[word] ?? 0) - min(1,chat[word] ?? 0)
                if candidates.count == 2 && cost >= candidates[1].cost { continue }
                let hit:Match = (word,lead.score+5,item.prior)
                if let first = candidates.first, first.cost > cost { candidates.insert((hit,cost),at:0) }
                else if candidates.count < 2 { candidates.append((hit,cost)) }
                else { candidates[1] = (hit,cost) }
                if candidates.count > 2 { candidates.removeLast() }
            }
            func signals(_ word:String) -> [Double] {
                let local = max(-36,sequenceReading?.likelihood(word) ?? -36)
                let temporal = max(-36,temporalReading?.likelihood(word) ?? -36)
                let prior = swipeContext.flatMap { language.evidence(word,after:$0) } ?? 0
                return [local,temporal,language.classLift(word,after:prev),min(6,max(-6,prior)),
                        spoken[word] ?? 0,chat[word] ?? 0,context?[word] ?? 0]
            }
            lazy var original = signals(lead.text)
            lazy var displaced = signals(third.text)
            #if !DUCKING_TRAIN_DRIFT
            var choice:Match?, margin = -Double.infinity, promote = false
            #endif
            for item in candidates {
                let word = item.hit.text
                let rank = best.firstIndex { $0.text == word }
                let hit = rank.map { best[$0] } ?? item.hit
                var x = comparison(lead,hit,rank:rank ?? 18).features
                let alternative = signals(word)
                x += original + alternative + displaced
                x += zip(alternative,original).map(-)
                x += [item.cost,third.score-lead.score,common.contains(third.text) ? 1:0,prev.isEmpty ? 1:0]
                #if DUCKING_TRAIN_DRIFT
                print("drift",lead.text,third.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let model = language.drift else { break }
                let score = model.score(x)
                guard score > margin else { continue }
                margin = score
                choice = nil
                // Do not fall through to a weaker reading if the winner
                // would displace a protected spelling or a familiar phrase.
                let local = 0, temporal = 1, association = 2, languageScore = 3
                let conversation = 5, pair = 6
                func motionAdvantage(over other:[Double]) -> Double {
                    max(alternative[local]-other[local],alternative[temporal]-other[temporal])
                }
                let motion = motionAdvantage(over:original)
                let grammar = alternative[association], phrase = alternative[languageScore]
                guard score > -1.85, !Self.shorthand.contains(third.text),
                      terms[third.text] == nil, lead.text != "hi", third.text != "hi",
                      displaced[conversation] <= 0.55, displaced[pair] < 3, displaced[association] < 1.85,
                      motionAdvantage(over:displaced) >= -3,
                      original[conversation] <= 0.55, grammar >= -2 || phrase >= 0,
                      original[pair] <= 3 || alternative[pair] >= original[pair] || motion >= 2 else { continue }
                choice = hit
                // To change what gets inserted, require stronger agreement
                // from the path models and the words before this gesture.
                let fitPenalty = x[25]-x[9] // challenger minus current path error
                let support = motion >= 0 || (fitPenalty <= 0.15 && motion > -0.55)
                    || (phrase > 4 && motion > -0.9)
                let contextual = grammar >= 0 && (grammar-original[association] > 0.45 ||
                    phrase-original[languageScore] > 1 || alternative[conversation] > 0.7)
                // When either phrase works ("my friend had/has"), keep
                // the closer shape unless the sequence or phrase is clear.
                let ambiguous = original[association] > 0.5 && fitPenalty > 0.4 &&
                    motion <= 1.65 && alternative[pair] <= 3
                promote = score > (prev.isEmpty ? 1.8 : 1.15) && support && !ambiguous &&
                    (contextual || motion > 1.8) && grammar >= -1.3
                #endif
            }
            #if !DUCKING_TRAIN_DRIFT
            if var hit = choice {
                best.removeAll { $0.text == hit.text }
                hit.score = promote ? lead.score-0.16 : max(third.score,lead.score+0.75)
                best.insert(hit,at:promote ? 0:2)
            }
            #endif
        }
        // Both words must already be on the bar. Personal corrections
        // and habitual spellings take precedence over the comparison.
        #if DUCKING_TRAIN_NEIGHBORS
        let checkNeighbors = true
        #else
        let checkNeighbors = language?.neighbors != nil
        #endif
        if checkNeighbors, preferCommon, !exact, points.count >= 5, learned.isEmpty,
           let lead = best.first, let pair = NeighborSwipe(lead.text), let language,
           let i = best.prefix(3).firstIndex(where:{ $0.text == pair.other }),
           personal[lead.text] == nil, personal[pair.other] == nil,
           habits?.frequent(lead.text) != true, habits?.frequent(pair.other) != true {
            let x = pair.features(points,length:length,deviation:deviation)
            #if DUCKING_TRAIN_NEIGHBORS
            print("neighbors",lead.text,pair.other,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
            #else
            func cues(_ word:String) -> NeighborSwipe.Cues {
                let phrase = swipeContext.flatMap { language.evidence(word,after:$0) } ?? 0
                return .init(phrase:min(6,max(-6,phrase)),association:language.classLift(word,after:prev),
                             chat:chat[word] ?? 0)
            }
            if let decision = language.neighbors,
               pair.replace(x,using:decision,previous:prev,before:phrasePrefix.dropLast().last,
                            lead:cues(lead.text),alternative:cues(pair.other),gap:best[i].score-lead.score) {
                var hit = best.remove(at:i)
                hit.score = lead.score-0.1
                best.insert(hit,at:0)
            }
            #endif
        }
        // An apostrophe requires no extra turn. If the preceding word
        // selects one spelling, retain the other as the first alternative.
        // Only these two spellings compete here, never a shorter path.
        if preferCommon, !prev.isEmpty, let lead = best.first,
           let form = language?.apostrophe(after:prev,for:lead.text,before:phrasePrefix.dropLast().last), form != lead.text,
           known.contains(form), personal[lead.text] == nil, personal[form] == nil,
           habits?.frequent(lead.text) != true, match(lead.text) == nil {
            best.removeAll { $0.text == form }
            best.insert((form,lead.score-0.12,lead.prior),at:0)
        }
        // The endpoint buckets can miss a common word when a thumb
        // carries past a key. Recheck up to two short shapes, including
        // readings outside the three displayed candidates.
        #if DUCKING_TRAIN_COMMON
        func checkCommon(_ word:String) -> Bool { true }
        #else
        func checkCommon(_ word:String) -> Bool {
            guard language?.shortChoice != nil else { return false }
            if word == "if", ["cool","fine","okay","ok","alright","great","nice","works","good"].contains(prev) {
                return false
            }
            guard word.utf8.count <= 5, (chat[word] ?? 0) <= 0.2, (context?[word] ?? 0) <= 4,
                  word != "idc", word != "ik",
                  !(word == "if" && Self.conditionalCues.contains(prev)),
                  !prev.isEmpty || (word.utf8.count >= 3 && (spoken[word] ?? 0) < 2),
                  (language?.classLift(word,after:prev) ?? 0) <= 0.5 else { return false }
            return (swipeContext.flatMap { language?.evidence(word,after:$0) } ?? 0) <= 1.45
        }
        #endif
        if preferCommon, !exact, !recovered, learned.isEmpty, best.count >= 3,
           points.count >= 5, length < 16, let language, let lead = best.first,
           (2...5).contains(lead.text.utf8.count), personal[lead.text] == nil,
           !Self.frequentMessages.contains(lead.text),
           !Self.deliberateOnly.contains(lead.text), habits?.frequent(lead.text) != true,
           (chat[lead.text] ?? 0) < 0.6,
           (terms[lead.text] == nil || Self.shorthand.contains(lead.text)), checkCommon(lead.text) {
            var choices = [(word:String, cost:Double, path:[Point])]()
            lazy var originalPath = VisitRanker.path(lead.text)
            for item in shortPaths {
                let word = item.word
                guard word.utf8.count <= 3, word != lead.text, word != "hi",
                      a.distance(item.path[0]) <= 1.85, b.distance(item.path[23]) <= 1.85,
                      personal[word] == nil else { continue }
                var cost = 0.0
                for j in stride(from:0,to:24,by:3) { cost += trail[j].distance(item.path[j]) }
                guard cost < 9 else { continue }
                cost -= 0.28*(spoken[word] ?? 0)
                if choices.count == 2 && cost >= choices[1].cost { continue }
                if VisitRanker.path(word) == originalPath { continue }
                if let first = choices.first, cost < first.cost { choices.insert((word,cost,item.path),at:0) }
                else if choices.count < 2 { choices.append((word,cost,item.path)) }
                else { choices[1] = (word,cost,item.path) }
                if choices.count > 2 { choices.removeLast() }
            }
            // A consistent offset across the stroke is different from
            // missing a turn. Measure the shape after removing that offset.
            func evidence(_ word:String, path:[Point]) -> [Double] {
                let keys = Layout.path(word)
                var dx = 0.0, dy = 0.0, squared = 0.0
                for i in 0..<24 {
                    let x = trail[i].x-path[i].x, y = trail[i].y-path[i].y
                    dx += x
                    dy += y
                    squared += x*x+y*y
                }
                dx /= 24
                dy /= 24
                let shift = dx*dx+dy*dy
                let variance = max(0,squared/24-shift)
                let fit = Self.flexibleFit(trail,keys:keys)
                let phrase = swipeContext.flatMap { language.evidence(word,after:$0) } ?? 0
                let x = a.x-path[0].x, y = a.y-path[0].y
                let u = b.x-path[23].x, v = b.y-path[23].y
                return [Double(keys.count),fit,shift.squareRoot(),variance.squareRoot(),
                        hypot(x,y),hypot(u,v),hypot(u-x,v-y),
                        max(-36,sequenceReading?.likelihood(word) ?? -36),
                        max(-36,temporalReading?.likelihood(word) ?? -36),
                        min(6,max(-6,phrase)),language.classLift(word,after:prev),
                        context?[word] ?? 0,chat[word] ?? 0,spoken[word] ?? 0,
                        language.candidates[word] ?? -12]
            }
            lazy var original = evidence(lead.text,path:Self.sample(Layout.path(lead.text)))
            #if !DUCKING_TRAIN_COMMON
            var winner:Match?, margin = -1.35, promote = false
            #endif
            for item in choices {
                let word = item.word
                let rank = best.firstIndex { $0.text == word }
                let gap = rank.map { min(4,best[$0].score-lead.score) } ?? 4
                let alternate = evidence(word,path:item.path)
                var x = [length,deviation,Double(points.count),lead.score,gap,Double(rank ?? 18),
                         item.cost,Self.shorthand.contains(lead.text) ? 1:0,prev.isEmpty ? 1:0,
                         lead.text.first == word.first ? 1:0,lead.text.last == word.last ? 1:0]
                x += original + alternate
                x += zip(alternate,original).map(-)
                #if DUCKING_TRAIN_COMMON
                print("compare",lead.text,word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","),separator:"\t")
                #else
                guard let model = language.shortChoice else { break }
                let score = model.score(x)
                guard score > margin else { continue }
                margin = score
                winner = nil
                // Require a real phrase advantage between common words.
                // An implausible reading such as a stray acronym can also
                // lose to agreement between the path and frequency models.
                let fit = 1, local = 7, temporal = 8, phrase = 9, association = 10, frequency = 13, prior = 14
                let motion = max(alternate[local]-original[local],alternate[temporal]-original[temporal])
                let contextual = alternate[phrase] > 1 && alternate[phrase]-original[phrase] > 1
                    && alternate[association] >= 0
                let rare = original[frequency] < 2 && original[prior] <= -9 && alternate[frequency] >= 5
                let recover = rare && motion > 5 && alternate[phrase] >= 0 && alternate[association] >= 0
                    && word.utf8.count == 3 && lead.text.utf8.count >= 3
                if Self.shorthand.contains(lead.text), !recover && !(contextual && motion > -0.5) { continue }
                if lead.text.utf8.count == 2 && (!contextual || score < 0.1 || alternate[fit]-original[fit] > 1.5) { continue }
                // Keep an endpoint recovery as an alternative when both
                // sequence models strongly favor the original gesture.
                promote = motion >= -3 && !prev.isEmpty && ((score > 0.25 && (contextual ||
                    (rare && alternate[phrase] > -0.5 && motion >= -2 && alternate[association] >= 0)))
                    || (recover && score > -0.7))
                if !promote {
                    guard (rank ?? 18) >= 3, contextual || recover ||
                          (rare && alternate[phrase] >= -0.25 && motion > 0) ||
                          (score > 0 && alternate[phrase] > 0.5) else { continue }
                }
                let third = best[2]
                if (rank ?? 18) >= 3 && (personal[third.text] != nil || habits?.frequent(third.text) == true ||
                    Self.frequentMessages.contains(third.text) || third.text == "idc" || third.text == "ik" ||
                    (chat[third.text] ?? 0) > 0 || (!promote && third.score-lead.score < 0.75)) { continue }
                winner = (word,promote ? lead.score-0.12 : third.score,0)
                #endif
            }
            #if !DUCKING_TRAIN_COMMON
            if let hit = winner {
                best.removeAll { $0.text == hit.text }
                best.insert(hit,at:promote ? 0:2)
            }
            #endif
        }
        // Keep one endpoint anchored. Let neural context break a close
        // shape tie when the other end of a short stroke drifts.
        // The allowed offset shrinks as more trajectory evidence arrives.
        if preferCommon, !exact, !recovered, learned.isEmpty, length < 9,
           let lead = best.first, (2...4).contains(lead.text.utf8.count),
           personal[lead.text] == nil, habits?.frequent(lead.text) != true,
           !Self.shorthand.contains(lead.text), terms[lead.text] == nil,
           (spoken[lead.text] ?? 0) < 4, !Self.frequentMessages.contains(lead.text),
           (chat[lead.text] ?? 0) == 0, (context?[lead.text] ?? 0) == 0,
           let language, let state = swipeContext {
            let prior = language.evidence(lead.text,after:state) ?? 0
            let slack = 1.15 - 0.06*length
            let original = Self.flexibleFit(trail,keys:Layout.path(lead.text))
            var choice:Int?, gain = 0.0
            for i in 1..<min(5,best.count) {
                let w = best[i].text
                guard w.first == lead.text.first || w.last == lead.text.last,
                      w.utf8.count <= 3, (spoken[w] ?? 0) >= 4,
                      !Self.shorthand.contains(w), personal[w] == nil,
                      let cue = language.evidence(w,after:state) else { continue }
                let pair = (context?[w] ?? 0)-(context?[lead.text] ?? 0)
                let phrase = (chat[w] ?? 0)-(chat[lead.text] ?? 0)
                let association = language.classLift(w,after:prev)-language.classLift(lead.text,after:prev)
                let lift = cue-prior + 0.45*pair + 0.85*phrase + 0.7*association
                guard lift > 1.15, cue > 0 || pair > 2 || phrase > 0.75 || association > 1 else { continue }
                let keys = Layout.path(w)
                guard let first = keys.first, let last = keys.last,
                      first.distance(a) < 1.22, last.distance(b) < 1.22,
                      VisitRanker.path(w) != VisitRanker.path(lead.text) else { continue }
                let fit = Self.flexibleFit(trail,keys:keys)
                let cost = max(0,best[i].score-lead.score)
                let advantage = slack*min(4,lift)-0.25*cost-1.5*max(0,fit-original)
                if advantage > gain, fit-original < slack {
                    choice = i
                    gain = advantage
                }
            }
            if let choice {
                let hit = best.remove(at:choice)
                best.insert((hit.text,lead.score-0.01,hit.prior),at:0)
            }
        }
        // Apply feedback after ordinary ranking. A near replay of a
        // corrected choice can reverse that exact decision. Keep a clean
        // swipe for the original word, and never promote distant paths.
        if !exact, let lead = best.first, let memory, !learned.isEmpty || memory.hasTurns {
            let winner = memory.swipeID(lead.text)
            let turns = memory.turns(rejecting:winner,prefix:phrasePrefix)
            // Prefer the new gesture when it follows the winning word's
            // keys more closely than a coarse match to an old example.
            let template = Self.sample(Layout.path(lead.text))
            let error = zip(template,trail).reduce(0.0) { $0 + $1.0.distance($1.1) }/24
            let uncertainty = min(1,max(0,(error-0.24)/0.26))
            for i in best.indices {
                let word = best[i].text, gap = best[i].score-lead.score
                let hit = match(word)
                // A familiar turn can survive a different start or lift. Only
                // compare the corrected pair in its original phrase context.
                if !turns.isEmpty, i > 0, i < 5, gap < 2.8, hit?.precise != true,
                   personal[lead.text] == nil, personal[word] == nil,
                   let turn = turns[memory.swipeID(word)],
                   let position = EditMemory.turnPosition(trail,from:lead.text,to:word) {
                    if let threshold = turn.threshold, position >= threshold {
                        best[i].score -= gap+0.22
                        continue
                    }
                    if position < turn.minimum { continue }
                }
                guard let signal = hit else { continue }
                if signal.precise, signal.rejected == winner, i < 3 {
                    best[i].score -= max(signal.boost,gap+0.35)
                } else if gap < 2.4 {
                    // A coarse grid hit can also cover a neighboring turn
                    // the user never rejected (for example, list and lost).
                    if !signal.precise, let rejected = signal.rejected, rejected != winner,
                       word.utf8.count == lead.text.utf8.count, word.first == lead.text.first,
                       word.last == lead.text.last { continue }
                    let weight = signal.precise ? 1.0 : uncertainty
                    best[i].score -= weight*signal.boost
                }
            }
            best.sort(by:ordered)
        }
        // Technical initialisms can be valid targets but poor filler.
        // Keep a winner or a close reading, and always respect a saved
        // spelling. Avoid showing e.g. GPU for a diagonal swipe toward I.
        if preferCommon, let lead = best.first {
            best.removeAll { hit in
                guard hit.score-lead.score > 0.74, hit.text.utf8.count <= 4,
                      personal[hit.text] == nil, !Self.shorthand.contains(hit.text),
                      !known.contains(hit.text), let term = terms[hit.text],
                      (term.count == 4 || term.first?.isUppercase == true),
                      term.dropFirst().allSatisfy({ $0.isUppercase }) else { return false }
                return (habits?.bonus(hit.text,after:phrasePrefix) ?? 0) == 0 &&
                       match(hit.text) == nil
            }
        }
        if let lead = best.first {
            closeMatches?(best.prefix(3).prefix { $0.score-lead.score <= 0.74 }.count)
        }
        return best.prefix(3).map {
            personal[$0.text] ?? (known.contains($0.text) || Self.shorthand.contains($0.text) ? $0.text : terms[$0.text] ?? $0.text)
        }
    }
    private static func inflection(of word:String,after prev:String) -> String? {
        switch prev {
        case "we","i","they","you","he","she":
            return word.hasSuffix("er") ? String(word.dropLast(2))+"ed" : nil
        case "many","these","those","two","three","four","several":
            // A vague quantity like "some" also precedes adjectives.
            // Avoid converting "some preordered" to "some preorders".
            guard word.hasSuffix("ed") else { return nil }
            let stem = word.dropLast(2)
            let base = stem.last == stem.dropLast().last ? stem.dropLast() : stem
            return String(base)+"s"
        default: return nil
        }
    }
    // The extended index includes corpus fragments. An early lift should
    // not turn a recognized spelling into a near-duplicate missing a letter.
    func isSpellingFragment(_ alternative:String, of word:String) -> Bool {
        guard recognizes(word), !recognizes(alternative) else { return false }
        return word.hasPrefix(alternative) || Self.tapDistance(Array(word),Array(alternative),limit:1) <= 1
    }

    private static func neighboringShortcut(_ word:String, over winner:String, from a:Point, to b:Point) -> Bool {
        guard word.utf8.count == 2, word.first == winner.first,
              frequentMessages.contains(word), shorthand.contains(word),
              let start = Layout.centers[winner.first!], let end = Layout.centers[winner.last!],
              let other = Layout.centers[word.last!], end.y == other.y, abs(other.x-end.x) == 1,
              a.distance(start) < 0.72, b.distance(end) > 0.38, abs(end.y-b.y) < 0.6 else { return false }
        // Account for a shared horizontal bias and slight overshoot.
        let landing = b.x - 0.37*(a.x-start.x) - 0.1*(end.x-start.x)/max(1,end.distance(start))
        return abs(landing-other.x) < abs(landing-end.x)
    }

    // Subtitle lists include tokenization fragments of contractions.
    // Tokenizers split didn't into didn + t. Keep these out of the
    // keyboard's candidate indexes without shifting corpus frequency ranks.
    // Don and haven also have independent meanings.
    private static let clippedNegatives:Set<String> = [
        "didn","isn","weren","doesn","wasn","wouldn","couldn","shouldn","aren","hasn","hadn",
        "mustn","needn","mightn","oughtn"
    ]
    private static let fragments = clippedNegatives.union(["don","haven","ain"])

    private static let conditionalCues:Set<String> = [
        "what","only","even","as","but","wonder","wondering","know","see","ask","asked",
        "check","tell","sure","especially","better","matter","matters","imagine","idk","lmk"
    ]

    // Only choose between spellings that visit exactly the same keys.
    // Use local tense and particle cues. Abstain when both readings fit.
    private static func repeatedLetterForm(_ word:String, after prev:String, prefix:[String]) -> String? {
        let before = prefix.count > 1 ? prefix[prefix.count-2].lowercased() : ""
        switch word {
        case "son","soon":
            if ["my","his","her","your","their","our","only","eldest","youngest"].contains(prev) { return "son" }
            if ["as","sometime","how","coming","back","arriving","leaving","very"].contains(prev)
                || (prev == "you" && ["see","call","text"].contains(before)) { return "soon" }
        case "to","too":
            if before.isEmpty && ["me","way","far","not"].contains(prev) { return "too" }
            if ["it's","that's","i'm","you're","is","was","are","were"].contains(before),
               ["way","far","not"].contains(prev) { return "too" }
        case "of","off":
            let particles = ["turn","switch","take","drop","kick","shut","cut","pull","push","log",
                             "sign","show","put","pick","send","drive","pay","run","went","took","fell","got"]
            if ["it","them","him","her","me","us","that"].contains(prev) && particles.contains(before) {
                return "off"
            }
            if particles.contains(prev) && !["a","an","the","my","your","his","her","our","their"].contains(before) { return "off" }
            if before.isEmpty && ["back","lights","power","sound","screen","camera","mic","notifications","wifi"].contains(prev) {
                return "off"
            }
            if ["my","your"].contains(before) && ["lights","mic","camera","notifications"].contains(prev) { return "off" }
        case "meet","met","feel","fell","lose","loose","feed","fed":
            let subject = ["i","we","you","they","he","she","it"].contains(prev)
            let auxiliary = subject ? before : prev
            if ["can","could","should","will","would","might","may","must","do","does","did",
                "to","let's","gonna","wanna","don't","didn't","won't","can't"].contains(auxiliary) {
                if word == "meet" || word == "met" { return "meet" }
                if word == "feel" || word == "fell" { return "feel" }
                if word == "feed" || word == "fed" { return "feed" }
                return "lose"
            }
            if word == "meet" || word == "met" {
                if ["have","has","had","never","already","just","finally","recently","first",
                    "we've","i've","they've","you've","haven't","hadn't","hasn't"].contains(auxiliary)
                    || (subject && ["where","how","when","time","since","before","after"].contains(before)) { return "met" }
            } else if word == "feed" || word == "fed" {
                if ["please","my","your","the","news"].contains(prev) { return "feed" }
                if ["i'm","he's","she's","we're","are","was","were","am","been","being","had",
                    "already","haven't","hasn't","i've","we've","they've","you've"].contains(prev) { return "fed" }
            } else if word == "loose" || word == "lose" {
                if ["came","come","got","get","too","very","pretty","a","is","was","are","were"].contains(prev) { return "loose" }
                if subject { return "lose" }
            }
        default: break
        }
        return nil
    }

    // Measure the approach to each endpoint in time. A stroke drifting
    // along the last segment can cross its intended key before lift.
    private static func endpoints(_ values:inout [Double],keys:[Point],points:[Point]) {
        let n = points.count-1
        for end in [false,true] {
            let key = keys[end ? keys.count-1 : 0]
            let other = end ? keys.last(where:{ $0 != key }) : keys.first(where:{ $0 != key })
            let neighbor = other ?? key
            let length = max(0.5,neighbor.distance(key))
            let dx = (neighbor.x-key.x)/length, dy = (neighbor.y-key.y)/length
            let initial = points[end ? n : 0]
            var error = 0.0, nearest = 2.0, dwell = 0.0, cross = 0.0, advance = 0.0
            for j in 1...6 {
                let offset = (j*n+12)/24
                let p = points[end ? n-offset : offset]
                let d = p.distance(key)
                error += d
                nearest = min(nearest,d)
                if d < 0.48 { dwell += 1 }
                cross += abs((p.x-key.x)*dy-(p.y-key.y)*dx)
                advance += (p.x-initial.x)*dx+(p.y-initial.y)*dy
            }
            values += [error/6,nearest,dwell/6,cross/6,advance/6,length]
        }
    }

    // Combine geometry and lexical evidence in one candidate scorer.
    // All time measurements are fractions of the actual touch stream,
    // independent of hardware sample rate or absolute typing speed.
    private func jointFeatures(_ word:String,trail:[Point],points:[Point],length:Double,fit:Double,
                               prior:Double,pair:Double,hint:Double,hidden:[Float]?,shape:[Double]? = nil) -> [Double] {
        let keys = Layout.path(word)
        var values = shape ?? GestureRanker.features(trail,points:points,keys:keys,length:length,fit:fit)
        let lift = hidden.flatMap { language?.lift(word,after:$0) } ?? 0
        values += [prior,spoken[word] ?? 0,pair,hint,lift,language?.candidates[word].map { $0+9 } ?? 0]
        // Repeated letters collapse to a single landmark in the geometry
        // network. Use the original spelling to test for a longer pause.
        let count = Double(keys.count)
        var total = 0.0, worst = 0.0, pace = 0.0, dwell = 0.0
        for i in keys.indices {
            let key = keys[i]
            let expected = Double(i)/max(1,count-1)
            var best = Double.infinity, progress = 0.0, time = 0.0
            for t in 0...16 {
                let phase = Double(t)/16
                let distance = points[(t*(points.count-1)+8)/16].distance(key)
                let delta = abs(phase-expected)
                let cost = distance + 1.4*delta
                if cost < best { best = cost; progress = delta }
                if distance < 0.60 { time += 1 }
            }
            total += best
            worst = max(worst,best)
            pace += progress
            if i > 0 && keys[i-1] == key { dwell = max(dwell,time/17) }
        }
        let first = keys[0], last = keys[keys.count-1]
        let start = points[(points.count-1)/6]
        let end = points[5*(points.count-1)/6]
        values += [count-values[3],total/count,worst,pace/count,dwell,
                   start.distance(first),end.distance(last),
                   length-first.distance(last)]
        return values
    }

    // Revisit only words from the actual swipe, never free-generate a
    // replacement. Require new evidence when the third following word arrives.
    func lateReading(_ row:[String], left:[String], right:[String]) -> String? {
        guard let language, row.count > 1, let original = row.first, right.count == 3,
              original.utf8.count <= 6, !Self.protectedCase(original),
              left.isEmpty || original.first?.isLowercase == true,
              !Self.shorthand.contains(original.lowercased()), personal[original.lowercased()] == nil,
              right.allSatisfy({ !Self.protectedCase($0) }) else { return nil }
        let keys = row.prefix(3).map { $0.lowercased() }
        guard let word = language.laterChoice(keys,left:left,right:right.map { $0.lowercased() }),
              let index = keys.firstIndex(of:word), !Self.protectedCase(row[index]),
              !Self.shorthand.contains(word), personal[word] == nil,
              !Self.deliberateOnly.contains(word) else { return nil }
        let result = ([Self.restoreCase(word,like:original)]+right).joined(separator:" ")
        let source = ([original]+right).joined(separator:" ")
        guard source.count <= 32, result.count <= 32 else { return nil }
        return SentenceReview.checked(result,source:source,dictionary:[])
    }

    // Test each uncertain word against the two words on either side.
    // In addition to predicting the missing word, check whether putting
    // it back makes the next two words more likely.
    func reviewFeatures(_ original:String, _ alternative:String, rank:Int,
                        left:[String], right:[String]) -> [Double] {
        guard let language, let next = right.first else { return [] }
        let previous = left.last ?? ""
        let last = right.dropFirst().first
        let before = language.encode(previous:previous,prefix:left)
        let bridge = language.bridge
        let both = bridge?.context(left:previous,right:next)
        let prior = bridge?.context(left:previous)
        let leading = conversation(previous,prefix:left)
        func signal(_ word:String) -> [Double] {
            let onward = left + [word]
            let follow = language.encode(previous:word,prefix:onward)
            let middle = bridge?.context(left:word,right:last ?? "^")
            let after = last == nil ? nil : language.encode(previous:next,prefix:[word,next])
            let third = last ?? ""
            func trim(_ value:Double?) -> Double { min(6,max(-6,value ?? 0)) }
            let leftCue = trim(prior.flatMap { bridge?.evidence(word,after:$0) })
            let full = trim(both.flatMap { bridge?.evidence(word,after:$0) })
            return [Double(word.utf8.count),spoken[word] ?? 0,common.contains(word) ? 1:0,
                    recognized[word].map { log(60000.0/(Double($0)+1)) } ?? 0,
                    pairs[previous]?[word] ?? 0,leading[word] ?? 0,
                    language.classLift(word,after:previous),
                    trim(before.flatMap { language.evidence(word,after:$0) }),
                    full,leftCue,full-leftCue,
                    pairs[word]?[next] ?? 0,conversation(word,prefix:onward)[next] ?? 0,
                    language.classLift(next,after:word),
                    trim(follow.flatMap { language.evidence(next,after:$0) }),
                    trim(middle.flatMap { bridge?.evidence(next,after:$0) }),
                    trim(after.flatMap { language.evidence(third,after:$0) }),
                    conversation(next,prefix:[word,next])[third] ?? 0]
        }
        let a = signal(original), b = signal(alternative)
        var features = [Double(rank), Double(left.count), Double(right.count),
                        original.first == alternative.first ? 1.0:0,original.last == alternative.last ? 1.0:0,
                        VisitRanker.path(original) == VisitRanker.path(alternative) ? 1.0:0]
        features += a+b
        for j in a.indices { features.append(b[j]-a[j]) }
        return features
    }

    // A doubled letter need not make a separate turn. Retain a second
    // spelling only for identical paths in the learned spelling table.
    func reviewChoices(_ candidates:[String],close:Int) -> [String] {
        var result = Array(candidates.prefix(max(1,close)))
        guard let first = candidates.first?.lowercased(), let language else { return result }
        for word in candidates.dropFirst(result.count).prefix(2) {
            if language.paired(first,word.lowercased()) { result.append(word) }
        }
        return result
    }

    // Only alternatives from an actual swipe enter this comparison.
    // Score in both directions using literal neighbors. One hypothetical
    // correction must never serve as evidence for another.
    private func reviewGain(_ original:String, _ other:String, rank:Int,
                            left:[String], right:[String], model:SwipeDecision) -> Double {
        let x = reviewFeatures(original,other,rank:rank,left:left,right:right)
        guard x.count == 60 else { return -.infinity }
        let score = model.score(x)
        if x[5] == 1, language?.spellingChoice(original,previous:left.last ?? "",right:right.first ?? "") != other {
            return -.infinity
        }
        // A possessive followed by an unfamiliar noun is easy to misread
        // as a verb. Require the preceding words to support that change.
        if original == "its", other == "is" || other == "it's",
           x[31]-x[13] < 3 { return -.infinity }
        let nextPhrase = x[36]-x[18]
        let bridge = x[34]-x[16]
        let nextCue = x[35]-x[17]
        // Require some new evidence on the right. A strong preference
        // already available at lift isn't a reason to revisit the swipe.
        let support = max(x[37]-x[19],x[38]-x[20],x[39]-x[21],x[40]-x[22])
        guard support > 0.8 || bridge > 2 || nextPhrase > 0.6 || nextCue > 1.5 else { return -.infinity }
        // Protect a convincing existing continuation and distinctive
        // longer spellings. Thresholds are margins, not probabilities.
        let originalLength = x[6], otherLength = x[24]
        if x[26] == 0 && x[8] > 0 && score < 5 { return -.infinity }
        if min(originalLength,otherLength) >= 4, x[19] > 0, x[20] > 0,
           nextPhrase < 0.9 { return -.infinity }
        if originalLength >= 5 && otherLength < 4 && score < 4 { return -.infinity }
        let threshold: Double
        if x[50] > 5 && x[32] > 4 && (bridge > 4 || nextPhrase > 1) {
            threshold = 1.7
        } else if nextPhrase > 1.1 || (bridge > 5 && x[32] > 2) {
            threshold = 2.75
        } else {
            threshold = 3.7
        }
        return score-threshold+0.25
    }

    // Locked words supply context but can never be rewritten here. Keep
    // the best few single changes and combine independent confident edits.
    func readings(_ choices:[[String]], prefix:[String] = []) -> [(text:String, gain:Double)] {
        guard (2...6).contains(choices.count), choices.allSatisfy({ !$0.isEmpty }) else { return [] }
        guard let scorer = language?.reread else { return pairReadings(choices) }
        let literal = choices.map { $0[0] }
        let keys = literal.map { $0.lowercased() }
        func editable(_ word:String) -> Bool {
            let key = word.lowercased()
            return personal[key] == nil && !Self.shorthand.contains(key) &&
                !word.dropFirst().contains(where:{ $0.isUppercase }) &&
                word.allSatisfy { $0.isLetter || $0 == "'" }
        }
        var ranked = [(index:Int,word:String,gain:Double)]()
        for (i,row) in choices.dropLast().enumerated() where row.count > 1 && editable(row[0]) {
            let left = Array((prefix+keys.prefix(i)).suffix(2))
            let right = Array(keys.dropFirst(i+1).prefix(2))
            for (rank,word) in row.prefix(3).enumerated().dropFirst() where editable(word) {
                let gain = reviewGain(keys[i],word.lowercased(),rank:rank,left:left,right:right,model:scorer)
                if gain > -1.75 { ranked.append((i,word,gain)) }
            }
        }
        ranked.sort { $0.gain > $1.gain }
        var result = [(text:String,gain:Double)]()
        if let first = ranked.first, first.gain > 0.25,
           let second = ranked.dropFirst().first(where:{ abs($0.index-first.index) > 2 && $0.gain > 0.25 }) {
            var words = literal
            words[first.index] = first.word
            words[second.index] = second.word
            result.append((words.joined(separator:" "),first.gain+second.gain))
        }
        for edit in ranked.prefix(3-result.count) {
            var words = literal
            words[edit.index] = edit.word
            result.append((words.joined(separator:" "),edit.gain))
        }
        return result
    }

    // Revisit a bounded set of close alternatives after later words arrive.
    // Keep the literal reading in every round, and only offer a preview.
    private func pairReadings(_ choices:[[String]]) -> [(text:String, gain:Double)] {
        guard (2...6).contains(choices.count), choices.allSatisfy({ !$0.isEmpty }) else { return [] }
        struct Reading {
            var words: [String] = []
            var score = 0.0
            var edits = 0
        }
        var beam = [Reading()]
        for row in choices {
            var next = [Reading]()
            for partial in beam {
                let previous = partial.words.last?.lowercased() ?? ""
                let chat = conversation(previous,prefix:partial.words)
                for (rank,word) in row.prefix(3).enumerated() {
                    if rank > 0 && partial.edits >= 2 { continue }
                    let key = word.lowercased()
                    let weight = min(1.4,(pairs[previous]?[key] ?? 0)*0.26) + chat[key,default:0]
                    let penalty = rank == 0 ? 0.0 : 0.65+0.16*Double(rank)
                    next.append(Reading(words:partial.words+[word],score:partial.score+weight-penalty,
                                        edits:partial.edits+(rank == 0 ? 0 : 1)))
                }
            }
            next.sort { $0.score > $1.score }
            beam = Array(next.prefix(5))
            if !beam.contains(where:{ $0.edits == 0 }), let literal = next.first(where:{ $0.edits == 0 }) {
                beam.append(literal)
            }
        }
        guard let original = beam.first(where:{ $0.edits == 0 }) else { return [] }
        return beam.filter { $0.edits > 0 }.prefix(3).map {
            ($0.words.joined(separator:" "),$0.score-original.score)
        }
    }

    // Only use the following swipe as a confirmation when it supplies new
    // evidence for the original word against a specific learned correction.
    func confirms(_ word:String, over other:String, previous:String, next:String) -> Bool {
        guard !previous.isEmpty, let bridge = language?.bridge,
              let both = bridge.context(left:previous,right:next.lowercased()),
              let left = bridge.context(left:previous),
              let original = bridge.evidence(word.lowercased(),after:both),
              let alternative = bridge.evidence(other.lowercased(),after:both),
              let a = bridge.evidence(word.lowercased(),after:left),
              let b = bridge.evidence(other.lowercased(),after:left) else { return false }
        return original > 1.5 && original-alternative > 4 && original-alternative-(a-b) > 3.5
    }

    // Uppercase only the first letter. Capitalizing each component
    // of a contraction would produce “We’Re” in some locales.
    private static func restoreCase(_ word:String,like original:String) -> String {
        if original.first?.isUppercase == true || word.hasPrefix("i'") {
            return word.prefix(1).uppercased()+word.dropFirst()
        }
        return word
    }

    // Tapped words have no swipe evidence. Offer a contraction only when
    // the completed word on the right supports it and the left permits it.
    func typedContraction(_ raw:String, previous:String, next:String) -> String? {
        let word = raw.lowercased()
        guard !Self.protectedCase(raw), !Self.protectedCase(next),
              personal[word] == nil, let language,
              let value = language.spellingChoice(word,previous:previous,right:next.lowercased()),
              value.contains("'"), value != word, personal[value] == nil,
              previous.isEmpty || language.apostrophe(after:previous,for:word) == value else { return nil }
        return Self.restoreCase(value,like:raw)
    }

    // Auto-select only on a short ambiguous path or an indistinguishable
    // spelling. A strong right context should never rewrite a specific noun.
    func insertionChoice(_ trail:[Point], alternatives:[String], prefix:[String], next:String) -> String? {
        guard let first = alternatives.first, first.utf8.count <= 5,
              !Self.shorthand.contains(next), personal[next] == nil,
              let word = reconsider(trail,alternatives:alternatives,next:next,
                                    previous:prefix.last ?? "",input:.completed,
                                    before:prefix.dropLast().last ?? ""),
              word != first else { return nil }
        let a = first.lowercased(), b = word.lowercased()
        if VisitRanker.path(a) == VisitRanker.path(b) { return word }
        guard a.utf8.count <= 3, b.utf8.count <= 3, common.contains(b),
              !Self.deliberateOnly.contains(b), terms[a] == nil else { return nil }
        return word
    }

    enum Continuation { case swipe, typing, completed }

    // Keep the stroke in the decision. A frequent phrase alone cannot
    // override a clearly better path.
    func reconsider(_ path: [Point], alternatives: [String], next: String, previous:String = "",
                    input:Continuation = .swipe, before:String = "") -> String? {
        let trail = path.count == 24 ? path : Self.sample(path)
        guard trail.count == 24, let original = alternatives.first else { return nil }
        let word = original.lowercased(), right = next.lowercased()
        func eligible(_ w:String) -> Bool {
            personal[w] == nil && !Self.shorthand.contains(w) && !w.contains(" ")
        }
        guard eligible(word), alternatives.count > 1,
              !original.dropFirst().contains(where:{ $0.isUppercase }) else { return nil }
        // Repeated letters can have the same path even on a perfect
        // stroke. A new continuation may distinguish them. Never promote
        // a spelling over an explicit tense or particle cue.
        let spelling = language?.spellingChoice(word,previous:previous,right:right,partial:input == .typing)
        if spelling == word, language?.hasApostrophePair(word) == true { return nil }
        var useOriginalComparison = spelling == nil
        if let spelling, spelling != word, eligible(spelling),
           next == right, !Self.protectedCase(next), !Self.shorthand.contains(right), personal[right] == nil {
            let prefix = before.isEmpty ? [previous] : [before,previous]
            let fixed = Self.repeatedLetterForm(word,after:previous,prefix:prefix)
            // A preceding determiner or range often marks two nouns or
            // adjectives joined by "to" (e.g. "from mild to severe").
            let range = word == "to" && ["a","an","the","from","through","between"].contains(before)
            // A particle verb can also be a noun ("sign of life"). Keep
            // the two-sided comparison when only that one cue is visible.
            if before.isEmpty && fixed == "off" { useOriginalComparison = true }
            if !range && fixed != word {
                return Self.restoreCase(spelling,like:original)
            }
        }
        // Before four letters only offer an alternate spelling of the
        // same gesture. A short prefix is weak evidence for a different path.
        if input == .typing && right.utf8.count < 4 { return nil }
        func cost(_ w:String) -> Double {
            let shape = Self.sample(Layout.path(w))
            guard shape.count == 24 else { return .infinity }
            let error = zip(shape,trail).reduce(0.0) { $0 + $1.0.distance($1.1) }
            let ends = shape[0].distance(trail[0])+shape[23].distance(trail[23])
            return error/6 + ends*0.85
        }
        let baseline = cost(word)
        guard baseline.isFinite, baseline > 0.18 else { return nil }
        let evidence = pairs[word]?[right] ?? 0
        let bridge = language?.bridge
        // Only offer an edit if the *new* word adds substantial evidence.
        // A strong earlier prior alone would repeat an already lost vote.
        let both = bridge?.context(left:previous,right:right)
        let left = bridge?.context(left:previous)
        var best = 0.45, choice:String?
        for candidate in alternatives.dropFirst() {
            let other = candidate.lowercased()
            guard eligible(other), other != word,
                  !candidate.dropFirst().contains(where:{ $0.isUppercase }) else { continue }
            if !useOriginalComparison, VisitRanker.path(word) == VisitRanker.path(other) { continue }
            let penalty = cost(other)-baseline
            let pair = pairs[other]?[right] ?? 0
            let gain: Double
            if !previous.isEmpty, let bridge, let both, let left,
               let new = bridge.evidence(other,after:both), let old = bridge.evidence(word,after:both),
               let a = bridge.evidence(other,after:left), let b = bridge.evidence(word,after:left) {
                guard penalty < 1.8, new > 1.5, new-old > 4.0, new-old-(a-b) > 3.5 else { continue }
                // A tapped continuation may still be a prefix. Require stronger
                // evidence to displace a well-established phrase on the left.
                if input != .swipe, (pairs[previous]?[word] ?? 0) > 6, new-old < 5.5 { continue }
                gain = min(2.3,0.32*(new-old))
            } else {
                // Back off to corpus counts when the network has no score.
                // A common continuation alone cannot undo a strong prefix.
                guard pair >= log(10.0), pair > evidence,
                      (pairs[previous]?[word] ?? 0) <= (pairs[previous]?[other] ?? 0) else { continue }
                if input != .swipe {
                    // Without a neural comparison, require independent support
                    // from the left or a strong match at sentence start.
                    let supported = pairs[previous]?[other] != nil || Self.chat[previous]?[other] != nil
                    let opening = previous.isEmpty && pair >= log(50.0) &&
                        abs(word.utf8.count-other.utf8.count) <= 1
                    guard supported || opening else { continue }
                }
                gain = (pair-evidence)*0.34
            }
            if gain-penalty > best {
                best = gain-penalty
                choice = candidate
            }
        }
        return choice
    }
    // These are alternative endings, not unambiguous phrase completions.
    // Keep them out of the gesture and automatic completion dictionaries.
    private static let conversationalEndings: [String:[String]] = [
        "see you":["soon","tomorrow","later"], "talk to":["you","me","them"],
        "happy birthday":["to","bro","love"], "good morning":["how","everyone","sunshine"],
        "good night":["sleep","love","see"], "thanks for":["the","your","helping"],
        "let me":["know","see","check"], "i'm not":["sure","going","feeling"],
        "you wanna":["go","get","come"], "i'm finna":["go","get","be"],
        "i'm tryna":["get","go","see"], "where you":["at","going","been"],
        "sounds like":["a","you","fun"], "just got":["home","back","here"],
        "on the":["way","phone","bus"], "could you":["please","send","help"],
        "send me":["the","a","your"], "can we":["meet","talk","do"],
        "i can":["do","see","get"], "i need":["to","a","your"],
        "i have":["to","a","been"], "are we":["still","going","meeting"],
        "let's catch":["up","the","a"], "see if":["you","we","it"],
        "i feel":["like","better","bad"], "how's it":["going","looking","been"]
    ]

    private func endingCues(_ prev:String,_ prefix:[String]) -> [String:Double] {
        var chat = conversation(prev,prefix:prefix)
        if prefix.count >= 2, let endings = Self.conversationalEndings[prefix.suffix(2).joined(separator:" ").lowercased()] {
            for (rank,word) in endings.enumerated() { chat[word] = 2.4 - 0.15*Double(rank) }
        }
        return chat
    }

    // Reuse the same hidden state for all three slots. Limit the scan to
    // frequent words and continuations already observed after this prefix.
    private func nextWords(_ previous:String,prefix:[String],language:SwipeLanguage) -> [String] {
        let prev = previous.lowercased()
        let hidden = language.encode(previous:prev,prefix:prefix)
        let context = pairs[prev] ?? [:]
        let chat = endingCues(prev,prefix)
        // An uncommon word with just a few attested endings often
        // introduces a technical phrase. Keep the small network from
        // burying these endings below generic filler.
        let specific = chat.count <= 6 && (language.candidates[prev] == nil || (spoken[prev] ?? 0) < 1.3)
        var best = [(text:String,score:Double)]()
        func offer(_ word:String,prior:Double,pair:Double,cue:Double,lift:Double) {
            let evidence = specific && cue > 0 ? max(0,lift) + 6.7*cue : lift + 3.1*cue
            let score = 0.77*prior + 0.16*pair + evidence
            if best.count == 3 && score < best[2].score { return }
            best.append((word,score))
            best.sort { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
            if best.count > 3 { best.removeLast() }
        }
        // Most words have only a handful of observed continuations. Scatter
        // those values once instead of hashing every possible ending twice.
        var hints = Array(repeating:(pair:0.0,cue:0.0),count:language.outputCount)
        if context.count < nextRows.count {
            for (word,value) in context {
                if let index = language.output[word] { hints[index].pair = value }
            }
        } else {
            for row in nextRows { hints[row.index].pair = context[row.word] ?? 0 }
        }
        for (word,cue) in chat where !Self.clippedNegatives.contains(word) {
            if language.candidates[word] != nil, let index = language.output[word] {
                hints[index].cue = cue
            } else {
                offer(word,prior:-6.8,pair:context[word] ?? 0,cue:cue,
                      lift:hidden.map { language.lift(word,after:$0) } ?? 0)
            }
        }
        for row in nextRows {
            let hint = hints[row.index]
            let lift = hidden.map { language.lift(row.index,after:$0) } ?? 0
            offer(row.word,prior:row.prior,pair:hint.pair,cue:hint.cue,lift:lift)
        }
        var words = best.map { known.contains($0.text) ? $0.text : terms[$0.text] ?? $0.text }
        // Use one slot at most, and only for an explicit cue. A general
        // article or verb by itself should not advertise technical terms.
        if let cue = Self.initialisms(after:prev,prefix:prefix), !cue.weak,
           let first = cue.words.first, personal[first] == nil,
           let term = terms[first], !words.contains(term),
           (prefix.count >= 2 && Self.acronymCues[prefix.suffix(2).joined(separator:" ").lowercased()] != nil)
               || ["generative","codex","configure","multimodal","rest"].contains(prev) {
            words = Array(words.prefix(2))+[term]
        }
        return words
    }

    // Match one slip in the typed part of a longer word. Stop at the
    // first mismatch. The untyped suffix costs nothing and may be long.
    // The caller checks ASCII a-z before indexing the keyboard.
    private static func prefixSlip(_ input:[UInt8],_ word:String) -> Double? {
        var text = word
        return text.withUTF8 { bytes -> Double? in
            let n = input.count
            guard bytes.count >= n else { return nil }
            var i = 0
            while i < n && input[i] == bytes[i] { i += 1 }
            guard i < n else { return nil }
            func matches(_ start:Int,_ shift:Int) -> Bool {
                for k in start..<n where input[k] != bytes[k+shift] { return false }
                return true
            }
            if i > 0 && input[i] == input[i-1] && matches(i+1,-1) { return 0.65 }
            guard bytes.count > n else { return nil }
            if i+1 < n && input[i] == bytes[i+1] && input[i+1] == bytes[i] && matches(i+2,0) {
                return 0.45
            }
            guard i > 0 else { return nil }
            if bytes.count > n+1 && matches(i,1) { return 1.45 }
            if (97...122).contains(bytes[i]), keys[Int(input[i]-97)].distance(keys[Int(bytes[i]-97)]) < 1.3,
               matches(i+1,0) { return 1.1 }
            return nil
        }
    }

    // Reuse the three-key index. Only the first three positions can
    // require a different bucket, even when a much later tap is wrong.
    private func nearbyCompletions(_ input:[UInt8], visit:(String,Double,Double)->Void) {
        let a = Int(input[0]-97), b = Int(input[1]-97), c = Int(input[2]-97)
        // All but one probe start with a. Track the 26×26 suffixes
        // directly, preserving the original order even for repeats.
        var seen = [UInt32](repeating:0,count:26)
        func scan(_ x:Int,_ y:Int,_ z:Int) {
            if x == a {
                let bit = UInt32(1) << z
                guard seen[y] & bit == 0 else { return }
                seen[y] |= bit
            }
            let key = 26+26*26+(x*26+y)*26+z
            for item in completionsByStart[key] where item.frequency >= 1.3 {
                let word = strokes[Int(item.bucket)][Int(item.index)].text
                if let slip = Self.prefixSlip(input,word) { visit(word,Double(item.frequency),slip) }
            }
        }
        scan(a,b,c)
        scan(b,a,c)
        scan(a,c,b)
        if input.count >= 4 {
            let d = Int(input[3]-97)
            scan(a,b,d)
            if a == b { scan(a,c,d) }
        }
        for k in 0..<26 {
            scan(a,k,b)
            scan(a,b,k)
            if Self.keys[k].distance(Self.keys[b]) < 1.3 { scan(a,k,c) }
        }
    }

    private func completionEvidence(_ word:String,fragment s:String,input:[UInt8],previous:String,
                                    language:SwipeLanguage,state:[Float]?,cues:[String:Double]) -> [Double] {
        let n = input.count
        let pair = pairs[previous]
        let slip = Self.prefixSlip(input,word)
        let rank = recognized[word].map { log(50000/Double(Int($0)+1)) } ?? 0
        let context = state.map { language.lift(word,after:$0) } ?? 0
        let cue = cues[word] ?? 0
        let length = Double(word.utf8.count-n)
        let shape:[Double] = [length, word.hasPrefix(s) ? 1:0, slip == 1.45 ? 1:0,
                              slip == 0.65 ? 1:0, slip == 0.45 ? 1:0, slip == 1.1 ? 1:0]
        return shape + [rank, context, language.classLift(word,after:previous),
                        pair?[word] ?? 0, cue, known.contains(word) ? 1:0,
                        common.contains(word) ? 1:0, language.candidates[word] != nil ? 1:0]
    }

    // The retrieval pass only decides which alternatives are visible.
    // Compare those two once more for presentation, without changing
    // the quoted literal, a learned ending or the action taken on Space.
    private func rankCompletions(_ choices:[String], for s:String, previous:String,
                                 prefix:[String], language:SwipeLanguage) -> [String] {
        let n = s.utf8.count
        let start = choices.first == s ? 1 : 0
        guard choices.count > start+1, (3...12).contains(n), !previous.isEmpty,
              personal[s] == nil, terms[s] == nil, !Self.shorthand.contains(s),
              s.utf8.allSatisfy({ (97...122).contains($0) }) else { return choices }
        let first = choices[start], other = choices[start+1]
        guard first != other, first != s, other != s, personal[first] == nil, personal[other] == nil,
              !Self.shorthand.contains(first), !Self.shorthand.contains(other),
              !Self.fragments.contains(other), !Self.deliberateOnly.contains(other),
              !Self.protectedCase(first), !Self.protectedCase(other),
              first == first.lowercased(), other == other.lowercased() else { return choices }
        #if !DUCKING_TRAIN_PRIORITY
        guard let model = language.priority else { return choices }
        #endif
        let input = Array(s.utf8)
        let state = language.encode(previous:previous,prefix:prefix)
        let cues = endingCues(previous,prefix)
        func signals(_ word:String) -> [Double] {
            let base = completionEvidence(word,fragment:s,input:input,previous:previous,
                                          language:language,state:state,cues:cues)
            let distance = Self.tapDistance(Array(s),Array(word),limit:1)
            return base + [Double(distance),word.last == s.last ? 1:0,word.first == s.first ? 1:0,
                           terms[word] != nil ? 1:0, spoken[word] ?? 0]
        }
        let a = signals(first), b = signals(other)
        let hints:[Double] = [Double(n),start == 1 ? 1:0,spoken[s] ?? 0]
        let features = hints + a + b + zip(b,a).map(-)
        #if DUCKING_TRAIN_PRIORITY
        print(first,other,features.map { String(Int(($0*1000).rounded())) }.joined(separator:","),separator:"\t")
        return choices
        #else
        // The signal layout is shared with completionEvidence and the
        // trainer. A phrase cue can outweigh a close spelling match.
        let length = 0, prefixMatch = 1, repeatTap = 3, adjacent = 5
        let lift = 7, classLift = 8, pair = 9, cue = 10, distance = 14
        guard a[cue] < 0.6, b[length] > 0, b[prefixMatch...adjacent].contains(1) else { return choices }
        let strong = b[cue] >= 0.85 || (b[pair] >= 3.5 && b[classLift] >= 1.4 && a[pair] < 1)
        if !strong {
            let current = a[lift]+a[classLift], alternative = b[lift]+b[classLift]
            if b[prefixMatch] == 0 {
                if start == 1 && (hints[2] > 0 || alternative < 2) { return choices }
                if alternative <= 0 && b[pair] <= a[pair] && current >= 0 { return choices }
            }
            // Protect a likely finished repair, especially a double tap.
            if a[distance] <= 1 && (a[length] <= 0 || (b[distance] > 1 && alternative-current < 4)) { return choices }
            if a[repeatTap] > 0 && alternative < 1.5 { return choices }
        }
        let cutoff = strong ? -1.0 : (a[prefixMatch] > 0 ? 1.2 : 0.8)
        guard model.score(features) > cutoff else { return choices }
        var ranked = choices
        ranked.insert(ranked.remove(at:start+1),at:0)
        return ranked
        #endif
    }

    // A partial match can have a missing letter even when the literal
    // is a word ("good mon"). Keep both the literal and the first
    // candidate. Compare longer continuations only for the last slot.
    private func finish(_ s:String, previous:String, language:SwipeLanguage,
                        state:[Float]?, cues:[String:Double], choices:[String]) -> [String] {
        let n = s.utf8.count
        guard (3...12).contains(n), !previous.isEmpty, !Self.shorthand.contains(s),
              terms[s] == nil, personal[s] == nil, s.utf8.allSatisfy({ (97...122).contains($0) }),
              let first = choices.first else { return choices }
        let second = choices.count > 1 ? choices[1] : ""
        let pair = pairs[previous]
        #if !DUCKING_TRAIN_COMPLETION
        guard let decision = language.finish else { return choices }
        let direct = second.hasPrefix(s)
        let supported = (cues[second] ?? 0) >= 0.6 || (pair?[second] ?? 0) > 2
        guard !supported, !Self.shorthand.contains(second), personal[second] == nil else { return choices }
        #endif
        let input = Array(s.utf8)
        func evidence(_ word:String) -> [Double] {
            completionEvidence(word,fragment:s,input:input,previous:previous,
                               language:language,state:state,cues:cues)
        }
        var pool = [(word:String,score:Double)]()
        func consider(_ word:String,_ prior:Double,_ slip:Double) {
            guard word != first, word != second, word.utf8.count > n,
                  !Self.fragments.contains(word), !Self.deliberateOnly.contains(word),
                  word.utf8.allSatisfy({ (97...122).contains($0) }) else { return }
            let cue = cues[word] ?? 0
            guard cue > 0 || recognized[word] != nil || known.contains(word) || terms[word] != nil else { return }
            let score = prior + 8*cue - 0.3*Double(word.utf8.count-n) - slip
            pool.append((word,score))
        }
        for (word,cue) in cues where cue >= 0.5 {
            if let slip = Self.prefixSlip(input,word) { consider(word,6,slip) }
        }
        // Include literal continuations in training and at inference.
        // A spelling that matches every key may still be a better fit
        // for the sentence than either of the two most frequent words.
        if let bucket = Self.prefixBucket(s,3) {
            for item in completionsByStart[bucket] where item.frequency >= 2 {
                let word = strokes[Int(item.bucket)][Int(item.index)].text
                if n == 3 || word.hasPrefix(s) { consider(word,Double(item.frequency),0) }
            }
        }
        nearbyCompletions(input) { word,prior,slip in
            if (cues[word] ?? 0) < 0.5 { consider(word,prior,slip) }
        }
        guard !pool.isEmpty else { return choices }
        if pool.count > 8 {
            pool.sort { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
        }
        let base = evidence(second)
        let hints:[Double] = [Double(n), recognizes(s) ? 1:0, spoken[s] ?? 0,
                              first.hasPrefix(s) ? 1:0, second.isEmpty ? 1:0]
        var winner = second, margin = 0.0
        for item in pool.prefix(8) {
            #if !DUCKING_TRAIN_COMPLETION
            let literal = item.word.hasPrefix(s)
            if direct && n >= 4 && !literal { continue }
            #endif
            let candidate = evidence(item.word)
            let features = hints + base + candidate + zip(candidate,base).map(-)
            #if DUCKING_TRAIN_COMPLETION
            print(first,second,item.word,features.map { String(Int(($0*1000).rounded())) }.joined(separator:","),separator:"\t")
            #else
            // A phrase cue can rescue a dropped letter even in an
            // otherwise valid prefix. Require more evidence when the
            // alternative would displace an exact continuation.
            let cue = cues[item.word] ?? 0
            let classLift = candidate[8]
            let paired = (pair?[item.word] ?? 0) >= 3.5 && classLift > 1.2
            let phrase = cue >= 0.85 || paired
            // Don't spend both slots on the same word and its plural
            // without support for that number in the surrounding text.
            if item.word == first+"s" || item.word == second+"s" {
                if !phrase && classLift < 1 && (pair?[item.word] ?? 0) < 1 { continue }
            }
            let cutoff:Double
            if phrase { cutoff = -1.25 }
            else if direct { cutoff = literal ? 0.95 : 2.1 }
            else { cutoff = 0.35 }
            let score = decision.score(features) - cutoff
            if score > margin || (score == margin && winner != second && item.word < winner) {
                winner = item.word
                margin = score
            }
            #endif
        }
        return winner == second ? choices : [first,winner]
    }

    // Rank a bounded set of completions and alternative readings. Reuse
    // the hidden state from partialWords and compute the second encoder once.
    private func twoKeyOptions(_ raw:String, after prev:String, language:SwipeLanguage,
                               state:[Float]?, cues:[String:Double], choices:[String], bucket:Int) -> [String] {
        let original = Array(choices.prefix(2))
        #if !EXPORT_TWO_KEYS
        guard let model = language.twoKeys else { return original }
        #endif
        let context = language.bridge?.context(left:prev)
        let reverse = String(raw.reversed())
        let familiar = spoken[raw] ?? 0
        let pair = pairs[prev]
        let literal = state.flatMap { language.evidence(raw,after:$0) } ?? 0
        let literalClass = language.classLift(raw,after:prev)
        let items = choices + (shortNeighbors[bucket] ?? [])
        var rows = [(word:String, value:Double)]()
        var alternative:(word:String, value:Double)?
        for (i,word) in items.enumerated() {
            let direct = i < choices.count
            if !direct && (personal[word] != nil || prev.isEmpty) { continue }
            let general = state.flatMap { language.evidence(word,after:$0) }
            let bridge = context.flatMap { language.bridge?.evidence(word,after:$0) }
            let rank = recognized[word].map { log(50000/Double(Int($0)+1)) } ?? 0
            let frequency = spoken[word] ?? 0
            let classLift = language.classLift(word,after:prev)
            let x:[Double] = [
                direct ? 1:0, Double(word.utf8.count), word == reverse ? 1:0,
                word.first == raw.first ? 1:0, word.last == raw.last ? 1:0,
                rank, frequency, known.contains(word) ? 1:0, pair?[word] ?? 0,
                cues[word] ?? 0, classLift,
                general ?? 0, general == nil ? 0:1, bridge ?? 0, bridge == nil ? 0:1,
                familiar, pair?[raw] ?? 0, prev.isEmpty ? 1:0, direct ? Double(i) : 0
            ]
            #if EXPORT_TWO_KEYS
            print("option",word,x.map{String(Int(($0*1000).rounded()))}.joined(separator:","))
            #else
            let score = model.score(x)
            if direct {
                let bonus = (i < 2 ? 0.35 : 0) + min(2,cues[word] ?? 0)
                rows.append((word,score+bonus))
            } else {
                // A likely literal phrase needs no spelling hint. Keep space
                // for at least one completion even if two slips are plausible.
                let gain = (general ?? 0)-literal
                let classGain = classLift-literalClass
                let phrase = (pair?[word] ?? 0)-(pair?[raw] ?? 0)
                let strong = (gain > 2 && classGain > 0) || (phrase > 3.5 && gain > 0)
                if familiar > 0 {
                    let weakLiteral = (pair?[raw] ?? 0) < 2 && (gain > 0 || (classGain > 0.5 && phrase > 1))
                    guard (cues[raw] ?? 0) < 0.6, strong || weakLiteral else { continue }
                }
                let value = score + (strong ? 0.9 : 0)
                guard score >= -2.5, value > (alternative?.value ?? -.infinity) else { continue }
                alternative = (word,value)
            }
            #endif
        }
        #if EXPORT_TWO_KEYS
        return original
        #else
        if let alternative { rows.append((alternative.word,alternative.value-2.15)) }
        rows.sort { $0.value > $1.value }
        return rows.prefix(2).map { $0.word }
        #endif
    }

    // A word predicted before the first key should stay available as
    // matching letters arrive. One-edit repairs can compete for the same slots.
    private func partialWords(_ s:String,after prev:String,prefix:[String],
                              language:SwipeLanguage,repairs:[Word],exact:Bool) -> [String] {
        let count = s.utf8.count
        guard count > 0, let start = Self.prefixBucket(s,min(3,count)) else { return [] }
        let state = language.encode(previous:prev,prefix:prefix)
        let chat = endingCues(prev,prefix)
        let pairs = self.pairs[prev]
        let specific = chat.count <= 6 && (language.candidates[prev] == nil || (spoken[prev] ?? 0) < 1.3)
        let rerank = count == 2 && !Self.shorthand.contains(s) && terms[s] == nil &&
                     personal[s] == nil && optionalContractions[s] == nil
        let limit = rerank ? 6 : 2
        var best = [(text:String,score:Double)]()
        // A specific typed prefix should outweigh weak negative evidence
        // from a model that only knows the most frequent endings.
        let influence = count < 3 ? 1.0 : 0.45
        func offer(_ word:String,_ prior:Double,_ cue:Double,_ penalty:Double) {
            guard !Self.clippedNegatives.contains(word) else { return }
            let lift = state.map { language.lift(word,after:$0) } ?? 0
            let evidence = specific && cue > 0 ? max(0,lift) + 6.7*cue : influence*lift + 3.1*cue
            let score = 0.72*prior + 0.25*(pairs?[word] ?? 0) + evidence - penalty
            if best.count == limit && best[limit-1].score > score { return }
            best.append((word,score))
            best.sort { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
            if best.count > limit { best.removeLast() }
        }
        for (word,cue) in chat where word.utf8.count > count && word.hasPrefix(s) {
            offer(word,spoken[word].map { $0+3.8 } ?? 4.8,cue,0.17*Double(word.utf8.count-count))
        }
        if !Self.shorthand.contains(s) {
            for item in completionsByStart[start] {
                if count < 4 && item.frequency < 2 { continue }
                let word = strokes[Int(item.bucket)][Int(item.index)].text
                guard word.utf8.count > count, (count <= 3 || word.hasPrefix(s)), chat[word] == nil else { continue }
                offer(word,Double(item.frequency),0,0.17*Double(word.utf8.count-count))
            }
            if count >= 3 {
                // Recheck just the bounded shortlist. A transposition or
                // neighboring tap is likelier than a distant substitution.
                let chars = Array(s)
                for w in repairs where !w.text.hasPrefix(s) && Self.tapDistance(chars,w.letters,limit:1) == 1 {
                    var penalty = 2.4
                    if w.letters.count == chars.count {
                        let changes = chars.indices.filter { chars[$0] != w.letters[$0] }
                        if changes.count == 2 { penalty = 0.45 } // Transposition
                        else if let i = changes.first, let a = Layout.centers[chars[i]],
                                let b = Layout.centers[w.letters[i]] {
                            penalty = a.distance(b) < 1.3 ? 1.1 : 3.7
                        }
                    }
                    offer(w.text,w.prior,min(0.7,chat[w.text] ?? 0),penalty + (exact ? 0.7 : 0))
                }
            }
        }
        // Preserve exact input, abbreviations and saved spellings. A
        // contextual continuation can compete with generic guesses. A
        // broader search fills spare slots only, never displacing a repair.
        if count >= 3, !exact, !Self.shorthand.contains(s), personal[s] == nil,
           s.utf8.allSatisfy({ (97...122).contains($0) }) {
            let input = Array(s.utf8)
            for (word,cue) in chat where cue >= 0.6 && !best.contains(where:{ $0.text == word }) {
                if let slip = Self.prefixSlip(input,word) {
                    offer(word,spoken[word].map { $0+3.8 } ?? 4.8,cue,slip+0.17*Double(word.utf8.count-count))
                }
            }
            if count >= 4 && best.count < 2 {
                // Keep direct repairs already ranked for the full input.
                for w in repairs where best.count < 2 && !best.contains(where:{ $0.text == w.text }) {
                    if Self.prefixSlip(input,w.text) != nil && !Self.fragments.contains(w.text) {
                        best.append((w.text,w.prior))
                    }
                }
                if best.count == 2 { return best.map { $0.text } }
                let kept = best
                best.removeAll(keepingCapacity:true)
                nearbyCompletions(input) { word,prior,slip in
                    guard !kept.contains(where:{ $0.text == word }), !Self.fragments.contains(word),
                          word.utf8.allSatisfy({ (97...122).contains($0) }),
                          terms[word] != nil || recognized[word] != nil || known.contains(word) else { return }
                    offer(word,prior,chat[word] ?? 0,slip+0.25*Double(word.utf8.count-count))
                }
                best = kept+best.prefix(2-kept.count)
            }
        }
        let original = best.map { $0.text }
        if rerank {
            return twoKeyOptions(s,after:prev,language:language,state:state,cues:chat,choices:original,bucket:start)
        }
        guard count >= 3 && !prev.isEmpty else { return original }
        var choices = original
        if choices.count < 2 {
            for w in repairs where w.text != s && !choices.contains(w.text) {
                choices.append(w.text)
                if choices.count == 2 { break }
            }
        }
        let revised = finish(s,previous:prev,language:language,state:state,cues:chat,choices:choices)
        return revised == choices ? original : revised
    }

    func suggest(_ input: String, after previous: String = "", phrasePrefix:[String] = [],
                 contacts:([TouchProfile.Tap],TouchProfile)? = nil) -> [String] {
        let options = spellingSuggestions(input,after:previous,phrasePrefix:phrasePrefix)
        // Keep the alternative tappable in the center without showing
        // an automatic change for a valid neighboring spelling.
        if let best = options.first, preservesNeighbor(input,against:best,after:previous) {
            return [input] + options.filter { $0 != input }.prefix(2)
        }
        // A competing uncommon name stays selectable. Keep highlighting
        // promising multi-edit repairs even when Space needs confirmation.
        if (6...14).contains(input.utf8.count), let best = options.first,
           !best.hasPrefix(input), uncommonTarget(best),
           let band = detailIndex?.rankBand(Array(input.utf8)), band < DetailIndex.upperHalfEnd {
            return [input] + options.filter { $0 != input }.prefix(2)
        }
        // An uncommon name completion can outrank the repair Space is
        // about to apply. Keep both visible when the phrase favors the fix.
        if let (taps,profile) = contacts, (6...14).contains(input.utf8.count),
           taps.count == input.utf8.count, options.count >= 2, input == input.lowercased(),
           options[0].hasPrefix(input), !options[1].hasPrefix(input),
           options[1].utf8.count == input.utf8.count+1,
           let first = recognized[options[0]], first >= 12000,
           let second = recognized[options[1]], second < first,
           let pairs = pairs[previous.lowercased()], (pairs[options[1]] ?? 0) > (pairs[options[0]] ?? 0)+1.5,
           personal[input] == nil, !Self.shorthand.contains(input), !supplementalSpelling(input),
           simpleCorrection(input,after:previous,taps:taps,profile:profile) == options[1] {
            var reordered = options
            reordered.swapAt(0,1)
            return reordered
        }
        // Show the proposed short repair at the center before Space.
        // A literal word or an unfinished completion still takes priority.
        guard let (taps,profile) = contacts, (3...5).contains(input.utf8.count),
              taps.count == input.utf8.count, !options.contains(where:{ $0.lowercased().hasPrefix(input.lowercased()) }),
              !Self.shorthand.contains(input.lowercased()), personal[input.lowercased()] == nil,
              let repair = simpleCorrection(input,after:previous,taps:taps,profile:profile),
              language?.spelling?.protects(input.lowercased(),against:repair) != true,
              repair != options.first else { return options }
        return [repair]+options.filter { $0 != repair }.prefix(2)
    }

    private func spellingSuggestions(_ input:String, after previous:String, phrasePrefix:[String]) -> [String] {
        let options = rankedSuggestions(input,after:previous,phrasePrefix:phrasePrefix)
        if let form = contractionOption(input) {
            let key = input.lowercased()
            let left = previous.lowercased()
            let vote = language?.apostrophe(after:left,for:key,before:phrasePrefix.dropLast().last)
            if vote == key { return options }
            // Reserve the center for the most likely completion of a real
            // word unless context specifically favors its contracted form.
            var alternatives = options.filter { $0.lowercased() != key && $0.lowercased() != form.lowercased() }
            let literalFirst = known.contains(key) || (recognized[key] ?? .max) < 4000
            if literalFirst && ["the","a","an","my","your","his","her","our","their"].contains(left) {
                return options
            }
            // With only two alternatives, preserve a longer matching
            // completion. Otherwise prefer an existing stem over a
            // competing substitution (e.g. "can" beside "can't").
            if let continuation = alternatives.firstIndex(where:{ $0.lowercased().hasPrefix(key) }) {
                if !literalFirst { alternatives.swapAt(0,continuation) }
            } else if let stem = form.lowercased().split(separator:"'").first,
                      let i = alternatives.firstIndex(where:{ $0.lowercased() == stem }) {
                alternatives.swapAt(0,i)
            }
            if literalFirst && vote == nil && !(previous.isEmpty && leadingContractions.contains(key)) {
                alternatives.insert(form,at:min(1,alternatives.count))
                return [input]+alternatives.prefix(2)
            }
            return [form,input]+alternatives.prefix(1)
        }
        guard (5...14).contains(input.utf8.count), !recognizes(input), personal[input] == nil,
              !Self.clippedNegatives.contains(input), !Self.shorthand.contains(input),
              contractionsByLetters[input] == nil, !supplementalSpelling(input),
              !options.contains(where:{ $0.hasPrefix(input) }) else { return options }
        if supportedInflection(input) { return [input]+options.prefix(2) }
        guard let repair = neighboringSpelling(input) else {
            if let match = doubleSlip(input) {
                if !match.automatic && options.contains(match.word) { return options }
                var result = options.filter { $0 != match.word }
                result.insert(match.word,at:match.automatic ? 0 : min(1,result.count))
                return Array(result.prefix(3))
            }
            guard options.count < 2, let candidate = reorderedTriple(input) else { return options }
            return options.contains(candidate) ? options : options+[candidate]
        }
        // A full spelling one swap away outranks its own longer completions
        // even when another word makes an automatic change too risky.
        let lead = repair.automatic || (repair.swapped && options.first?.hasPrefix(repair.word) == true)
        if !lead && options.contains(repair.word) { return options }
        var result = options.filter { $0 != repair.word }
        result.insert(repair.word,at:lead ? 0 : min(1,result.count))
        return Array(result.prefix(3))
    }

    // The tap scorer was trained with the original ranked shortlist.
    // Extra spelling suggestions must not change its rank features.
    private func rankedSuggestions(_ input:String, after previous:String, phrasePrefix:[String]) -> [String] {
        if input.isEmpty, !previous.isEmpty, let language {
            return nextWords(previous,prefix:phrasePrefix,language:language)
        }
        let s = input.lowercased(), chars = Array(s)
        guard chars.count <= 24 else { return [] }
        if Self.protectedCase(input) { return [input] }
        if Self.clippedNegatives.contains(s) { return [s+"'t"] }
        if let repair = contractionsByLetters[s], personal[s] == nil { return [repair,input] }
        let exact = recognizes(s)
        let shortcut = Self.shorthand.contains(s)
        let term = known.contains(s) ? nil : terms[s]
        let limit = chars.count >= 5 ? 2 : 1
        let baseline:[Word]
        if shortcut || term != nil {
            baseline = []
        } else if chars.isEmpty && previous.isEmpty {
            baseline = openingWords
        } else {
            baseline = rank(previous,chars:chars,edits:limit) { word in
                if chars.isEmpty { return 0 }
                // Single-letter queries visit only the matching start list.
                if chars.count == 1 || word.letters.starts(with:chars) {
                    if word.letters.count == chars.count { return -2 }
                    return 0.17*Double(word.letters.count-chars.count)
                }
                guard chars.count >= 2, abs(chars.count-word.letters.count) <= limit else { return nil }
                let edits = Self.tapDistance(chars,word.letters,limit:limit)
                guard edits <= limit else { return nil }
                let nearby = edits == 1 && chars.count == word.letters.count && zip(chars,word.letters).allSatisfy { a,b in
                    guard let x = Layout.centers[a], let y = Layout.centers[b] else { return a == b }
                    return x.distance(y) < 1.3
                }
                return Double(edits) - (nearby ? 0.28 : 0) + (exact ? 0.45 : 0)
            }
        }
        let matches = language.map {
            partialWords(s,after:previous.lowercased(),prefix:phrasePrefix,language:$0,repairs:baseline,exact:exact)
        } ?? []
        if shortcut { return [input]+matches.map { spelling($0) } }
        if let term {
            let literal = term == input ? [input] : [input,term]
            return Array((literal+matches.map { spelling($0) }).prefix(3))
        }
        var suggestions = exact ? [s] : []
        for candidate in matches+baseline.map({ $0.text }) where !suggestions.contains(candidate) {
            suggestions.append(candidate)
            if suggestions.count == 3 { break }
        }
        suggestions = suggestions.map { known.contains($0) ? $0 : terms[$0] ?? $0 }
        if (2...3).contains(chars.count), let cue = Self.initialisms(after:previous.lowercased(),prefix:phrasePrefix),
           !cue.weak, let key = cue.words.first(where:{ $0 != s && $0.hasPrefix(s) && personal[$0] == nil }),
           let term = terms[key] {
            suggestions.removeAll { $0 == term }
            suggestions.insert(term,at:exact ? min(1,suggestions.count) : 0)
        }
        if let canonical = terms[s], canonical != input, !suggestions.contains(canonical) {
            suggestions.insert(canonical,at:min(1,suggestions.count))
        }
        // A frequent auxiliary can also prefix a rare name (did → Didi).
        // Prefer its full negative when both are already candidates.
        if exact, Self.clippedNegatives.contains(s+"n"), let i = suggestions.firstIndex(of:s+"n't"), i >= 1 {
            suggestions.swapAt(1,i)
            return Array(suggestions.prefix(3))
        }
        let shown = Array(suggestions.prefix(3))
        guard let language else { return shown }
        return rankCompletions(shown,for:s,previous:previous.lowercased(),prefix:phrasePrefix,language:language)
    }
    // Only one or two edits are eligible during typing. Walk matching runs
    // and branch only at mismatches, without allocating a DP row per letter.
    static func tapDistance(_ a:[Character], _ b:[Character], limit:Int) -> Int {
        func search(_ x:Int, _ y:Int, _ left:Int) -> Int {
            if abs((a.count-x)-(b.count-y)) > left { return left+1 }
            var i = x, j = y
            while i < a.count && j < b.count && a[i] == b[j] { i += 1; j += 1 }
            if i == a.count || j == b.count { return (a.count-i)+(b.count-j) }
            guard left > 0 else { return 1 }
            var best = search(i+1,j+1,left-1)
            if best > 0 && i+1 < a.count && j+1 < b.count && a[i] == b[j+1] && a[i+1] == b[j] {
                best = min(best,search(i+2,j+2,left-1))
            }
            if best > 0 { best = min(best,search(i+1,j,left-1),search(i,j+1,left-1)) }
            return 1+best
        }
        return search(0,0,limit)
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
        // Optional so installed profiles keep their calibrated centers.
        // Only the 26 letter buckets need dispersion, measured in key pitches.
        var spreadX, spreadY:Double?
        mutating func add(_ dx: Double, _ dy: Double, measureSpread:Bool) {
            count = min(48,count+1)
            if measureSpread {
                let weight = 1/max(6,count)
                let sx = spreadX ?? 0.14, sy = spreadY ?? 0.14
                spreadX = sx + (min(0.5,abs(dx-x))-sx)*weight
                spreadY = sy + (min(0.5,abs(dy-y))-sy)*weight
            }
            x += (dx-x)/count
            y += (dy-y)/count
        }
    }
    static let maximumOffset = 0.24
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
                offsets[id,default:Mean()].add(t.point.x-center.x,t.point.y-center.y,measureSpread:id.utf8.count == 1)
            }
        }
    }
    func center(_ c: Character, fast: Bool, origin: Point? = nil) -> Point? {
        guard let base = Layout.centers[c] else { return nil }
        if offsets.isEmpty { return base }
        var x = 0.0, y = 0.0
        for id in buckets(c,base,fast,origin) {
            guard let m = offsets[id] else { continue }
            let weight = m.count/(m.count+10)
            x += (m.x-x)*weight
            y += (m.y-y)*weight
        }
        let scale = 1/max(1,hypot(x,y)/Self.maximumOffset)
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
    // Share a boundary between neighbors. A less precise letter gets
    // more room on its noisy axis. Shrink sparse observations toward a tie.
    private func reach(_ key:Character, vertical:Bool) -> Double {
        guard let sample = offsets[String(key)], sample.count >= 6,
              let spread = vertical ? sample.spreadY : sample.spreadX else { return 0 }
        return min(0.05,max(-0.025,(spread-0.14)*0.45)) * sample.count/(sample.count+8)
    }

    func key(_ raw: Character, tap: Tap, likely:Character? = nil, boost:Double = 0) -> Character {
        guard let base = Layout.centers[raw] else { return raw }
        let point = tap.point
        let dx = point.x-base.x, dy = point.y-base.y
        guard max(abs(dx),abs(dy)) >= 0.405, abs(dx) <= 0.5, abs(dy) <= 0.5,
              !offsets.isEmpty || likely != nil,
              let home = center(raw,fast:tap.fast,origin:tap.origin) else { return raw }
        var result = raw, best = 0.0
        // Staggered rows meet at a T. Only compare against the key directly
        // across each edge, never a diagonal key across a second boundary.
        for vertical in [false,true] {
            let delta = vertical ? dy : dx
            guard abs(delta) >= 0.405 else { continue }
            let sign = delta > 0 ? 1.0 : -1.0
            let row = Int(base.y)+(vertical ? Int(sign) : 0)
            guard Layout.rows.indices.contains(row) else { continue }
            let keys = Layout.rows[row], inset = Double(10-keys.count)/2
            let column = Int(floor((vertical ? point.x : base.x+sign)-inset))
            guard column >= 0 && column < keys.count else { continue }
            let other = keys[keys.index(keys.startIndex,offsetBy:column)]
            guard let there = Layout.centers[other],
                  let target = center(other,fast:tap.fast,origin:tap.origin) else { continue }
            let shift = vertical ? (home.y-base.y)+(target.y-there.y) : (home.x-base.x)+(target.x-there.x)
            let bias = -sign*shift/2
            let width = reach(other,vertical:vertical)-reach(raw,vertical:vertical)
            let anticipation = likely == other ? boost : (likely == raw ? -boost : 0)
            let gain = min(0.095,bias+width+anticipation-0.008) - (0.5-abs(delta))
            if gain > best { result = other; best = gain }
        }
        return result
    }
}

extension Predictor {
    static func protectedCase(_ s: String) -> Bool {
        s.dropFirst().contains(where: { $0.isUppercase }) || s.contains { !$0.isLetter && $0 != "'" }
    }
    func isTerm(_ s:String) -> Bool { terms[s] != nil }
    // Selected host text has no touch history. A tap can restore just
    // an apostrophe even when iOS also accepts the informal spelling.
    func selectedSpellings(_ input:String, after previous:String, accepts:(String)->Bool) -> [String] {
        let raw = input.lowercased()
        guard (2...16).contains(raw.utf8.count), raw.utf8.allSatisfy({ (97...122).contains($0) }),
              !Self.protectedCase(input), personal[raw] == nil, !Self.shorthand.contains(raw),
              !Self.deliberateOnly.contains(raw), !known.contains(raw), terms[raw] == nil else { return [] }
        if let form = contractionsByLetters[raw] ?? optionalContractions[raw] {
            return [Self.restoreCase(form,like:input)]
        }
        guard raw.count >= 3, !recognizes(raw), !accepts(raw), !accepts(raw.capitalized) else { return [] }
        let letters = Array(raw)
        let title = input.first?.isUppercase == true
        let limit = title || letters.count < 6 ? 1 : 2
        var candidates = suggest(raw,after:previous)
        // Recover single omissions displaced by long prefix completions.
        // Use the existing first/last-letter index only on selection.
        var missing:[Word] = []
        tapWords(letters,limit:1) { other in
            if other.letters.count == letters.count+1, common.contains(other.text),
               Self.tapDistance(letters,other.letters,limit:1) == 1 { missing.append(other) }
        }
        // Keep the model's first choice. Give a dropped letter a chance
        // before filling both slots with substitutions of the same key.
        let insertions = missing.sorted { $0.prior > $1.prior }.map(\.text)
        candidates.insert(contentsOf:insertions,at:min(candidates.count,1))
        var result = [String]()
        var best = limit
        for word in candidates {
            guard word != raw, !result.contains(word), !Self.fragments.contains(word),
                  !Self.shorthand.contains(word), !Self.deliberateOnly.contains(word),
                  word.utf8.allSatisfy({ (97...122).contains($0) || $0 == 39 }),
                  !title || word.first == raw.first || word.dropFirst().first == raw.first,
                  !word.hasPrefix(raw) || word.utf8.count == raw.utf8.count+1 || word.dropFirst(raw.count).first == "'"
            else { continue }
            let distance = Self.tapDistance(letters,Array(word),limit:best)
            guard distance <= best, distance == 1 || (word.first == raw.first && word.last == raw.last),
                  accepts(word) else { continue }
            if distance < best { result.removeAll(); best = distance }
            if result.count < 2 { result.append(word) }
            if best == 1 && result.count == 2 { break }
        }
        return result.map { Self.restoreCase($0,like:input) }
    }
    func habitVocabulary() -> Set<String> {
        known.union(recognized.keys).union(terms.keys).subtracting(Self.clippedNegatives)
    }
    func spelling(_ word:String) -> String {
        known.contains(word) || Self.shorthand.contains(word) ? word : terms[word] ?? word
    }
    func recognizes(_ s: String) -> Bool {
        let w = s.lowercased()
        if Self.clippedNegatives.contains(w) { return false }
        if w.count >= 5, w.hasSuffix("in"), recognized[w+"g"] != nil || known.contains(w+"g") { return true }
        return known.contains(w) || recognized[w] != nil || terms[w] != nil
    }
    // The following word can resolve e.g. "we are dinner" when R was
    // touched on its T edge. Keep spellings and distances for one word
    // only. The editor never applies this repair without a selection.
    struct TapReading {
        let original, left:String
        let alternatives:[(word:String, gap:Double)]
    }
    private func ordinaryTapWord(_ word:String) -> Bool {
        guard let term = terms[word] else { return true }
        return word == term && known.contains(word)
    }

    func neighboringTaps(_ input:String, left:String, taps:[TouchProfile.Tap],
                         profile:TouchProfile) -> TapReading? {
        let word = input.lowercased()
        guard language?.tapContext != nil, (3...9).contains(taps.count),
              word.utf8.count == taps.count, recognizes(word), personal[word] == nil,
              !Self.protectedCase(input), !Self.shorthand.contains(word),
              input == word || left.isEmpty, ordinaryTapWord(word),
              word.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        var chars = Array(word)
        var alternatives = [(word:String,gap:Double)]()
        for (i,tap) in taps.enumerated() {
            let c = chars[i]
            guard let base = Layout.centers[c], base.distance(tap.point) >= 0.32,
                  let home = profile.center(c,fast:tap.fast,origin:tap.origin) else { continue }
            let distance = home.distance(tap.point)
            for (key,point) in Layout.centers where key != c && base.distance(point) <= 1.13 {
                guard point.distance(tap.point) <= 0.83,
                      let other = profile.center(key,fast:tap.fast,origin:tap.origin) else { continue }
                let gap = other.distance(tap.point)-distance
                guard gap <= 0.32 else { continue }
                chars[i] = key
                let candidate = String(chars)
                chars[i] = c
                guard common.contains(candidate), personal[candidate] == nil,
                      !Self.shorthand.contains(candidate), ordinaryTapWord(candidate),
                      !Self.deliberateOnly.contains(candidate) else { continue }
                alternatives.append((candidate,gap))
            }
        }
        guard !alternatives.isEmpty, alternatives.count <= 4 else { return nil }
        return TapReading(original:input,left:left.lowercased(),alternatives:alternatives)
    }

    func reconsiderTap(_ reading:TapReading, next:String, partial:Bool) -> String? {
        let raw = reading.original.lowercased(), right = next.lowercased()
        guard let network = language?.tapContext, next == right, recognizes(right),
              ((partial ? 4 : 2)...14).contains(right.utf8.count), personal[right] == nil,
              !Self.shorthand.contains(right), !Self.protectedCase(next) else { return nil }
        var choice:String?, best = -Double.infinity, runner = best
        for (word,gap) in reading.alternatives {
            let evidence = tapEvidence(raw,alternative:word,left:reading.left,right:right)
            // Seeing the right neighbor can reverse a very strong prior on
            // the left, for example after "we are" followed by "dinner".
            let strong = evidence.middle.proposed > 1.5 && evidence.middle.gain > 4.5 &&
                         evidence.change.gain > 3.5
            let suffix = evidence.after.gain >= 1.5 || evidence.change.gain >= 2 ||
                         (evidence.next.proposed > 0 && evidence.next.gain >= 2)
            let prefix = evidence.before.gain >= 1.5 || evidence.prior.gain >= 1.5 ||
                         (evidence.previous.proposed > 0 && evidence.previous.gain >= 1.5)
            // Avoid flashing a change for a prefix that is itself a word.
            if partial && !suffix { continue }
            guard strong || prefix || suffix else { continue }
            if !strong {
                if evidence.after.literal > 3 && evidence.next.gain <= 0 { continue }
                if !prefix && evidence.after.gain <= 0 && evidence.middle.gain < 1.5 { continue }
            }
            let score = network.score(evidence.features)
            let value = max(strong ? 5.0 : -Double.infinity,score)-max(0,gap)*2
            if value > best {
                runner = best
                best = value
                choice = word
            } else { runner = max(runner,value) }
        }
        guard let choice, best >= (partial ? 3.8 : 3.25), best-runner >= 0.75 else { return nil }
        return reading.original.first?.isUppercase == true ? choice.capitalized : choice
    }

    struct TapComparison {
        struct Pair {
            let literal, proposed:Double
            var gain:Double { proposed-literal }
            init(_ a:Double?,_ b:Double?) {
                literal = max(-6,min(6,a ?? 0))
                proposed = max(-6,min(6,b ?? 0))
            }
        }
        let before, after, middle, prior, change, next, previous, frequency:Pair
        var features:[Double] {
            [before,after,middle,prior,change,next,previous,frequency].flatMap {
                [$0.literal,$0.proposed,$0.gain]
            }
        }
    }

    // Compare two existing words after the following word arrives.
    // Both readings see the same context.
    func tapEvidence(_ word:String, alternative:String, left:String, right:String) -> TapComparison {
        let net = language?.bridge
        let both = net?.context(left:left,right:right)
        let prior = net?.context(left:left)
        func middle(_ w:String,_ state:[Float]?) -> Double? {
            state.flatMap { net?.evidence(w,after:$0) }
        }
        let original = middle(word,both), other = middle(alternative,both)
        let base = middle(word,prior), option = middle(alternative,prior)
        // The general model covers more vocabulary than the bridge. It
        // estimates which of the candidate words predicts this completion.
        func follows(_ w:String) -> Double? {
            guard let language, let state = language.encode(previous:w,prefix:left.isEmpty ? [w] : [left,w]) else { return nil }
            return language.evidence(right,after:state)
        }
        let previous = language?.encode(previous:left,prefix:[left])
        return TapComparison(
            before:.init(pairs[left]?[word],pairs[left]?[alternative]),
            after:.init(pairs[word]?[right],pairs[alternative]?[right]),
            middle:.init(original,other),
            prior:.init(base,option),
            change:.init(original.map { $0-(base ?? 0) },other.map { $0-(option ?? 0) }),
            next:.init(follows(word),follows(alternative)),
            previous:.init(previous.flatMap { language?.evidence(word,after:$0) },
                           previous.flatMap { language?.evidence(alternative,after:$0) }),
            frequency:.init(spoken[word],spoken[alternative]))
    }

    // Reuse the existing bounded tap index. Align the user's actual
    // contacts with each candidate, allowing gaps and adjacent swaps.
    func tapCandidates(_ input:String, previous:String, taps:[TouchProfile.Tap],
                       profile:TouchProfile) -> [(String,[Double])] {
        let s = input.lowercased(), a = Array(s)
        guard (5...18).contains(a.count), !Self.protectedCase(input), !recognizes(s),
              !Self.shorthand.contains(s), !Self.clippedNegatives.contains(s),
              a.allSatisfy({ Layout.centers[$0] != nil }) else { return [] }
        let left = previous.lowercased()
        let state = language?.encode(previous:left,prefix:[left])
        var rows = [(String,[Double])]()
        let choices = rankedSuggestions(s,after:left,phrasePrefix:[])
        for (rank,entry) in choices.enumerated() {
            let word = entry.lowercased(), b = Array(word)
            guard known.contains(word), ordinaryTapWord(word), !Self.shorthand.contains(word),
                  b.count >= 4 else { continue }
            let edits = Self.tapDistance(a,b,limit:2)
            guard edits <= 2 else { continue }
            let keys = b.compactMap { Layout.centers[$0] }
            guard keys.count == b.count else { continue }
            // Keep the two prior rows for a possible transposition. Reuse
            // the oldest buffer once all transitions out of it are done.
            var last = (0...b.count).map(Double.init)
            var prior = [Double](repeating:0,count:b.count+1)
            var row = [Double](repeating:0,count:b.count+1)
            for i in a.indices {
                row[0] = Double(i+1)
                let tap = taps.count == a.count ? taps[i] : nil
                let point = tap?.point ?? Layout.centers[a[i]]!
                for j in b.indices {
                    let delta:Double
                    if a[i] == b[j] { delta = 0 }
                    else if point.distance(keys[j]) > 2 + TouchProfile.maximumOffset {
                        // Even a fully shifted center cannot lower the capped cost.
                        delta = 2
                    } else {
                        let center = profile.center(b[j],fast:tap?.fast ?? false,origin:tap?.origin) ?? keys[j]
                        delta = min(2,point.distance(center))
                    }
                    var cost = min(last[j+1]+1,row[j]+1,last[j]+delta)
                    if i > 0, j > 0, a[i] == b[j-1], a[i-1] == b[j] {
                        cost = min(cost,prior[j-1]+0.75)
                    }
                    row[j+1] = cost
                }
                swap(&prior,&last)
                swap(&last,&row)
            }
            let fit = last[b.count]
            let phrase = state.flatMap { language?.evidence(word,after:$0) } ?? 0
            let prefix = zip(a,b).prefix(while:{ $0.0 == $0.1 }).count
            let suffix = zip(a.reversed(),b.reversed()).prefix(while:{ $0.0 == $0.1 }).count
            let x:[Double] = [Double(rank), Double(a.count),Double(b.count-a.count),Double(edits),fit,
                Double(prefix),Double(suffix),a.first == b.first ? 1:0,a.last == b.last ? 1:0,
                spoken[word] ?? 0, pairs[left]?[word] ?? 0,min(6,max(-6,phrase)),
                language?.classLift(word,after:left) ?? 0,Double(choices.count)]
            rows.append((word,x))
        }
        return rows
    }

    // Explain an entire token with two motor errors. No arbitrary substitutions.
    // Equal letters can still represent an extra tap at the start of a run.
    private static func compoundFit(_ raw:String,_ word:String) -> Bool {
        let a = Array(raw.utf8), b = Array(word.utf8)
        guard a.first == b.first, a.last == b.last else { return false }
        func match(_ i:Int,_ j:Int,_ remaining:Int) -> Bool {
            if abs((a.count-i)-(b.count-j)) > remaining { return false }
            if i == a.count && j == b.count { return remaining == 0 }
            if i < a.count && j < b.count && a[i] == b[j] && match(i+1,j+1,remaining) { return true }
            guard remaining > 0 else { return false }
            if i > 0 && i < a.count && a[i] == a[i-1] && match(i+1,j,remaining-1) { return true }
            if j > 0 && j < b.count && match(i,j+1,remaining-1) { return true }
            return i+1 < a.count && j+1 < b.count && a[i] == b[j+1] && a[i+1] == b[j] &&
                a[i] != a[i+1] && match(i+2,j+2,remaining-1)
        }
        return match(1,1,2)
    }

    // A long exact match in the supplemental vocabulary is a reason to
    // abstain. Keep it out of the correction candidates and learning labels.
    private func supplementalSpelling(_ text:String) -> Bool {
        guard text.utf8.count >= 6, let key = Self.prefixBucket(text,3) else { return false }
        for item in completionsByStart[key] {
            let bucket = Int(item.bucket), slot = Int(item.index)
            if slot >= baseCounts[bucket], strokes[bucket][slot].text == text { return true }
        }
        return false
    }

    private func uncommonTarget(_ word:String) -> Bool {
        (recognized[word] ?? .max) >= 12000
    }

    // Direction matters. An uncommon word should never replace its
    // neighbor just because the reverse correction needs confirmation.
    func preservesNeighbor(_ input:String, against alternative:String, after previous:String) -> Bool {
        let n = input.utf8.count
        guard (6...14).contains(n), n == alternative.utf8.count, input != alternative,
              let language, language.spelling?.neighboringForms?.contains(input+" "+alternative) == true
        else { return false }
        // A strong preference for the other word in this context can
        // leave an existing repair in place. Never create one here.
        let left = previous.lowercased()
        let lift = language.classLift(alternative,after:left)
        return lift < 2 || lift-language.classLift(input,after:left) < 1.5
    }

    // Books contain real names and specialist vocabulary, but also
    // common typos. Keep one-slip repairs to familiar words. When the
    // exact spelling is in the upper half of the printed frequency
    // list, a second uncommon word is weak evidence even one slip away.
    private func protectsExtendedWord(_ input:String, against alternative:String, after previous:String, memory:EditMemory?) -> Bool {
        guard (6...14).contains(input.utf8.count) else { return false }
        if preservesNeighbor(input,against:alternative,after:previous) {
            return memory?.contains("accepted:"+input,alternative) != true
        }
        let bytes = Array(input.utf8)
        guard let band = detailIndex?.rankBand(bytes) else { return false }
        let ambiguous = (band < DetailIndex.upperHalfEnd && uncommonTarget(alternative)) ||
            !Self.nearbyEdits(bytes,Array(alternative.utf8),mode:.any,budget:1)
        // The scorer can already promote a repair after two explicit
        // selections. An exact print match must not cancel that evidence.
        return ambiguous && memory?.contains("accepted:"+input,alternative) != true
    }

    // Unwind one extra tap or adjacent reversal. A second, neighboring
    // key error must agree with the actual contact, except when the last
    // key bounced and the shortened spelling has only one possible repair.
    private static func mixedFit(_ a:[Character], _ word:String,
                                 taps:[TouchProfile.Tap], profile:TouchProfile) -> Bool {
        let b = Array(word)
        let extra = a.count == b.count+1
        guard a.first == b.first, a.last == b.last, extra || a.count == b.count else { return false }
        for i in 1..<a.count {
            if extra {
                guard a[i] == a[i-1] else { continue }
            } else {
                guard a[i-1] != a[i], a[i-1] == b[i], a[i] == b[i-1] else { continue }
            }
            var miss:Int?
            for j in b.indices {
                if !extra && (j == i-1 || j == i) { continue }
                let k = extra && j >= i ? j+1 : j
                guard a[k] != b[j] else { continue }
                if miss != nil { miss = nil; break }
                miss = j
            }
            guard let j = miss else { continue }
            let k = extra && j >= i ? j+1 : j
            guard let from = Layout.centers[a[k]], let to = Layout.centers[b[j]],
                  from.distance(to) < 1.2 else { continue }
            if extra && i == a.count-1 { return true }
            guard taps.count == a.count else { continue }
            let touch = taps[k]
            guard let center = profile.center(b[j],fast:touch.fast,origin:touch.origin),
                  let literal = profile.center(a[k],fast:touch.fast,origin:touch.origin) else { continue }
            let gap = touch.point.distance(center)
            if gap < 0.7 && gap-touch.point.distance(literal) < 0.27 { return true }
        }
        return false
    }

    // Restrict extra protection to inflections supported both by an
    // ordinary stem and an exact, independently attested full spelling.
    private func supportedInflection(_ s:String) -> Bool {
        guard (6...14).contains(s.utf8.count) else { return false }
        for suffix in ["er","est","ly","less","ful","ness","able","ed","ing","s"] where s.hasSuffix(suffix) {
            let stem = String(s.dropLast(suffix.count))
            if suffix == "ing", stem.hasSuffix("e"), !stem.hasSuffix("ee") { continue }
            if stem.count >= 4 && (known.contains(stem) || recognized[stem] != nil) {
                return detailIndex?.contains(Array(s.utf8)) == true
            }
        }
        return false
    }

    // Two overlapping swaps can rotate three letters in either direction
    // or exchange the outer pair. Only repeated manual selections can
    // authorize this on Space. Never offer an ambiguous rearrangement.
    private func reorderedTriple(_ raw:String) -> String? {
        var bytes = Array(raw.utf8)
        guard bytes.count >= 6, bytes.allSatisfy({ (97...122).contains($0) }) else { return nil }
        var match:String?
        for i in 0..<(bytes.count-2) {
            let a = bytes[i], b = bytes[i+1], c = bytes[i+2]
            guard a != b, b != c, a != c else { continue }
            for (x,y,z) in [(b,c,a),(c,a,b),(c,b,a)] {
                bytes[i] = x; bytes[i+1] = y; bytes[i+2] = z
                let word = String(decoding:bytes,as:UTF8.self)
                guard known.contains(word) || recognized[word] != nil else { continue }
                guard match == nil || match == word, ordinaryTapWord(word),
                      !Self.deliberateOnly.contains(word), !Self.shorthand.contains(word) else { return nil }
                match = word
            }
            bytes[i] = a; bytes[i+1] = b; bytes[i+2] = c
        }
        return match
    }

    // Optimal string alignment counts xy → y?x as three edits. A typist
    // can reverse the two letters and insert a key between them in two.
    private static func interruptedSwap(_ a:[Character], _ b:[Character]) -> Bool {
        guard abs(a.count-b.count) == 1 else { return false }
        let (short,long) = a.count < b.count ? (a,b) : (b,a)
        for i in short.indices where short[i] != long[i] {
            return i+1 < short.count && short[i] == long[i+2] && short[i+1] == long[i] &&
                   short[(i+2)...].elementsEqual(long[(i+3)...])
        }
        return false
    }

    // A single edit must disrupt every unseen window. Search the overlap,
    // extending one letter to the left for a transposition. The indices
    // include a boundary marker at -1 and another at the end.
    private func neighboringSpelling(_ raw:String) -> (word:String,automatic:Bool,swapped:Bool)? {
        guard (5...14).contains(raw.utf8.count), let spelling = language?.spelling else { return nil }
        var bytes = Array(raw.utf8)
        guard bytes.allSatisfy({ (97...122).contains($0) }) else { return nil }
        for i in 2..<bytes.count where bytes[i] == bytes[i-1] && bytes[i] == bytes[i-2] { return nil }
        let span = spelling.unusual(bytes)
        if let span, span.last > span.first+4 { return nil }
        if span == nil && (bytes.count < 6 || detailIndex?.contains(bytes) == true) { return nil }
        var winner:String?
        var swapped = false
        func consider(_ candidate:[UInt8], plausible:Bool = true, swap:Bool = false) -> Bool {
            let word = String(decoding:candidate,as:UTF8.self)
            guard known.contains(word) || recognized[word] != nil || terms[word] != nil else { return true }
            guard winner == nil || winner == word, plausible, ordinaryTapWord(word),
                  !Self.deliberateOnly.contains(word), !Self.shorthand.contains(word),
                  !Self.fragments.contains(word),
                  (recognized[word] ?? .max) < 12000 || known.contains(word) else { return false }
            winner = word
            swapped = swap
            return true
        }
        // A reversed pair can still be made entirely of familiar letter
        // sequences. In that case only try swaps and repeated letters.
        let lower = span.map { max(0,$0.last-1) } ?? 0
        let upper = span.map { min(bytes.count-1,$0.first+3) } ?? (bytes.count-2)
        for i in lower...upper {
            if i+1 < bytes.count && bytes[i] != bytes[i+1] {
                bytes.swapAt(i,i+1)
                guard consider(bytes,swap:true) else { return nil }
                bytes.swapAt(i,i+1)
            }
            guard let span else {
                if bytes[i] == bytes[i+1] {
                    let letter = bytes.remove(at:i)
                    guard consider(bytes) else { return nil }
                    bytes.insert(letter,at:i)
                }
                continue
            }
            guard i >= span.last else { continue }
            let letter = bytes[i], point = Self.keys[Int(letter-97)]
            bytes.remove(at:i)
            guard consider(bytes) else { return nil }
            bytes.insert(letter,at:i)
            for j in Self.keys.indices where UInt8(j+97) != letter {
                bytes[i] = UInt8(j+97)
                guard consider(bytes,plausible:Self.keys[j].distance(point) < 1.2) else { return nil }
            }
            bytes[i] = letter
            if i > span.last {
                bytes.insert(0,at:i)
                for c in UInt8(97)...122 {
                    bytes[i] = c
                    guard consider(bytes) else { return nil }
                }
                bytes.remove(at:i)
            }
        }
        guard let winner else { return nil }
        // A compound typo can land one key away from a different word.
        // Keep a suggestion, but leave Space literal when another plausible
        // interpretation survives outside the three displayed suggestions.
        // Changing length or altering a short word needs stronger evidence.
        let required = bytes.count < 7 || winner.utf8.count != bytes.count ? 3 : 2
        let reversal = bytes.count >= 8 && swapped
        var ambiguous = !reversal && (span?.count ?? 0) < required
        if !ambiguous {
            let chars = Array(raw)
            tapWords(chars,limit:2) { other in
                guard !ambiguous, other.text != winner,
                      abs(other.letters.count-chars.count) <= 2 else { return }
                if Self.tapDistance(chars,other.letters,limit:2) <= 2 ||
                   Self.interruptedSwap(chars,other.letters) { ambiguous = true }
            }
        }
        return (winner,!ambiguous,swapped)
    }

    // Keep at least one endpoint fixed and explain the input with at most
    // two independent tap errors. An alternative within two edits, even
    // one with a weak physical explanation, can veto automatic insertion.
    private func doubleSlip(_ input:String) -> (word:String,automatic:Bool)? {
        guard (6...14).contains(input.utf8.count), let spelling = language?.spelling else { return nil }
        let a = Array(input.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }),
              let span = spelling.unusual(a), span.count >= 2,
              detailIndex?.contains(a) == false else { return nil }
        let bucket = Int(a[0]-97)*26 + Int(a[a.count-1]-97)
        var winner:String?
        for item in strokes[bucket] {
            let word = item.text
            guard abs(word.utf8.count-a.count) <= 2 else { continue }
            let b = Array(word.utf8)
            guard Self.nearbyEdits(a,b,mode:.any) else { continue }
            guard winner == nil || winner == word, (6...14).contains(b.count),
                  known.contains(word) || (recognized[word] ?? .max) < 6000,
                  ordinaryTapWord(word), personal[word] == nil,
                  !Self.shorthand.contains(word), !Self.fragments.contains(word),
                  !Self.deliberateOnly.contains(word), b.allSatisfy({ (97...122).contains($0) }),
                  !Self.nearbyEdits(a,b,mode:.any,budget:1),
                  Self.nearbyEdits(a,b,mode:.suggestion) else { return nil }
            winner = word
        }
        // A swap at an endpoint can turn an inflected word into an
        // apparent match for its stem. Include unanchored rivals as vetoes.
        let chars = Array(input)
        var conflict = false
        tapWords(chars,limit:2) { rival in
            guard !conflict, rival.text != winner, abs(rival.letters.count-chars.count) <= 2 else { return }
            let distance = Self.tapDistance(chars,rival.letters,limit:2)
            guard distance <= 2 || Self.interruptedSwap(chars,rival.letters) else { return }
            guard winner == nil, distance == 2, known.contains(rival.text),
                  (6...14).contains(rival.letters.count), ordinaryTapWord(rival.text),
                  personal[rival.text] == nil, !Self.deliberateOnly.contains(rival.text),
                  !Self.shorthand.contains(rival.text),
                  rival.text.utf8.allSatisfy({ (97...122).contains($0) }),
                  Self.nearbyEdits(a,Array(rival.text.utf8),mode:.suggestion) else { conflict = true; return }
            winner = rival.text
        }
        guard !conflict, let winner else { return nil }

        // A stray key may warrant an offer. Automatic edits need stronger
        // evidence than an insertion near either neighboring letter.
        let b = Array(winner.utf8)
        let anchored = a.first == b.first && a.last == b.last
        guard a.count >= 7, anchored || span.count >= 3, recognized[winner] != nil,
              Self.nearbyEdits(a,b,mode:.automatic),
              let start = Self.prefixBucket(winner,3) else { return (winner,false) }
        // A changed ending may hide an inflection of the proposed word.
        // Search the whole prefix family, including uncommon words that
        // were never eligible to win the primary tap search.
        for item in completionsByStart[start] {
            let other = strokes[Int(item.bucket)][Int(item.index)].text
            if other == winner || abs(other.utf8.count-a.count) > 2 { continue }
            if Self.nearbyEdits(a,Array(other.utf8),mode:.any) { return (winner,false) }
        }
        return (winner,true)
    }

    private enum EditMode { case any, suggestion, automatic, competing }

    // Candidate generation uses lowercase ASCII. Rival checks can also
    // encounter punctuation in the lexicon.
    private static func nearbyEdits<Bytes:RandomAccessCollection>(_ a:[UInt8], _ b:Bytes,
                            mode:EditMode, budget:Int = 2) -> Bool where Bytes.Element == UInt8, Bytes.Index == Int {
        let end = a.count, target = b.count
        func close(_ x:UInt8,_ y:UInt8) -> Bool {
            // Rival spellings can include apostrophes.
            guard (97...122).contains(x), (97...122).contains(y) else { return false }
            return keys[Int(x-97)].distance(keys[Int(y-97)]) < 1.2
        }
        func bounce(_ i:Int,_ j:Int) -> Bool {
            a[i] == a[j] || (mode == .suggestion && close(a[i],a[j]))
        }
        func search(_ start:Int, _ goal:Int, _ remaining:Int) -> Bool {
            if abs((end-start)-(target-goal)) > remaining { return false }
            var i = start, j = goal
            while i < end && j < target && a[i] == b[j] { i += 1; j += 1 }
            if i == end { return true }
            guard remaining > 0 else { return false }
            // An extra tap may duplicate a key or graze a neighbor.
            if (mode == .any || mode == .competing || (i > 0 && bounce(i,i-1)) || (i+1 < end && bounce(i,i+1))),
               search(i+1,j,remaining-1) { return true }
            guard j < target else { return false }
            if search(i,j+1,remaining-1) { return true }
            if i+1 < end && j+1 < target && a[i] == b[j+1] && a[i+1] == b[j],
               search(i+2,j+2,remaining-1) { return true }
            // A rival can be any single substitution. For two errors
            // allow missed, extra and swapped keys or neighboring taps.
            if mode == .competing && remaining == budget && end == target &&
                a[(i+1)...].elementsEqual(b[(j+1)...]) { return true }
            return (mode == .any || close(a[i],b[j]))
                && search(i+1,j+1,remaining-1)
        }
        return search(0,0,budget)
    }

    func correction(_ input:String, after previous:String, taps:[TouchProfile.Tap], profile:TouchProfile,
                    memory:EditMemory? = nil, next:String = "", tapPreview:String? = nil) -> String? {
        let s = input.lowercased()
        guard !Self.shorthand.contains(s), personal[s] == nil, !supplementalSpelling(s) else { return nil }
        if let repair = contractionsByLetters[s], !Self.protectedCase(input) { return repair }
        if let direct = simpleCorrection(input,after:previous,taps:taps,profile:profile) {
            guard language?.spelling?.protects(s,against:direct) != true, !supportedInflection(s),
                  !protectsExtendedWord(s,against:direct,after:previous,memory:memory) else { return nil }
            return direct
        }
        // The neural pass can abstain. Never widen silent edits to proper
        // names, deliberate case, existing words or expressive repeats.
        guard let model = language?.typingChoice, s.utf8.count >= 5,
              !recognizes(s), !Self.protectedCase(s), !Self.clippedNegatives.contains(s) else { return nil }
        let chars = Array(s)
        guard chars.count >= 2 else { return nil }
        let preview = tapPreview?.lowercased()
        for i in 2..<chars.count where chars[i] == chars[i-1] && chars[i] == chars[i-2] {
            guard let preview, input == s || previous.isEmpty else { return nil }
            return doubleLetterRepair(s,preview:preview)
        }
        if input != s {
            // Only an editor-verified automatic initial gets a second pass.
            // Require visible agreement and independent spelling evidence.
            guard let preview, previous.isEmpty, preview != s,
                  (6...14).contains(s.utf8.count), !preview.hasPrefix(s) else { return nil }
            if let repair = doubleLetterRepair(s,preview:preview) { return repair }
            guard let unusual = language?.spelling?.unusual(Array(s.utf8)),
                  detailIndex?.contains(Array(s.utf8)) == false,
                  ordinaryTapWord(preview), personal[preview] == nil,
                  !Self.shorthand.contains(preview), !Self.deliberateOnly.contains(preview),
                  !Self.fragments.contains(preview) else { return nil }
            if s.first != preview.first || s.last != preview.last {
                return endpointRepair(s,preview:preview)
            }
            guard let repair = extendedCorrection(s,chars:chars,previous:previous,taps:taps,
                                                  profile:profile,memory:memory,next:next,model:model),
                  repair == preview, reliableOpening(s,repair,unusual:unusual.count) else { return nil }
            return repair
        }
        if let repair = extendedCorrection(s,chars:chars,previous:previous,taps:taps,profile:profile,
                                           memory:memory,next:next,model:model) {
            return protectsExtendedWord(s,against:repair,after:previous,memory:memory) ? nil : repair
        }
        guard let preview else { return nil }
        return doubleLetterRepair(s,preview:preview) ?? endpointRepair(s,preview:preview)
    }

    // There is no preceding word to disambiguate the start of a sentence.
    // Check words with the same endpoints as well as alternate endings.
    private func reliableOpening(_ raw:String,_ repair:String,unusual:Int) -> Bool {
        let a = Array(raw.utf8), b = Array(repair.utf8)
        guard a.first == b.first, a.last == b.last, b.allSatisfy({ (97...122).contains($0) }),
              let key = Self.prefixBucket(repair,3) else { return false }
        // A swap or a bounced key is stronger evidence than changing
        // one letter of a potentially unfamiliar name.
        let single = Self.nearbyEdits(a,b,mode:.automatic,budget:1)
        if single && a.count == b.count && zip(a,b).filter({ $0 != $1 }).count == 1 {
            guard unusual >= 2, known.contains(repair) || (recognized[repair] ?? .max) < 6000 else { return false }
        }
        // With one unusual sequence, require evidence of a swap or
        // repeated key. Missing letters alone could extend a valid root.
        if unusual == 1 && b.count-a.count == (single ? 1 : 2) { return false }
        if unusual < 3 && !single && !Self.compoundFit(raw,repair) { return false }
        func rival(_ word:String) -> Bool {
            word != repair && abs(word.utf8.count-a.count) <= 2 &&
            Self.nearbyEdits(a,Array(word.utf8),mode:.any)
        }
        let bucket = Int(a[0]-97)*26 + Int(a[a.count-1]-97)
        guard !strokes[bucket].contains(where:{ rival($0.text) }) else { return false }
        func competingPrefix(_ prefix:Int) -> Bool {
            for item in completionsByStart[prefix] where Int(item.bucket) != bucket {
                if rival(strokes[Int(item.bucket)][Int(item.index)].text) { return true }
            }
            return false
        }
        guard !competingPrefix(key) else { return false }
        if single { return true }
        // The other reading could have lost its first letter, followed by
        // another typo later in the word. Probe the affected three-letter
        // prefixes, rather than scanning every word with the same ending.
        return !Self.anyInitialEdit(a) { $0 != key && competingPrefix($0) }
    }

    // Three-letter prefix buckets reachable by one edit at the first key.
    private static func anyInitialEdit(_ a:[UInt8], matches:(Int)->Bool) -> Bool {
        func test(_ x:UInt8,_ y:UInt8,_ z:UInt8) -> Bool {
            matches(((Int(x)-96)*26 + Int(y)-96)*26 + Int(z)-97)
        }
        if test(a[0],a[1],a[2]) || test(a[1],a[2],a[3]) || test(a[1],a[0],a[2]) { return true }
        for letter in UInt8(97)...122 where letter != a[0] {
            if test(letter,a[0],a[1]) || test(letter,a[1],a[2]) { return true }
        }
        return false
    }

    // Only consider the visible choice, after an editor-verified run of
    // taps. A plausible completion of a partial word remains tap-only.
    private func endpointRepair(_ raw:String, preview:String) -> String? {
        guard (raw.first == preview.first) != (raw.last == preview.last),
              (7...14).contains(raw.utf8.count), (6...14).contains(preview.utf8.count),
              !preview.hasPrefix(raw), !raw.hasPrefix(preview),
              recognized[preview] != nil, ordinaryTapWord(preview), personal[preview] == nil,
              !Self.shorthand.contains(preview), !Self.fragments.contains(preview),
              !Self.deliberateOnly.contains(preview) else { return nil }
        let a = Array(raw.utf8), b = Array(preview.utf8)
        guard let span = language?.spelling?.unusual(a), span.count >= 2,
              b.allSatisfy({ (97...122).contains($0) }),
              !Self.nearbyEdits(a,b,mode:.any,budget:1),
              Self.nearbyEdits(a,b,mode:span.count >= 3 ? .suggestion : .automatic),
              detailIndex?.contains(a) == false else { return nil }

        return hasSpellingRival(a,except:preview,budget:2) ? nil : preview
    }

    // A rare subtitle spelling can be a real word or a recurring typo.
    // Only a candidate already in the bar can reach the system check.
    // Even an explicit pick can be a completion or a change of mind.
    // Only generalize close edits of an unknown spelling.
    func learnableRepair(_ raw:String, _ word:String) -> Bool {
        guard (5...14).contains(raw.utf8.count), (5...16).contains(word.utf8.count),
              !recognizes(raw), recognizes(word), ordinaryTapWord(word),
              !word.hasPrefix(raw), !raw.hasPrefix(word), !raw.hasSuffix("in"),
              personal[raw] == nil, personal[word] == nil else { return false }
        for token in [raw,word] {
            guard token.utf8.allSatisfy({ (97...122).contains($0) }),
                  !Self.shorthand.contains(token), !Self.fragments.contains(token),
                  !Self.clippedNegatives.contains(token), !Self.deliberateOnly.contains(token) else { return false }
        }
        let a = Array(raw.utf8)
        for i in 2..<a.count where a[i] == a[i-1] && a[i] == a[i-2] { return false }
        // For shorter tokens learn only a reversal of two adjacent keys.
        if a.count == 5 {
            let b = Array(word.utf8)
            guard b.count == a.count, let i = a.indices.first(where:{ a[$0] != b[$0] }) else { return false }
            return Self.swapped(a,b,at:i)
        }
        // Require a single typing slip or a unique local rearrangement.
        // Arbitrary substitutions often replace a name with prose.
        return Self.nearbyEdits(a,Array(word.utf8),mode:.suggestion,budget:1) ||
            (a.count == word.utf8.count && reorderedTriple(raw) == word)
    }

    // One edge contact was reassigned to the same key as the tap beside
    // it. Removing that contact must reconcile both spellings exactly.
    func remappedDuplicate(_ typed:String, physical:String, taps:[TouchProfile.Tap])
        -> (word:String, automatic:Bool)? {
        let n = typed.utf8.count
        guard (7...14).contains(n), n == physical.utf8.count, n == taps.count,
              typed != physical else { return nil }
        let a = Array(typed.utf8), b = Array(physical.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }), b.allSatisfy({ (97...122).contains($0) }),
              let i = a.indices.first(where:{ a[$0] != b[$0] }), i >= 2,
              a[(i+1)...].elementsEqual(b[(i+1)...]),
              a[i] == a[i-1] || (i+1 < n && a[i] == a[i+1]) else { return nil }
        let intended = Self.keys[Int(a[i]-97)], hit = Self.keys[Int(b[i]-97)]
        let point = taps[i].point
        guard intended.distance(hit) < 1.2, point.distance(intended) < 0.8,
              max(abs(point.x-hit.x),abs(point.y-hit.y)) >= 0.405 else { return nil }
        var bytes = a
        bytes.remove(at:i)
        let candidate = String(decoding:bytes,as:UTF8.self)
        guard recognizes(candidate), ordinaryTapWord(candidate), let detailIndex,
              !recognizes(typed), !recognizes(physical),
              !detailIndex.contains(a), !detailIndex.contains(b),
              !supplementalSpelling(typed), !supplementalSpelling(physical) else { return nil }
        for token in [candidate,typed,physical] {
            guard personal[token] == nil, !Self.shorthand.contains(token),
                  !Self.fragments.contains(token), !Self.deliberateOnly.contains(token),
                  !Self.clippedNegatives.contains(token) else { return nil }
        }
        // A second slip may have changed the intended ending. Offer the
        // shorter spelling without committing if another reading is close.
        let plural = bytes.last == 115 ? Array(bytes.dropLast()) : bytes + [115]
        let automatic = (detailIndex.rankBand(plural) ?? .max) >= DetailIndex.upperHalfEnd &&
            !hasSpellingRival(bytes,except:candidate,budget:1) &&
            !hasSpellingRival(b,except:candidate,budget:1) &&
            !hasSpellingRival(a,except:candidate,budget:1)
        return (candidate,automatic)
    }

    // A highlighted repair can fill a gap, remove an extra contact or
    // change a neighboring key. Require agreement with the system dictionary
    // in the editor and check competing spellings outside the bar.
    func keySlipCandidate(_ raw:String, preview:String, taps:[TouchProfile.Tap],
                          profile:TouchProfile, acceptsTitle: () -> Bool) -> Bool {
        let missing = preview.utf8.count == raw.utf8.count + 1
        let extra = raw.utf8.count == preview.utf8.count + 1
        guard let detailIndex, (6...14).contains(raw.utf8.count),
              extra || missing || raw.utf8.count == preview.utf8.count,
              raw != preview,
              (recognized[preview] ?? .max) < 12000, ordinaryTapWord(preview),
              personal[preview] == nil, !Self.shorthand.contains(preview),
              !Self.deliberateOnly.contains(preview), !Self.fragments.contains(preview),
              !recognizes(raw), !Self.shorthand.contains(raw), !Self.deliberateOnly.contains(raw),
              !Self.fragments.contains(raw), !Self.clippedNegatives.contains(raw),
              !raw.hasSuffix("in"), personal[raw] == nil else { return false }
        let a = Array(raw.utf8), b = Array(preview.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }), b.allSatisfy({ (97...122).contains($0) }),
              let i = (0..<min(a.count,b.count)).first(where:{ a[$0] != b[$0] }) else { return false }
        let span = language?.spelling?.unusual(a)
        let printedOmission:Bool
        let checkName:Bool
        if extra {
            // Anchor both sides of the entire repeat, not just its
            // last letter. A plausible spelling with no repeated tap
            // needs a longer match to a very common alternative.
            guard b.count >= 6, i >= 2, b.count-i >= 2,
                  a[(i+1)...].elementsEqual(b[i...]), !detailIndex.contains(a) else { return false }
            if a[i] == a[i-1] {
                guard i >= 3 else { return false }
            } else if span == nil {
                guard a.count >= 8, (recognized[preview] ?? .max) < 1024 else { return false }
            }
            if let span, span.first+3 < i || span.last > i { return false }
            printedOmission = false
            checkName = true
        } else if missing {
            guard i >= 2, a.count-i >= 2, a[i...].elementsEqual(b[(i+1)...]) else { return false }
            // Every unfamiliar sequence must cross the missing contact.
            if let span {
                guard span.first+3 >= i, span.last < i else { return false }
            } else if a.count < 7 { return false }
            let band = detailIndex.rankBand(a)
            printedOmission = band != nil
            checkName = printedOmission
            if let band {
                // Printed variants often share every four-letter sequence
                // with real words. Only restore one internal letter when
                // the input is rare and the suggestion is conversational.
                guard band >= DetailIndex.upperHalfEnd, a.count >= 7,
                      commonForm(preview), !recognizes(preview+"s"),
                      !preview.hasSuffix("s") || !recognizes(String(preview.dropLast())) else { return false }
            } else if spoken[preview] == nil {
                // For other less common targets require a missing vowel
                // in a consonant cluster.
                func consonant(_ c:UInt8) -> Bool { !"aeiou".utf8.contains(c) }
                guard !consonant(b[i]), consonant(a[i-1]), consonant(a[i]),
                      span != nil || consonant(a[i-2]) || consonant(a[i+1]) else { return false }
            }
        } else {
            guard Self.keys[Int(a[i]-97)].distance(Self.keys[Int(b[i]-97)]) < 1.2,
                  a[(i+1)...].elementsEqual(b[(i+1)...]),
                  !detailIndex.contains(a) else { return false }
            if let span, span.first+3 < i || span.last > i { return false }
            printedOmission = false
            let interior = i >= 2 && i+2 < a.count
            if i == 0 || i == a.count-1 {
                // Preserve plausible beginnings and avoid guessing plurality.
                guard a.count >= 8, commonForm(preview),
                      i == 0 ? span != nil : (!raw.hasSuffix("s") && !preview.hasSuffix("s"))
                else { return false }
                checkName = true
            } else if let span, span.count >= 2 || (a.count >= 7 && interior) {
                checkName = false
            } else {
                // One unusual sequence near an end is weak evidence.
                // With none, require a very common word or a vowel slip.
                checkName = true
                let familiar = a.count >= 7 && commonForm(preview)
                if span == nil {
                    let vowels = "aeiou".utf8
                    let likely = (recognized[preview] ?? .max) < 1024 ||
                        (vowels.contains(a[i]) && vowels.contains(b[i]))
                    guard (familiar && interior && likely) ||
                          (vowels.contains(b[i]) && isolatedSlip(a,at:i,toward:b[i],taps:taps,profile:profile))
                    else { return false }
                } else if !familiar && !isolatedSlip(a,at:i,toward:b[i],taps:taps,profile:profile) {
                    return false
                }
            }
        }
        guard !supplementalSpelling(raw) else { return false }
        for j in 2..<a.count where a[j] == a[j-1] && a[j] == a[j-2] { return false }
        // Keep the full two-slip check for substitutions, even at a
        // shared boundary. The other word may differ in its ending.
        return !hasSpellingRival(a,except:preview,budget:printedOmission ? 1 : 2,mode:.competing)
            && (!checkName || !acceptsTitle())
    }

    // A second Delete edits the actual swap only if it ends the word.
    // Require an unambiguous reversal, with no rival, completion or bounce.
    func canRetryErasedSwap(_ original:String, correction:String) -> Bool {
        let raw = original.lowercased(), word = correction.lowercased()
        guard raw.last != word.last, raw.utf8.count == word.utf8.count, learnableRepair(raw,word),
              let bucket = Self.prefixBucket(raw,3) else { return false }
        let a = Array(raw.utf8), b = Array(word.utf8)
        let i = a.count-2
        guard a[i-1] != a[i], a[..<i].elementsEqual(b[..<i]), Self.swapped(a,b,at:i) else { return false }
        for item in completionsByStart[bucket] {
            if strokes[Int(item.bucket)][Int(item.index)].text.hasPrefix(raw) { return false }
        }
        return !hasSpellingRival(a,except:word,budget:1)
    }

    // The callers have already matched lengths and the common prefix.
    private static func swapped(_ a:[UInt8], _ b:[UInt8], at i:Int) -> Bool {
        i+1 < a.count && a[i] == b[i+1] && a[i+1] == b[i] &&
        a[(i+2)...].elementsEqual(b[(i+2)...])
    }

    // One plausible typo in the actual highlighted word can be better
    // evidence than a different spelling requiring two independent errors.
    // The caller also checks UIKit, the exact tap history and rejections.
    func highlightedSlip(_ raw:String, preview:String, previous:String) -> Bool {
        let n = raw.utf8.count
        let m = preview.utf8.count
        // An interior repeat always leaves both ends intact. Skip ordinary
        // completions before consulting the spelling indexes.
        guard (5...14).contains(n), n == m ||
              (abs(n-m) == 1 && raw.utf8.first == preview.utf8.first && raw.utf8.last == preview.utf8.last),
              let detailIndex, (recognized[preview] ?? .max) < 12000,
              !recognizes(raw), !Self.shorthand.contains(raw), !Self.deliberateOnly.contains(raw),
              !Self.fragments.contains(raw), !Self.clippedNegatives.contains(raw),
              !raw.hasSuffix("in"), personal[raw] == nil, personal[preview] == nil,
              ordinaryTapWord(preview), !Self.shorthand.contains(preview),
              !Self.deliberateOnly.contains(preview), !Self.fragments.contains(preview),
              !supplementalSpelling(raw) else { return false }
        let a = Array(raw.utf8), b = Array(preview.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }), b.allSatisfy({ (97...122).contains($0) }),
              !detailIndex.contains(a), let i = (0..<min(n,m)).first(where:{ a[$0] != b[$0] })
        else { return false }
        if n != m {
            // Exactly one internal double, with matching text on both
            // sides. A completion or an emphatic run isn't a missed tap.
            let (short,long) = n < m ? (a,b) : (b,a)
            guard i >= 2, short.count-i >= 2, long[i] == long[i-1], long[i] != long[i-2],
                  short[i...].elementsEqual(long[(i+1)...]) else { return false }
            if n > m {
                // Don't collapse stretched vowels or silently choose a
                // tense or number when another inflection is plausible.
                guard m >= 7, i >= 3, !"aeiouy".utf8.contains(a[i]), !preview.hasSuffix("ed")
                else { return false }
                if let base = recognized[preview], let plural = recognized[preview+"s"],
                   common.contains(preview+"s"), Int(plural) <= 2 * Int(base) { return false }
            }
        } else if a[(i+1)...].elementsEqual(b[(i+1)...]) {
            // A substitution needs grammatical support or an unusual sequence.
            guard Self.keys[Int(a[i]-97)].distance(Self.keys[Int(b[i]-97)]) < 1.2 else { return false }
            let left = previous.lowercased()
            let lift = language?.classLift(preview,after:left) ?? 0
            let paired = pairs[left]?[preview] != nil
            // Five-letter words have many plausible neighbors. Require
            // both a strong preceding context and an unusual sequence.
            if n == 5 {
                guard !left.isEmpty, paired || lift >= 1.5, !preview.hasSuffix("ed"),
                      !preview.hasSuffix("s"), !raw.hasSuffix("s") else { return false }
            }
            let strong = paired || lift >= 1
            guard strong || left.isEmpty || lift > 0 else { return false }
            let familiar = spoken[preview] != nil
            if let span = language?.spelling?.unusual(a) {
                guard span.first+3 >= i, span.last <= i,
                      strong || (familiar && (!left.isEmpty || i > 0 || span.count >= 2))
                else { return false }
            } else {
                guard familiar, strong, n >= 7, i > 0,
                      i+1 < n || (!raw.hasSuffix("s") && !preview.hasSuffix("s")) else { return false }
            }
            // A substitution can mask a dropped plural ending. A broad
            // grammatical class cannot disambiguate the two inflections.
            if let base = recognized[preview], let plural = recognized[preview+"s"],
               common.contains(preview+"s"), Int(plural) <= 4 * Int(base) { return false }
        } else {
            // A reversal preserves every letter. Even a common sequence
            // can be out of order. Stick to familiar targets and require
            // extra evidence for short words with many possible neighbors.
            guard Self.swapped(a,b,at:i),
                  spoken[preview] != nil || (n >= 7 && (recognized[preview] ?? .max) < 6000),
                  optionalContractions[preview] == nil, contractionsByLetters[preview] == nil,
                  n > 5 || language?.spelling?.attested(raw) == false,
                  n >= 7 || known.contains(preview) || language?.spelling?.unusual(a) != nil
            else { return false }
        }
        for j in 2..<n where a[j] == a[j-1] && a[j] == a[j-2] { return false }
        guard !hasSpellingRival(a,except:preview,budget:1) else { return false }
        // A second slip could leave the raw spelling one key from the
        // wrong word. Check the corrected length too for a nearby word
        // with the same inflection, e.g. a second plausible initial.
        if n != m || (n == 5 && a[(i+1)...].elementsEqual(b[(i+1)...])) {
            return !hasSpellingRival(b,except:preview,budget:1,mode:.automatic,commonPeer:true)
        }
        return true
    }

    private func isolatedSlip(_ raw:[UInt8], at i:Int, toward target:UInt8,
                              taps:[TouchProfile.Tap], profile:TouchProfile) -> Bool {
        guard taps.count == raw.count else { return false }
        let tap = taps[i]
        func center(_ letter:UInt8) -> Point? {
            profile.center(Self.alphabet[Int(letter-97)],fast:tap.fast,origin:tap.origin)
        }
        guard let from = center(raw[i]), let to = center(target) else { return false }
        let gap = tap.point.distance(to)
        guard gap <= 0.76, gap - tap.point.distance(from) <= 0.24 else { return false }
        // Another off-center contact could signal a compound typo.
        for j in raw.indices where j != i {
            let point = taps[j].point, key = Self.keys[Int(raw[j]-97)]
            if point.distance(key) > 0.42 { return false }
        }
        return true
    }

    private func commonForm(_ word:String) -> Bool {
        if spoken[word] != nil { return true }
        let ending = word.hasSuffix("ing") ? 3 : word.hasSuffix("ed") ? 2 : 0
        guard ending > 0 else { return false }
        let stem = String(word.dropLast(ending))
        return spoken[stem] != nil || spoken[stem+"e"] != nil
    }

    func spellingCandidate(_ raw:String, preview:String) -> Bool {
        guard (7...14).contains(raw.utf8.count), (7...14).contains(preview.utf8.count),
              !known.contains(raw), terms[raw] == nil, personal[raw] == nil,
              (recognized[raw] ?? .max) >= 12000, !Self.shorthand.contains(raw),
              !Self.deliberateOnly.contains(raw), !Self.fragments.contains(raw),
              !Self.clippedNegatives.contains(raw), !raw.hasSuffix("in"),
              spoken[preview] != nil, ordinaryTapWord(preview), personal[preview] == nil,
              !Self.shorthand.contains(preview), !Self.fragments.contains(preview),
              !Self.deliberateOnly.contains(preview), preview != raw,
              preview.utf8.count == raw.utf8.count || preview.utf8.count == raw.utf8.count+1,
              !preview.hasPrefix(raw), preview.prefix(2) == raw.prefix(2),
              preview.last == raw.last else { return false }
        let a = Array(raw.utf8), b = Array(preview.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }), b.allSatisfy({ (97...122).contains($0) }),
              let i = a.indices.first(where:{ a[$0] != b[$0] }) else { return false }
        for j in 2..<a.count where a[j] == a[j-1] && a[j] == a[j-2] { return false }
        // Short words have more near neighbors. For short spellings
        // outside the ranked list require both an unseen sequence and a
        // clear two-edit neighborhood, including potential inflections.
        let rareEntry = recognized[raw] != nil
        if !rareEntry && a.count < 9 && language?.spelling?.unusual(a) == nil { return false }
        if !rareEntry && supplementalSpelling(raw) { return false }

        // Compare the mismatching span, keeping both ends anchored.
        var end = a.count
        while end > i && a[end-1] == b[end-1+b.count-a.count] { end -= 1 }
        if a.count != b.count {
            // Keep the suffix intact. Supplying a new letter in a
            // familiar spelling risks rewriting an informal pronunciation.
            let repeated = b[i] == b[i-1]
            guard end == i, a.count-i >= (repeated ? 2 : 3),
                  !rareEntry || repeated else { return false }
        } else if end-i == 1 {
            guard i+3 < a.count, "aeiou".utf8.contains(a[i]), "aeiou".utf8.contains(b[i]) else { return false }
        } else if !(end-i == 2 && a[i] == b[i+1] && a[i+1] == b[i]) {
            // A double consonant moved to the wrong syllable.
            guard rareEntry else { return false }
            func singleRun(_ bytes:[UInt8]) -> [UInt8]? {
                guard let j = bytes.indices.dropFirst().first(where:{ bytes[$0] == bytes[$0-1] }),
                      !"aeiouy".utf8.contains(bytes[j]) else { return nil }
                var copy = bytes
                copy.remove(at:j)
                return copy
            }
            guard let shortened = singleRun(a), shortened == singleRun(b) else { return false }
        }
        // Restoring a missing key can mask a second error, including
        // an omitted plural ending. Search beyond the closest inflection.
        let budget = !rareEntry && (a.count < 9 || a.count != b.count) ? 2 : 1
        return !hasSpellingRival(a,except:preview,budget:budget,source:raw)
    }

    // A missing or extra contact in a double consonant can leave every
    // local spelling sequence familiar. Require the visible choice to fix
    // only that run, with at least two letters of evidence on each side.
    private func doubleLetterRepair(_ raw:String, preview:String) -> String? {
        guard (7...14).contains(raw.utf8.count), abs(raw.utf8.count-preview.utf8.count) == 1,
              spoken[preview] != nil, ordinaryTapWord(preview), personal[preview] == nil,
              !Self.shorthand.contains(preview), !Self.fragments.contains(preview),
              !Self.deliberateOnly.contains(preview) else { return nil }
        let a = Array(raw.utf8), b = Array(preview.utf8)
        guard a.allSatisfy({ (97...122).contains($0) }) else { return nil }
        let extra = a.count > b.count
        let longer = extra ? a : b, shorter = extra ? b : a
        guard let i = shorter.indices.first(where:{ shorter[$0] != longer[$0] }),
              i >= 3, longer[i] == longer[i-1],
              longer[(i+1)...].elementsEqual(shorter[i...]) else { return nil }
        let start = extra ? i-2 : i-1
        let letter = longer[i]
        guard start >= 2, start+4 <= b.count, !"aeiouy".utf8.contains(letter),
              b[start] == letter, b[start+1] == letter,
              b[start-1] != letter, b[start+2] != letter,
              detailIndex?.contains(a) == false,
              !hasSpellingRival(a,except:preview,budget:1) else { return nil }
        return preview
    }

    #if DUCKING_TEST_FIXTURES
    func verifyStrokeStorage() -> Bool {
        guard MemoryLayout<Stroke>.stride == 40,
              [SwipeBonus.none, .term, .shorthand, .common, .personal].map({ $0.value })
                == [0, 0.15, 0.23, 0.24, 0.32] else { return false }
        for bucket in strokes {
            for stroke in bucket {
                let ys = stroke.text.utf8.compactMap { byte -> UInt8? in
                    guard (97...122).contains(byte) else { return nil }
                    return UInt8(Self.keys[Int(byte-97)].y-0.5)
                }
                guard stroke.top == ys.min(), stroke.bottom == ys.max() else { return false }
            }
        }
        return true
    }
    #endif

    // Check even uncommon spellings outside the visible suggestions.
    private func hasSpellingRival(_ a:[UInt8], except preview:String, budget:Int, source:String? = nil,
                                  mode:EditMode = .any, commonPeer:Bool = false) -> Bool {
        func rival(_ word:String) -> Bool {
            guard abs(a.count-word.utf8.count) <= budget, word != preview, word != source else { return false }
            if commonPeer && (word.utf8.count != a.count || (!common.contains(word) && personal[word] == nil)) {
                return false
            }
            // Compare in place. Materializing every competing word here
            // can allocate thousands of temporary arrays on Space.
            var text = word
            return text.withUTF8 { Self.nearbyEdits(a,$0,mode:mode,budget:budget) }
        }
        if personal.keys.contains(where:rival) { return true }
        // A substitution toggles at most two letter parities, an insertion
        // or deletion one, and a swap none. Ignore punctuation on both sides.
        // Passing this lower bound still requires the exact edit search.
        var bits:UInt32 = 0
        for byte in a where (97...122).contains(byte) { bits ^= 1 << (byte-97) }
        let limit = 2 * budget
        // Read the integer filter in place and fetch a spelling only
        // if the word can still be within the edit budget.
        @inline(__always) func passes(_ parity:UInt32) -> Bool {
            (bits ^ parity).nonzeroBitCount <= limit
        }
        func scan(_ bucket:[Stroke]) -> Bool {
            bucket.withUnsafeBufferPointer { entries in
                for i in entries.indices {
                    if passes(entries[i].parity) {
                        if rival(entries[i].text) { return true }
                    } else {
                        #if DUCKING_TEST_FIXTURES
                        precondition(!rival(entries[i].text), "Filtered a valid spelling rival")
                        #endif
                    }
                }
                return false
            }
        }
        let row = Int(a[0]-97)*26, col = Int(a[a.count-1]-97)
        for i in 0..<26 {
            if scan(strokes[row+i]) { return true }
            if i*26 != row && scan(strokes[i*26+col]) { return true }
        }
        if budget == 1 { return false }
        // Changing both ends spends one edit on each. Only the prefixes
        // reachable by a single initial edit can contain another reading.
        return Self.anyInitialEdit(a) { key in
            for item in completionsByStart[key] {
                let bucket = Int(item.bucket)
                guard bucket/26*26 != row, bucket%26 != col else { continue }
                let stroke = strokes[bucket][Int(item.index)]
                if passes(stroke.parity) {
                    if rival(stroke.text) { return true }
                } else {
                    #if DUCKING_TEST_FIXTURES
                    precondition(!rival(stroke.text), "Filtered a valid spelling rival")
                    #endif
                }
            }
            return false
        }
    }

    private func extendedCorrection(_ s:String, chars:[Character], previous:String,
                                    taps:[TouchProfile.Tap], profile:TouchProfile, memory:EditMemory?,
                                    next:String, model:SwipeDecision) -> String? {
        if let result = rankedCorrection(s,chars:chars,previous:previous,taps:taps,profile:profile,
                                         memory:memory,next:next,model:model) {
            return supportedInflection(s) ? nil : result
        }
        if let repair = neighboringSpelling(s) { return repair.automatic ? repair.word : nil }
        guard let match = doubleSlip(s), match.automatic else { return nil }
        // A repeated key can coincide with a perfectly centered tap on
        // another letter. Keep the same contact requirement as mixedFit
        // unless both edits are explained without a substitution.
        if chars.count == match.word.utf8.count+1, !Self.compoundFit(s,match.word),
           !Self.mixedFit(chars,match.word,taps:taps,profile:profile) { return nil }
        return match.word
    }

    private func rankedCorrection(_ s:String, chars:[Character], previous:String,
                                  taps:[TouchProfile.Tap], profile:TouchProfile, memory:EditMemory?,
                                  next:String, model:SwipeDecision) -> String? {
        var best = -Double.infinity, runner = best, winner:String?
        let candidates = tapCandidates(s,previous:previous,taps:taps,profile:profile)
        for (word,x) in candidates {
            guard x[4] <= 2.45, x[5] + x[6] >= 2, !Self.deliberateOnly.contains(word) else { continue }
            var score = model.score(x)
            if !next.isEmpty, recognizes(next) {
                let cues = tapEvidence(s,alternative:word,left:previous.lowercased(),right:next)
                score += min(1.2,max(-1.2,0.25*cues.next.gain+0.15*cues.middle.gain))
            }
            if let memory, memory.contains("accepted:"+s,word) { score += 1.6 }
            if score > best { runner = best; best = score; winner = word }
            else { runner = max(runner,score) }
        }
        guard let winner, best-runner >= 1.5 else { return nil }
        if best >= 6 { return winner }
        // Require agreement between the neural winner, the first suggestion,
        // and a unique structural explanation among the proposed alternatives.
        guard best >= 2, let first = candidates.first, first.0 == winner,
              first.1[0] == 0, first.1[3] == 2, chars.count >= 7,
              !candidates.dropFirst().contains(where:{ $0.1[3] < 2 || Self.compoundFit(s,$0.0) })
        else { return nil }
        let structural = Self.compoundFit(s,winner)
        guard structural || Self.mixedFit(chars,winner,taps:taps,profile:profile) else { return nil }
        let bounce = chars.last == chars[chars.count-2]
        let stem = bounce ? Array(chars.dropLast()) : chars
        let limit = bounce ? 1 : 2
        if bounce {
            let trimmed = String(stem)
            guard !recognizes(trimmed), !Self.shorthand.contains(trimmed), personal[trimmed] == nil,
                  Self.tapDistance(stem,Array(winner),limit:1) == 1 else { return nil }
        } else if best < (structural ? 4.5 : 3.5) { return nil }
        // Check outside the truncated suggestion strip too. After a final
        // repeated tap compare the stem against every one-edit competitor.
        var ambiguous = false
        tapWords(stem,limit:limit) { other in
            guard !ambiguous, other.text != winner, abs(other.letters.count-stem.count) <= limit,
                  bounce || (other.letters.first == stem.first && other.letters.last == stem.last)
            else { return }
            if Self.tapDistance(stem,other.letters,limit:limit) <= limit { ambiguous = true }
        }
        if ambiguous { return nil }
        return winner
    }

    // Score competing single edits only after a short, unknown spelling.
    // Reuse the two existing context encoders once across all candidates.
    private func shortTapFeatures(_ raw:[Character], left:String, taps:[TouchProfile.Tap],
                                  profile:TouchProfile, choices:[(Word,Double)]) -> [(String,[Double])] {
        guard !choices.isEmpty else { return [] }
        let state = language?.encode(previous:left,prefix:[left])
        let prior = language?.bridge?.context(left:left)
        let chat = conversation(left,prefix:[left])
        guard taps.count == raw.count else { return [] }
        let points = taps.map(\.point)
        func center(_ c:Character, _ i:Int) -> Point? {
            profile.center(c,fast:taps[i].fast,origin:taps[i].origin)
        }
        var rows = [(String,[Double])]()
        for (word,score) in choices {
            let w = word.letters, key = word.text
            guard w.allSatisfy({ Layout.centers[$0] != nil }) else { continue }
            let first = min(raw.count,w.count)
            let i = (0..<first).first { raw[$0] != w[$0] } ?? first
            guard raw.count != w.count || i < first else { continue }
            let swap = raw.count == w.count && raw[(i+1)...] != w[(i+1)...]
            let sub = raw.count == w.count && !swap
            let extra = raw.count > w.count
            let longer = extra ? raw : w
            let repeatKey = raw.count != w.count && i > 0 && longer[i-1] == longer[i]
            let pos = min(i,raw.count-1)
            let hit = points[pos]
            guard let home = center(raw[pos],pos) else { continue }
            let offset = hit.distance(home)
            let gap = sub ? hit.distance(center(w[pos],pos) ?? home) : 0
            var near = 0.0
            if extra {
                let before = i > 0 ? hit.distance(points[i-1]) : 10
                let after = i+1 < raw.count ? hit.distance(points[i+1]) : 10
                near = min(before,after)
            }
            let next = state.flatMap { language?.evidence(key,after:$0) }
            let bridge = prior.flatMap { language?.bridge?.evidence(key,after:$0) }
            let rank = recognized[key].map { log(50000.0/Double(Int($0)+1)) } ?? 0
            var x = [word.prior, rank, pairs[left]?[key] ?? 0, chat[key] ?? 0,
                     max(-6,min(6,next ?? 0)), next == nil ? 0:1,
                     max(-6,min(6,bridge ?? 0)), bridge == nil ? 0:1,
                     left.isEmpty ? 1:0, Double(raw.count), Double(w.count),
                     swap ? 1:0, sub ? 1:0, extra ? 1:0, repeatKey ? 1:0,
                     i == 0 ? 1:0, i+1 == longer.count ? 1:0]
            x += [min(1,offset),gap,sub ? gap-offset : 0,near,score]
            rows.append((key,x))
        }
        let compare = [0,1,2,4,6,21]
        var best = Array(repeating:-Double.infinity,count:compare.count)
        var second = best
        for (_,x) in rows {
            for (j,k) in compare.enumerated() {
                if x[k] > best[j] { second[j] = best[j]; best[j] = x[k] }
                else { second[j] = max(second[j],x[k]) }
            }
        }
        for r in rows.indices {
            rows[r].1.append(Double(min(6,rows.count)))
            for (j,k) in compare.enumerated() {
                let v = rows[r].1[k]
                let other = v == best[j] ? second[j] : best[j]
                rows[r].1.append(other.isFinite ? max(-6,min(6,v-other)) : 0)
            }
        }
        return rows
    }

    private func simpleCorrection(_ input: String, after previous: String, taps: [TouchProfile.Tap], profile: TouchProfile) -> String? {
        let s = input.lowercased(), chars = Array(s)
        guard (3...22).contains(chars.count), !Self.protectedCase(input), !recognizes(s),
              chars.allSatisfy({ Layout.centers[$0] != nil }) else { return nil }
        if Self.clippedNegatives.contains(s) { return nil }
        // Repeated letters can be expressive ("noooo", "heyyy").
        for i in 2..<chars.count {
            if chars[i] == chars[i-1] && chars[i] == chars[i-2] { return nil }
        }
        let context = pairs[previous.lowercased()] ?? [:]
        var best = -Double.infinity, runner = best, result: String?
        var choices = [(Word,Double)]()
        tapWords(chars,limit:1) { word in
            let w = word.letters
            guard w.count >= 2, Self.tapDistance(chars,w,limit:1) == 1, known.contains(word.text) else { return }
            let pair = context[word.text] ?? 0
            var score = word.prior*0.19 + min(pair,5)*0.44
            if chars.count == w.count {
                let diff = chars.indices.filter { chars[$0] != w[$0] }
                if diff.count == 2 { score += 1.55 }
                else if let i = diff.first, let a = Layout.centers[chars[i]], let b = Layout.centers[w[i]] {
                    guard a.distance(b) <= 1.35 else { return }
                    score += 0.82
                    if taps.count == chars.count, let center = profile.center(w[i],fast:taps[i].fast,origin:taps[i].origin) {
                        score += max(-0.6,min(0.9,(0.87-center.distance(taps[i].point))*2))
                    }
                } else { return }
            } else {
                guard chars.count >= 4 else { return }
                score += 0.55
            }
            if chars.count <= 5 { choices.append((word,score)) }
            if score > best {
                runner = best
                best = score
                result = word.text
            } else { runner = max(runner,score) }
        }
        #if EXPORT_SHORT_TAPS
        for (word,x) in shortTapFeatures(chars,left:previous.lowercased(),taps:taps,profile:profile,choices:choices) {
            print("candidate",word,x.map{String($0)}.joined(separator:","))
        }
        #endif
        let direct = best >= 1.55 && best-runner >= 0.48 ? result : nil
        guard let model = language?.shortTaps, !choices.isEmpty, taps.count == chars.count else { return direct }
        let rows = shortTapFeatures(chars,left:previous.lowercased(),taps:taps,profile:profile,choices:choices)
        var top = -Double.infinity, next = top
        var originalScore:Double?, candidate:(String,[Double])?
        for row in rows {
            let score = model.score(row.1)
            if row.0 == direct { originalScore = score }
            if score > top {
                next = top
                top = score
                candidate = row
            } else { next = max(next,score) }
        }
        // A very weak reading is better left for explicit selection.
        let fallback = (originalScore ?? 0) < -0.5 ? nil : direct
        guard let (word,x) = candidate, word != direct, input == s, top-next >= 2,
              ordinaryTapWord(word), !Self.shorthand.contains(word), !Self.deliberateOnly.contains(word),
              !Self.fragments.contains(word), personal[word] == nil else { return fallback }
        // Do not reinterpret an attested abbreviation, or call a
        // repeated key a substitution when removing it gives a word.
        if direct == nil, language?.spelling?.attested(s) == true { return nil }
        if x[12] == 1 {
            for i in 1..<chars.count where chars[i] == chars[i-1] {
                var reduced = chars
                reduced.remove(at:i)
                if recognizes(String(reduced)) { return fallback }
            }
        }
        // A high isolated score is insufficient for a new edit. Require
        // agreement from a preceding pair or one of the language models.
        let supported = !previous.isEmpty && (x[2] > 0 || max(x[4],x[6]) >= 1)
        guard supported else { return fallback }
        let edge = x[12] == 1 && x[19] < 0.38
        if direct != nil, top >= 2.5 { return word }
        if top >= (edge ? 3.5 : 4) { return word }
        return fallback
    }
}

// Candidate geometry only. No character identities, word frequencies,
// document text or user history are inputs to this network.
private enum GestureRanker {
    // 34 features → 12 ReLU neurons → one logit. The final two numbers
    // in each row are the neuron bias and its output weight.
    // Training data and regeneration instructions in Benchmarks/Human/README.md.
    private static let weights:[[Double]] = [
        [0.2923858,1.349446,-0.2807992,0.1132091,-0.1060779,0.9855459,0.1856035,1.476649,0.1714486,1.952814,0.6985571,-0.0518225,0.9965904,-0.05669212,0.7163737,0.7021594,-0.2144768,0.4506893,-0.002964644,-2.901259,0.5884674,0.1430623,0.2100454,-0.2272852,-0.1206501,-0.07659623,0.1980987,-0.5619326,0.8593123,-0.844032,-1.128966,1.059528,-2.344199,0.2278548,0.8009033,1.313103],
        [-0.1979292,-0.2398949,-1.223613,-0.07140978,0.2408539,-0.03844125,0.1960496,-0.1401362,-0.06373747,1.00252,-2.184406,-1.059004,-0.1298204,-0.1730409,1.604272,-0.06410191,0.07596913,-0.032886,0.2675799,1.829528,0.01054508,-0.2865609,-0.1970406,0.01164188,0.9341951,0.143364,0.2852629,0.8695262,-0.93963,0.5262302,-0.5446522,-0.1879712,-1.188834,-0.6820477,0.9107065,1.542261],
        [-0.5619364,0.1634498,-0.1494923,-0.1281815,-0.05679189,0.01341441,0.7135975,0.5924518,-0.1519679,-2.712169,0.6115391,1.419866,0.9007503,-0.009815829,0.3116872,-1.337599,-0.6098639,-0.5383469,-0.03928763,2.213618,-0.1215549,0.8423407,0.175367,-0.003678173,-0.1453116,0.3383645,0.7800213,0.3604916,-3.00565,-0.4195067,2.413571,-1.935985,3.392372,-0.4284911,-1.09229,1.797666],
        [0.05437079,0.07565267,0.2488933,0.05516933,0.1491569,-0.1875701,-1.799502,0.2611021,0.07753135,1.294427,1.112052,-0.4480761,-0.5213112,0.0485457,1.769051,0.01097089,0.2208513,-0.05701189,-0.5999435,2.303793,0.04848981,-0.4944312,0.3371729,0.5759764,0.07950167,0.1724061,1.113185,0.9871589,-2.026627,0.06112455,0.5790011,0.2261563,2.278418,0.9832185,-5.339899,-1.813443],
        [-0.8827923,0.3108941,-0.05713092,0.2318674,-0.1016518,1.258866,1.373425,1.086458,-0.5503792,-0.166744,-3.896327,-1.254161,-0.4802716,0.505656,0.3457524,0.5345764,-0.9270297,0.1413468,0.1022001,-0.3427608,0.2730281,0.3805765,0.3414964,-0.09550332,0.710268,0.3229229,-0.2052567,-1.06347,2.360857,0.6039261,1.072338,0.9546075,-1.599632,0.4652684,-0.7244006,-1.289076],
        [-0.6981671,0.1078968,-0.02916582,-0.4259502,0.06617438,3.70168,0.8604474,-0.3657419,0.05829629,-1.58872,-1.826931,1.414543,-0.1382662,-0.1268028,-3.443545,-0.3860042,0.1393752,0.2120683,-0.2189949,2.657459,-0.06959324,0.1120806,0.2899153,0.02225733,-0.4871273,-0.03141358,0.1954504,-0.128783,3.313542,0.2903625,-2.009008,0.09948511,-1.755902,-0.5882456,4.491206,1.431502],
        [0.04382964,-0.1206028,-0.4514404,0.1874469,0.2026051,0.4916285,1.663968,-0.7570698,-0.1620899,-0.09883508,-1.19459,-0.1522946,-0.5175702,-0.009197717,1.290818,-0.6421334,-0.04144441,0.1037259,0.1695,-0.933493,-0.2779907,0.04512737,-0.2285578,0.3238284,-0.1639511,0.4032224,0.5530842,0.6674346,2.118259,-0.1651661,-2.174567,0.5763844,-1.455236,0.8845413,-0.8478795,1.34713],
        [0.1253603,-0.7742135,0.3829339,-0.1711487,0.001918196,-0.9125325,-1.064135,0.1693958,0.1678342,0.585869,0.03673003,-0.2770216,-0.237466,-0.1465577,1.931769,1.457894,0.2252621,0.04218074,-0.1317896,-0.5521607,0.03621055,2.489173,-0.2046722,-3.245436,-0.1005808,0.4036918,-0.1027017,0.9594783,-0.1653453,-0.1961677,0.6784279,-0.5575448,0.9063938,-0.1843039,-1.420953,-1.246639],
        [-0.4155006,0.2042339,0.224608,-0.684949,-0.03025454,-0.1211327,-0.1992949,0.3224398,-0.1815218,-1.70778,0.3251074,0.7863538,0.9256036,-0.1839318,-1.698596,-0.7983923,-0.01894059,0.3770701,-0.2997443,1.510091,-0.2461765,0.2549543,-0.1756887,-0.4607487,0.7346431,-0.03512391,0.06333027,0.1043908,3.303606,-0.08171703,0.3505948,0.06839669,-0.557918,-0.1128755,2.507628,1.305851],
        [-1.391303,0.2735124,-0.272955,-0.1914925,9.540873e-05,-1.402055,1.170435,-0.303987,-0.5670344,-2.021739,0.4586664,0.8721014,-1.012469,-0.09031997,-0.7919616,0.04409603,0.09085996,-0.3940126,-0.06626463,3.396966,-0.174737,0.09507287,-0.1284482,-0.2806539,0.4051561,0.3936992,0.09875829,-1.404053,-2.557637,0.03310323,0.5275839,-1.094156,-1.197198,-0.09335323,5.747428,1.09599],
        [-0.07676203,-0.6130456,-0.6322972,-0.2128196,0.2179674,3.203702,-0.01480322,0.4492718,-0.7254686,-1.469132,1.052852,-0.7667046,-0.6074921,0.1616591,-2.441323,0.1099318,-0.3211499,0.3747872,-0.2691772,-1.147496,0.00536178,0.02857887,0.3148806,0.1810695,-0.7909539,0.08541882,-0.004661893,0.5186055,0.8553968,-0.1671824,-0.07780377,0.9218006,-0.2932351,0.7508597,2.59307,1.462804],
        [-0.3255748,-1.474466,0.009628393,0.1773844,-0.01609716,-2.162084,1.169969,-0.6853757,-0.4380444,-0.6492399,1.121199,1.093105,0.5808532,-0.2327497,3.345103,-2.162709,-0.3300582,-0.6420502,-0.3203282,1.17932,0.4784193,0.04341363,0.4579026,0.2039771,0.3740546,1.397021,0.2385592,1.763426,-4.154167,0.3363823,0.5367685,-0.1241491,-0.8058168,-0.1668434,0.7702089,1.155128],
    ]

    static func score(_ values:[Double]) -> Double {
        var logit = 0.0
        for row in weights {
            var sum = row[34]
            for i in values.indices { sum += row[i]*values[i] }
            logit += max(0,sum)*row[35]
        }
        return logit
    }

    static func features(_ trail:[Point],points:[Point],keys:[Point],length:Double,fit:Double) -> [Double] {
        var path = [Point]()
        for k in keys where k != path.last { path.append(k) }
        let start = trail[0].distance(path[0])
        let end = trail[23].distance(path.last!)
        var values = [start,end,min(6,fit),Double(path.count),length]
        // Model both precise turns and a thumb that cuts across a corner.
        // Compare arc-length samples and their tangents, then remove the
        // global displacement to measure shape independent of thumb offset.
        var corners = path
        for radius in [0.0,0.14,0.29] {
            if path.count > 2 && radius > 0 {
                for j in 1..<(path.count-1) {
                    let a = path[j-1], b = path[j], c = path[j+1]
                    corners[j] = Point(b.x+radius*(a.x+c.x-2*b.x),b.y+radius*(a.y+c.y-2*b.y))
                }
            }
            let sample = Predictor.sample(corners)
            var sx = 0.0, sy = 0.0, square = 0.0, peak = 0.0, tangent = 0.0, span = 0.0
            for j in 0..<24 {
                let x = sample[j].x-trail[j].x, y = sample[j].y-trail[j].y
                sx += x
                sy += y
                square += x*x+y*y
                peak = max(peak,x*x+y*y)
                if j > 0 {
                    let dx = sample[j].x-sample[j-1].x, dy = sample[j].y-sample[j-1].y
                    let tx = trail[j].x-trail[j-1].x, ty = trail[j].y-trail[j-1].y
                    tangent += ((dx-tx)*(dx-tx)+(dy-ty)*(dy-ty)).squareRoot()
                    span += (dx*dx+dy*dy).squareRoot()
                }
            }
            values.append(abs(span-length)/max(1,length))
            values.append((square/24).squareRoot())
            values.append(max(0,square/24-(sx*sx+sy*sy)/576).squareRoot())
            values.append(peak.squareRoot())
            values.append(tangent/max(1,length))
        }
        // A thumb can pass through the intended final key before lifting.
        // Distinguish an overshoot from an equally distant sideways miss.
        func along(_ point:Point,_ key:Point,_ neighbor:Point) -> Double {
            let dx = key.x-neighbor.x, dy = key.y-neighbor.y
            return ((point.x-key.x)*dx+(point.y-key.y)*dy)/max(1,key.distance(neighbor))
        }
        let first = path[0], last = path[path.count-1]
        values += [trail[0].x-first.x, trail[0].y-first.y, trail[23].x-last.x, trail[23].y-last.y]
        values.append(along(trail[0],first,path[min(1,path.count-1)]))
        values.append(along(trail[23],last,path[max(0,path.count-2)]))
        values.append(trail.prefix(6).map { first.distance($0) }.min()!)
        values.append(trail.suffix(6).map { last.distance($0) }.min()!)
        // A shape can have plausible endpoints yet skip a defining turn.
        var total = 0.0, worst = 0.0
        for key in path {
            var nearest = Double.infinity
            for point in trail {
                let dx = point.x-key.x, dy = point.y-key.y
                nearest = min(nearest,dx*dx+dy*dy)
            }
            total += nearest.squareRoot()
            worst = max(worst,nearest)
        }
        values += [total/Double(path.count),worst.squareRoot()]
        // Equal-distance samples discard the pauses around turns. Sample
        // the original touch stream at fixed fractions too. Compare it to
        // motion between successive keys, with some tolerance for tempo.
        var fixed = 0.0, flexible = 0.0, nearestKey = 0.0, rhythm = 0.0
        for i in 1..<12 {
            let index = (i*(points.count-1)+6)/12
            let point = points[index]
            let phase = Double(i*(path.count-1))/12
            let j = Int(phase)
            let a = path[j], b = path[min(j+1,path.count-1)]
            let t = phase-Double(j)
            let desired = Point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
            let miss = point.distance(desired)
            fixed += miss
            let earlier = points[max(0,index-points.count/10)]
            let later = points[min(points.count-1,index+points.count/10)]
            flexible += min(miss,earlier.distance(desired),later.distance(desired))
            nearestKey += min(point.distance(a),point.distance(b))
            rhythm += point.distance(trail[i*2])
        }
        values += [fixed/11,flexible/11,nearestKey/11,rhythm/11]
        return values
    }
}

// Use event order for the whole word. A swipe tends to slow at a key
// and accelerate between letters, even if a turn is barely visible.
private enum TimingRanker {
    // Training/timing.py, from the public training split and simulated swipes.
    private static let weights: [[Double]] = [
        [-0.4660315,0.5511143,0.2894336,0.0802601,-0.01793628,-1.120816,0.8618445,-0.5213364,0.1162633,0.1122957,1.402102,-0.06796236,0.4063635,-0.2161234,-0.13156,-1.717863,-0.4485369,0.04932172,-0.207778,-0.4905868,0.1159432,-0.1954927,-0.181622,0.215921,-0.4155736,-0.8617605,-0.8193888,-0.2924419,-0.6970286,-0.6090568,0.1591016,0.3071432,-1.305797,-0.8574121,0.001097488,-0.005841827,-0.4770786,0.253593,0.01859715,0.1757804,-0.6982175,0.4251495,-0.3282337,-0.3961262,3.080507,0.009818522,0.02138072,-0.008817406,0.169333,0.1522255,0.5872648,-1.465078,0.04277346,0.3178487,0.1886738,-0.3259964,0.510495,-0.2375761,-0.05363216,0.06038395,0.2377413,0.007033935,-1.925328,0.3575397,-1.11759,0.7661567,-0.557848,-0.25724,-0.3305787,0.7390346,0.1804386,-0.1664841,3.6443,0.7953241],
        [-1.250696,0.0864723,0.08093359,0.1256845,0.0306539,-1.175666,-1.39846,0.9879936,-0.4559924,0.4469831,0.4670775,-1.145735,-0.07185782,0.09464425,0.99591,0.3911554,-0.1081709,-0.1559703,0.150848,0.7356463,0.145752,0.7114831,0.1771411,0.5018187,0.1759719,-0.3603766,0.06514664,0.05115557,-1.204197,-0.4241652,0.01477415,-0.19616,-0.8892132,-0.5761511,0.1295681,0.1484698,-0.1389371,-1.48928,-0.06946551,-0.2808454,-0.1984547,2.095659,0.2502447,-0.1787234,-0.5207317,-0.1340612,-0.0909364,-0.001286303,0.09538946,0.09093458,-0.1568584,0.01042515,-0.03037633,0.09282049,-0.2879835,-0.7428737,-1.924925,-0.0854702,0.2500022,0.07338879,0.1500809,-0.01219276,-7.525395,1.009414,1.922637,0.2677021,-0.05526609,0.522787,-0.05348637,-0.4524443,0.2412975,-0.1328146,0.05222721,-1.037685],
        [-0.7988723,-1.05475,-0.4909109,-0.2252948,-0.06109065,-1.132574,0.3808521,0.3305343,-0.2766336,-0.4163337,1.590212,-0.2468195,-0.2316826,0.4315262,0.4955286,1.439308,-0.2331877,-0.1902241,0.05861667,-0.2480345,-0.4553139,0.1660952,-0.3118234,0.7559003,-0.2878621,0.7135119,0.6256533,0.591079,0.1107475,-1.318731,-0.3981839,0.7743421,-0.2510951,0.5475787,-0.02925614,0.06352614,-0.1070963,3.007518,-0.5799179,0.008302355,-0.3654787,0.4901257,-0.4386049,2.055603,1.445943,-0.01740265,-0.1057595,-0.02648111,0.1909881,0.3166868,-0.4498647,-0.06254274,-0.01428531,0.06649565,0.2396681,-0.4951562,-0.6790754,-0.04078682,0.1480551,-0.2064396,-0.3961609,0.0130151,0.7800405,2.162774,0.5419829,0.04420115,0.2233008,-0.3513969,2.28044,0.5604171,-0.1411672,0.7166526,-2.003126,0.9714028],
        [1.300002,-0.04811649,-0.1028845,0.07195622,0.01953626,0.2675473,0.3123961,0.223685,-0.3985814,0.2212821,-1.866144,1.14759,0.08123811,0.1660145,0.08363032,-0.6075292,0.217684,0.2092562,-0.0212135,-0.5250647,0.02811132,0.2674188,0.1698773,0.1679085,0.9059077,0.1656584,0.1133637,-0.08681666,-0.1551854,0.1665562,0.7195064,1.001627,-0.3450959,-0.9913093,-0.04152576,0.2742454,-0.1079992,-3.782458,0.009421622,0.03824528,-0.4185592,-0.9883496,-0.128316,1.706546,2.535248,0.03166241,-0.1387039,-0.009069363,0.2281703,-1.03449,0.4601818,0.2945212,0.2028187,-0.05369344,-0.1677743,-0.5122873,1.466875,0.2608417,-0.05051488,-0.09782591,0.4106854,-0.01944997,1.41976,0.3614362,0.7762969,0.0335563,0.03532955,0.7637066,-0.2406913,-0.1979014,0.09498994,0.3075506,-2.501717,-0.8380486],
        [-0.4731332,-0.9811456,0.6899616,0.1382702,0.03073733,0.2375979,0.6514723,-0.7819073,-0.1882477,-1.665438,-1.769507,0.2036708,-0.1879425,0.1578807,-0.5640747,-0.5924477,0.0005687559,-0.4284738,0.08996677,0.5704502,-0.3134324,0.3276686,0.05283387,0.1932017,0.5893183,1.249732,0.5112283,-0.2729995,2.227331,-0.04064571,0.3776146,0.1027257,-1.308198,0.3275182,0.08688289,-0.01951766,-0.1536436,2.343501,0.1620465,0.177348,0.1558675,0.4593252,-0.1227326,-7.729088,-1.969395,0.05915756,-0.05988519,0.03167249,0.1907875,-0.03625995,0.0512469,-0.1106731,-0.04762198,0.03627208,0.419511,1.08758,-0.4286598,0.6927672,0.1748187,0.03392043,-0.4255022,-0.002206535,-0.4142237,1.026701,-4.270047,-0.8700274,-0.6644593,-0.6484524,0.3321718,1.359225,-0.2502518,0.5830521,2.468248,1.142623],
        [-0.3643558,0.6771379,-0.2432593,0.2253373,0.009725068,0.8001342,1.27448,0.1263488,-0.04611301,2.466738,2.097271,-0.2360844,-0.232896,-0.3060987,0.9410046,-0.1238508,0.3937823,0.06935423,-0.01879754,0.635844,0.05869046,0.400572,-0.02555857,-0.5716029,-0.2546065,0.3566839,0.1205948,-0.393068,-1.401536,0.2377645,0.6608289,-0.5253788,0.7888742,0.2544333,-0.09684196,0.06001677,0.2724374,-0.1586252,-0.199578,-0.19137,-0.4720019,-2.754972,0.3767014,-3.517573,1.125703,0.1001809,0.06033712,0.0008763683,0.1662205,-0.8440631,-0.438575,-0.03750139,-0.1553173,-0.1119627,0.407518,-0.2893319,-0.1370067,-0.319887,-0.211943,-0.0502979,-0.5409686,0.003872331,-0.0671971,-0.1828376,-2.501549,-1.009075,1.182118,0.207801,-1.387791,-0.8743369,0.4100243,0.1427204,-0.8779109,1.028021],
        [-1.180652,-1.306101,-0.2583818,0.009340862,-0.01187605,-0.4671647,-1.048736,0.5093309,-0.1236582,0.2654544,-1.616952,0.4481205,1.373032,0.3739708,-1.471704,-0.9837093,0.1396624,0.4688174,-0.1769887,0.08062507,0.08841348,0.3589524,-0.2730419,0.02959633,-1.118919,-0.8693397,-1.485453,-1.494349,1.575742,-0.5462163,-0.02997654,0.3212662,-0.8299473,0.2379755,-0.0421792,-0.2267305,0.03188327,-3.95068,-0.01220942,0.1749734,-0.1109533,2.443555,-0.09901748,0.7706429,0.3200923,0.005376121,0.07807697,0.03781412,-0.01331714,-0.8754314,-0.5440494,-0.3571242,0.08582802,-0.1839296,-0.03426328,0.2011358,0.1404704,-0.2029395,0.1355014,-0.1610589,0.1363523,-0.01030451,1.536203,2.468651,1.620315,0.9099148,-0.6573171,0.5539012,-0.06363802,-0.4045337,-0.6749365,0.09810814,1.617155,-0.9146861],
        [-0.2700645,-0.01715143,0.3560402,0.2068012,0.01308266,-1.724193,0.7171997,-0.3106873,-0.02030335,0.4813839,-1.080137,-0.1929496,-0.8080072,0.1978208,-1.857456,-1.048571,0.219552,-0.04628298,-0.153613,1.59453,-0.6769891,0.02247315,-0.2024559,-0.3166469,-0.5282356,0.1684914,-0.02558816,0.007328316,0.7958492,-0.3967123,-0.1612993,1.465289,-0.3559528,-0.2810598,-0.08830226,0.02935248,-0.09950018,-0.08799151,0.1576376,-0.09954103,0.9421696,0.002714882,0.5089003,3.862611,-0.3602099,-0.06703218,-0.0633749,-0.03204934,0.1555384,0.1677107,0.3015592,0.5288822,-0.05835303,0.1766357,0.03567745,-0.2109769,0.3111959,0.9914928,-0.009689065,-0.011824,-0.9880229,0.004693131,1.85754,0.7048864,-1.535957,1.724629,0.9032953,-0.617299,-0.131403,0.5039471,0.4755768,-0.2296017,-3.334039,0.860131],
        [0.7887425,-0.461027,0.06649004,0.192146,0.05981117,3.104361,0.6070907,-0.5493424,0.3329015,-0.2976694,1.034152,0.4487514,0.04350003,0.02984476,-0.2994372,0.2735552,0.187883,0.09680075,-0.03448764,0.9700848,0.3927946,-0.8602704,-0.00349651,-0.1003563,-0.3652563,0.8420567,-0.6082218,0.7406739,1.907288,0.2045289,0.274794,0.1749285,0.2807704,0.2736062,0.06337785,-0.04709329,0.1021046,-2.059866,-0.2558734,-0.04139947,0.2078871,1.98068,0.09596172,7.106079,-2.284681,-0.08323683,-0.2107415,0.0340124,0.2743585,-0.2019739,1.041602,0.446644,0.03429995,0.2653393,0.1818128,-0.07392476,-0.5241522,-0.5400962,0.1518996,-0.2371768,-0.1566324,-0.01105331,-0.9827968,-1.302072,-4.154897,-0.5202677,-0.6338775,-0.5509261,-0.1214479,1.215599,-0.5136431,0.2549972,-2.54419,1.08693],
        [1.505531,-0.1757417,-0.06019191,-0.1216793,-0.01686456,-1.807576,0.1434722,0.8561918,0.02019695,0.4000102,-2.458425,-0.4598619,0.2429519,-0.05837903,0.3595145,-2.520824,-0.1157736,0.3226577,0.01492719,-1.126035,-0.899459,0.1208954,-0.3906593,-0.8841645,-0.02702796,-0.2633774,1.389348,0.4767769,-0.4942494,-0.3418434,-0.3076247,-0.3733101,-0.3194736,0.3248501,-0.007032955,-0.1054755,-0.12556,-0.8092029,-0.216996,-0.306161,0.3442279,-0.7641535,-0.4729659,-1.455996,1.580044,-0.1646104,-0.08668734,-0.01247802,-0.3521797,-0.2924852,0.7651295,-0.2167417,-0.06573717,0.1822825,-0.2396187,0.8977494,-0.45552,-0.7369968,-0.1604503,-0.1454028,-0.1581655,-0.02641535,-3.689377,0.8974769,2.251053,0.07044793,-0.2956889,0.2983692,-0.4017066,0.3377878,-0.4081752,0.04271585,7.342539,-0.910455],
        [-0.278014,-0.7293349,-0.03200922,-0.1041977,-0.01698503,-0.5249064,-0.6643706,-0.4106433,-0.1835686,-0.5963898,-2.605348,-0.2733594,0.565665,-0.2567209,-0.004565223,-0.3654921,-0.2252458,-0.08981402,0.004800374,-0.8987637,0.5708828,0.5471527,0.8760551,0.1872988,0.578892,0.7984311,0.3593719,-0.7563943,2.594065,-0.2520928,0.0222934,0.8548697,-0.3518911,0.09695791,0.0005877604,-0.02506701,0.3971699,-2.829929,-0.3352217,-0.2135635,-0.09149337,-0.8019754,-0.5375708,-0.3402262,1.709909,0.06425348,0.1264239,0.01013301,0.02663425,0.3680516,0.07088642,-0.3408358,0.1033625,-0.1934743,0.3406103,-0.8730418,-1.055938,-1.367027,0.3168977,0.1795624,-0.3982222,0.002650921,-0.4435081,0.9978508,-1.238363,1.089231,-0.06140503,-0.3429222,-0.04050903,1.418512,0.01449016,0.2355773,4.312491,0.7324091],
        [0.5277092,0.4693452,-0.1040215,0.1370006,0.02716989,2.853667,0.5218206,-0.9899296,-0.08268463,-1.681353,0.4835554,0.6880843,-1.061123,0.177615,-1.578814,1.451569,0.2387596,0.09307703,0.1789326,0.136793,-1.006064,-0.5151372,-0.5705692,-0.5382173,0.9409687,-0.7453203,0.9265417,0.5530623,-1.092228,0.1161371,0.1204489,-0.2757491,-1.241209,-0.2593101,0.01477817,-0.01170199,0.0811089,0.8810329,0.4009533,0.05854434,0.1512124,0.4340241,-0.9726543,1.144265,2.246214,0.06439448,-0.08760412,-0.01470301,0.1999401,-0.577767,0.2675658,-0.01194286,-0.1689803,0.03904283,0.2105061,-0.1781681,-0.6080574,-0.7212881,-0.2846597,0.2699079,-0.3375164,-0.002938994,0.7715145,0.2890603,-4.163407,-0.8892259,-0.3218838,-0.3013329,-0.2415849,0.6107749,0.2589188,0.6323636,3.95872,1.005724],
        [-0.3130611,0.1521336,-0.1917911,0.01163751,0.001172282,0.2383551,-0.2718607,0.6658658,0.1063678,-0.4725649,-0.2767916,0.1194545,-0.09850669,-0.1139647,-0.1633328,-0.6862027,0.267642,-0.2138866,0.1799555,-1.600657,-0.3667298,-0.2954784,-0.3884878,0.4841963,1.415455,0.3183037,-1.337068,-0.8144929,0.4205096,0.4999052,-0.4867476,0.2456885,-1.125266,0.1956823,0.03501822,-0.1682322,0.02966933,-1.29589,0.2117855,-0.170339,0.1211645,1.562054,0.8380178,1.940811,-1.728497,-0.1815388,0.001423941,0.04694926,0.079746,0.3961962,-1.439128,-0.3499303,-0.01572989,-0.08857057,-0.2326854,0.01796942,0.05090184,0.1642922,-0.06285249,-0.06167844,0.3619779,0.005562121,1.11152,2.371882,1.100061,1.056539,-0.01430569,0.03653312,0.475157,1.24212,0.1110548,-0.1163747,-2.983112,-0.8130932],
        [-0.3796182,0.7590115,-0.4927379,0.1223358,0.02245698,0.1221755,0.05765927,0.6885923,0.03068547,0.3398473,0.1735733,-0.7061551,0.239957,-0.1473443,-0.5694789,-0.1812651,0.03091289,0.5598102,0.09712745,-0.7953683,0.01716397,-0.3284613,0.09305797,-0.1656344,-0.1572199,0.09386972,-0.05042502,0.8405483,1.204483,1.380597,-0.1198355,-0.05805742,0.1999297,0.01968495,-0.05783115,0.1579184,0.4500113,0.4830737,0.003779992,-0.005870616,0.003268263,-0.1722389,0.2597099,2.908289,0.4235271,-0.1016622,0.0301531,-0.004134373,-0.2185105,-0.8121541,-0.375442,0.08687895,-0.1792951,-0.04063437,0.1407694,-0.3837,0.5489977,0.3895708,0.2886027,-0.1192459,0.1491513,-0.0008139146,-0.5277972,0.5355839,0.5195488,0.5074758,-0.1651349,0.2945613,0.1343133,0.1669831,-0.04135674,0.2108798,-3.377197,-0.7186838],
        [-0.4372967,-0.2916959,0.02781687,-0.003936173,0.01226264,4.520955,0.1774409,0.5059243,0.3621615,0.7891116,-0.7133773,-0.06357975,0.789125,-0.1335456,-0.3967713,-0.7500016,-0.3980646,0.3696739,0.005659541,0.560561,-0.4582817,-0.1245038,0.4834709,-0.08804716,-1.177423,0.1242474,0.4079895,0.4109324,0.6665226,0.3528966,-0.01155139,0.2110619,-1.241605,0.07683057,0.03995623,-0.1147853,-0.1321098,-0.640435,-0.06700775,-0.003285532,0.118364,1.183539,0.4949075,-1.273243,1.512805,-0.05777174,-0.04696851,0.0415008,-0.08763663,0.158451,0.6103927,0.3686906,-0.1837355,0.005905619,-0.2169313,-0.425396,-0.436783,0.7217423,-0.279381,-0.07159248,-0.3797377,0.00188525,1.018047,2.209642,1.725582,0.6547904,-0.269375,0.249025,0.2128615,0.463129,0.1395022,-0.1284322,-5.025958,-0.8017559],
        [-0.3761316,-0.1483039,-0.2762472,-0.09038837,-0.04087594,1.059585,-0.2989203,1.13581,0.2354478,1.026204,0.9526906,-0.3760585,0.834487,-0.004742506,1.521813,-0.97714,0.1782148,-0.1052963,0.03590496,-0.3332002,-0.5214518,0.3856971,0.1771556,-0.146672,0.4359845,-0.2279485,0.2485335,-1.119212,-0.5239655,0.2979925,0.1671088,1.027413,0.5548773,-0.8879115,0.1574351,-0.04356471,-0.212407,-4.679676,0.372959,0.302978,0.7318889,0.253993,-0.1356788,4.454047,-1.599771,0.1095942,0.1180664,-0.03286515,0.1218947,-0.47778,-1.445097,0.6941188,0.1751667,-0.1671818,-0.158495,-0.5071434,0.3391008,-0.806308,0.1396276,0.01280875,-0.312918,0.002005954,0.9645405,1.742563,1.121555,0.078045,-0.02582092,-0.2263434,0.6778333,-0.4887545,-0.1772371,0.2514582,-3.172057,0.878891],
        [-0.3502583,-0.0769533,0.3198814,-0.1212832,-0.005246722,2.045637,-0.5375814,-0.056855,0.07441069,0.6444384,0.8132874,0.8161775,0.4857268,0.3079041,0.4406032,0.6081935,0.147255,-0.1152009,0.1492094,0.6257177,-0.2937886,-0.7849989,-0.1120229,-0.4607783,-0.5387367,-0.02336946,-0.06365299,-0.6002745,1.676879,-0.8413369,-0.3644197,-0.6776768,0.7124551,-0.4664716,-0.0423085,-0.3786112,0.04776968,0.6902368,-0.4379958,-0.04432702,-0.4529892,0.9412037,0.2579796,9.775418,-1.358543,0.05290518,-0.0401024,-0.01536,-0.09152587,0.08628353,0.2497579,-0.05680241,0.03833347,-0.07244645,-0.05324432,0.766226,0.8241247,0.2732689,-0.3439771,-0.009467967,-0.09895829,0.003972561,-0.4674153,0.4857608,1.219769,1.531,-0.0518698,-0.02720065,-0.5066726,-0.7140581,0.2732293,-0.3517316,-4.125094,-0.8469404],
        [-1.314559,-0.3503729,-0.07328883,-0.2064627,-0.0591029,-0.4634392,-0.04797534,0.4201905,-0.2567183,-0.4161687,1.071398,0.1442238,1.418843,0.009826868,2.187639,-2.648722,-0.06716094,0.1461726,-0.1763667,-0.3449811,0.7249223,0.2489857,0.001513329,0.1637308,0.3666744,-0.7800012,-1.141277,-0.9453937,-2.088525,0.5479577,0.1376362,0.7603509,1.134484,-0.09758293,0.04747722,0.1870141,0.03719452,-0.4105478,0.1606427,-0.3129323,-0.5636009,-1.619143,0.6746728,1.315184,-0.001437426,0.1432555,0.0260876,0.001563056,0.2366885,0.4183052,-0.740669,-0.6193727,0.2732019,-0.4288692,0.2826307,0.6464733,0.9949798,0.2839648,0.05859804,-0.2009946,-0.2242938,0.02546634,-0.6603478,-0.3137948,-0.1329137,-0.2611526,-0.03473609,-0.03799491,1.201198,0.600336,-0.5457838,0.9270448,-0.3135445,1.160333],
        [1.227323,-0.06648538,-0.003575876,-0.4355539,0.02740502,-0.9480332,0.4573711,-0.5841031,0.1958339,1.429212,2.685888,-0.8132804,-0.7247602,0.08940997,1.607387,0.6411881,0.2710361,-0.2446147,0.007853845,-1.927521,0.5278727,-0.17616,-0.2648484,0.2128651,-0.9163787,-0.6891691,0.4138044,0.4847582,-0.4787373,-0.07266397,0.06816767,0.7990852,1.377834,-0.8039865,-0.1045609,0.1429259,-0.2199126,3.629173,-0.2824176,-0.09333357,0.7874713,-1.304407,-0.2728168,-2.398927,-0.7813846,0.02966788,-0.3313127,-0.009776698,-0.2387318,-0.4379105,0.378292,0.3833285,-0.2633492,-0.04767261,-0.3240024,-0.5100464,-1.268904,0.8328309,-0.01780183,0.0552786,0.206767,-0.003063517,3.984187,-4.545219,1.45227,0.2658385,0.5511953,0.1395414,-1.21822,-0.2815163,0.04796337,-0.6531074,4.995065,-1.12889],
        [0.8266832,-1.130728,-0.2578102,0.0420628,0.01386431,-0.48337,-0.1355352,0.6638609,0.03283123,0.2295252,-2.116627,-0.3852999,-0.5775634,0.008274447,-0.9989964,0.5039651,-0.05938063,-0.01774789,-0.0638354,-0.1477941,-0.1214924,-0.2592114,-0.2296024,-0.234645,-1.048423,0.02585385,1.60798,0.7650419,0.4908805,-0.2486235,-0.4972688,-0.2935476,1.345969,0.1695158,-0.007624308,-0.1373718,0.1802328,-1.06894,-0.1564331,0.02580158,0.2853967,-0.1337922,0.02720298,-1.862532,0.631382,0.0523466,0.02485841,0.00756998,0.06489614,-0.9548199,0.9679853,0.3857731,0.04142389,0.08129836,0.2367145,0.9388647,1.279996,-0.4676762,0.101544,-0.08690295,0.4651772,0.001462663,-6.501463,1.091346,0.5607092,-0.5371684,0.3012469,0.1583334,-0.04834939,-0.2604895,0.6574982,0.3015931,-2.712884,-0.8101754],
    ]

    static func score(_ values:[Double]) -> Double {
        var result = 0.0
        for row in weights {
            var sum = row[72]
            for i in values.indices { sum += row[i]*values[i] }
            result += max(0,sum)*row[73]
        }
        return result
    }

    static func append(_ features:inout [Double],points:[Point],keys:[Point]) {
        var path = [Point]()
        for p in keys where path.last != p { path.append(p) }
        let count = 28
        let observed = (0..<count).map { i in points[(i*(points.count-1)+13)/27] }
        // Compare straight and rounded strokes at a flexible tempo. Limit
        // the alignment to a short band to keep per-word work bounded.
        for radius in [0.025,0.14] {
            var prior = [Double](repeating:.infinity,count:count+1)
            var row = prior
            prior[0] = 0
            var earlier = path[0], minimum = 0.0, worst = 0.0, fixed = 0.0
            for j in 0..<count {
                let phase = Double(j)*Double(path.count-1)/Double(count-1)
                let k = Int(phase.rounded())
                let a = path[max(0,k-1)], b = path[k], c = path[min(path.count-1,k+1)]
                let t = 2*(phase-Double(k))
                let u = radius*(1-t)*(1-t), v = radius*(1+t)*(1+t)
                let mapping = t < 0 ? a : c
                let delta = abs(t)*(0.5-4*radius)
                let target = Point(b.x+u*(a.x-b.x)+v*(c.x-b.x)+delta*(mapping.x-b.x),
                                   b.y+u*(a.y-b.y)+v*(c.y-b.y)+delta*(mapping.y-b.y))
                let low = max(0,j-5), high = min(count-1,j+5)
                row[low] = .infinity
                if high < count-1 { row[high+2] = .infinity }
                var nearest = Double.infinity
                for i in low...high {
                    let p = observed[i], previous = observed[max(0,i-1)]
                    let distance = p.distance(target)
                    let velocity = Point(p.x-previous.x,p.y-previous.y)
                    let expected = Point(target.x-earlier.x,target.y-earlier.y)
                    let local = distance + 0.36*velocity.distance(expected)
                    nearest = min(nearest,local)
                    let skip = min(row[i],prior[i+1])+0.12
                    row[i+1] = local + min(prior[i],skip)
                    if i == j { fixed += local }
                }
                earlier = target
                minimum += nearest
                worst = max(worst,nearest)
                swap(&row,&prior)
            }
            features += [prior[count]/28,minimum/28,worst,fixed/28]
        }
    }
}

// Compare two paths that differ by one interior key. Project motion
// onto the two legs of the potential turn so the same detector works
// across the board, including nearly collinear keys and return strokes.
enum VisitRanker {
    static func path(_ word:String) -> [Point] {
        Layout.path(word).reduce(into:[Point]()) { if $0.last != $1 { $0.append($1) } }
    }

    static func extra(_ short:[Point],_ long:[Point]) -> Int? {
        guard short.count >= 2, (1...2).contains(long.count-short.count),
              short.first == long.first, short.last == long.last else { return nil }
        for j in 1..<(long.count-1) {
            let skip = long[j-1] == long[j+1] ? 2 : 1
            if short.count+skip == long.count, short.prefix(j).elementsEqual(long.prefix(j)),
               short.dropFirst(j).elementsEqual(long.dropFirst(j+skip)) { return j }
        }
        return nil
    }

    static func features(_ points:[Point],_ short:[Point],_ long:[Point],_ j:Int) -> [Double] {
        let a = long[j-1], key = long[j], b = long[j+1]
        let incoming = a.distance(key), outgoing = b.distance(key)
        let n = Double(points.count-1), steps = Double(long.count-1)
        let phase = Double(j)/steps
        let span = zip(points,points.dropFirst()).reduce(0.0) { $0+$1.0.distance($1.1) }
        let pitch = max(1,Int((n/(4*steps)).rounded()))
        var nearest = Double.infinity, index = 0, dwell = 0.0, slow = 0.0
        var left = 0.0, right = 0.0, pause = Double.infinity
        for i in points.indices {
            let offset = Double(i)/n-phase
            let distance = points[i].distance(key)
            let fit = distance+3*abs(offset)
            if fit < nearest { nearest = fit; index = i }
            guard abs(offset) < 0.8/steps+0.12 else { continue }
            let low = max(0,i-pitch), high = min(points.count-1,i+pitch)
            let speed = points[high].distance(points[low])*n/Double(high-low)
            let mass = max(0,1-distance)
            dwell += mass
            slow += mass/(1+speed)
            if offset < 0 { left += mass } else { right += mass }
            pause = min(pause,distance+0.1*speed)
        }
        let scale = steps/n
        var x = [1,n,steps,phase,incoming,outgoing,a.distance(b),span,nearest,
                 dwell*scale,slow*scale,Double(index)/n-phase,
                 left*scale,right*scale,pause,points[index].distance(key),
                 points[0].distance(long[0]),points.last!.distance(long.last!),
                 points[index].distance(a)-incoming,points[index].distance(b)-outgoing]
        // Six local velocity intervals around the best-aligned sample.
        for step in -3..<3 {
            let i = max(0,min(points.count-1,index+step*pitch))
            let k = max(0,min(points.count-1,index+(step+1)*pitch))
            let p = points[i], q = points[k]
            let dx = q.x-p.x, dy = q.y-p.y
            x += [p.distance(key),p.distance(q),
                  (dx*(key.x-a.x)+dy*(key.y-a.y))/incoming,
                  (dx*(b.x-key.x)+dy*(b.y-key.y))/outgoing]
        }
        // A brief deceleration between faster stretches can reveal
        // an intended key even when it lies directly along the path.
        let width = max(1,Int((n/(6*steps)).rounded()))
        var peakIn = 0.0, peakOut = 0.0, trough = Double.infinity
        var strongest = 0.0, time = 0.0, mass = 0.0, before = 0.0, after = 0.0
        let from = max(width,index-4*width), to = min(points.count-1-width,index+4*width)
        for i in from...to {
            let v = points[i-width].distance(points[i+width])
            if i <= index { peakIn = max(peakIn,v) }
            if i >= index { peakOut = max(peakOut,v) }
            if abs(i-index) <= width { trough = min(trough,v) }
            let p = points[i]
            let d = p.distance(key)
            let near = max(0,1-d/0.72)
            time += near
            mass += near*v
            if i < index { before += v } else { after += v }
            let earlier = p.distance(points[max(0,i-3*width)])
            let later = p.distance(points[min(points.count-1,i+3*width)])
            let dip = min(earlier,later)/(0.15+v)
            strongest = max(strongest,dip*max(0,1-d/1.25))
        }
        x += [peakIn,peakOut,trough,peakIn/(0.1+trough),peakOut/(0.1+trough),
              min(peakIn,peakOut)/(0.1+trough),strongest,time*scale,mass/(time+0.5),
              before,after,min(before,after)]
        TimingRanker.append(&x,points:points,keys:short)
        TimingRanker.append(&x,points:points,keys:long)
        return x
    }

    private static let weights:[[Double]] = [
        [0.06800893,-0.003300744,-0.121468,-0.4695095,0.09014955,-0.03934555,0.01904604,0.05351959,-0.05855201,0.01999844,0.8778012,0.2809817,0.05380744,0.6141749,-1.144834e-05,-0.05578047,0.24871,-0.04241797,0.1123091,0.1589257,0.00357083,-0.05250734,-0.1733563,-0.3582441,-0.006787079,-0.05003809,0.3155042,-0.3906774,0.08110966,0.1957468,0.5755915,-0.5772664,-0.07054815,-0.4496308,-0.4994498,-0.5001855,0.05428288,0.06393571,0.1589904,0.1937261,-0.05709883,0.05659455,-0.2324948,0.529154,-0.07267423,-0.0853301,-0.04561203,-0.02688642,-0.06012438,-0.0838585,0.01143682,-0.04510805,-0.1842275,0.006787908,-0.0006657516,0.03286167,1.066361,0.1101928,0.2761331,0.1979753,0.1714943,0.2198449,0.07684021,-0.2389397,-0.3549295,-0.1368101,-0.1161424,-0.1387569,-0.004662171,0.2968351,0.1396002,-0.07389133,0.7042603,0.8907023],
        [-0.1159828,0.0002962065,0.05982514,0.1340353,0.01353636,0.03282378,0.01195601,-0.00117729,-0.04722216,-0.2100726,-0.6337454,3.075952,0.4140791,-0.6146871,-0.04509764,-0.03562888,0.134927,0.1701036,-0.06369511,-0.1849541,-0.04208608,-0.3774432,1.145486,0.1616676,-0.09690005,-0.2237182,0.3140896,-0.2525209,-0.223409,-0.9309043,-0.7780685,-0.2750685,-0.03471378,0.1802255,0.4244906,1.056251,-0.03041344,-0.330095,-0.1184341,-0.249176,-0.03081532,-0.07562966,-0.3295373,0.1048198,-0.02827897,0.07727241,-0.239552,0.01323942,0.01532074,0.01220861,-0.01735245,0.03112388,-0.03532364,-0.007083003,0.004171672,0.01398913,-0.333408,-0.1833817,0.2011011,-0.2133089,-0.09020223,-0.7379315,0.2210223,0.1184219,0.2659747,0.03648501,0.0793863,-0.1382516,0.01942073,-0.27379,-0.03124244,-0.1260139,-1.128691,-1.599189],
        [-0.07374552,-0.001345187,0.0009628935,-0.1099597,-0.008957024,-0.01675968,-0.01569388,-0.01172003,0.003140407,-0.366931,-0.9827789,0.07185282,-0.4582122,-0.6356057,-0.003107048,0.01516064,-0.01467827,0.02190875,-0.02704327,-0.02213126,-0.008212153,-0.0373764,-0.05933347,-0.04800963,-0.01136632,-0.03927217,-0.04372035,-0.00144044,-0.01623484,-0.09695496,-0.1052375,-0.06155926,0.01515072,-0.09710758,-0.07434576,-0.1558996,-0.03418446,0.03355535,0.008573108,-0.008744477,-0.01831881,-0.03285925,-0.01132203,-0.01185135,-0.02335127,-0.04135228,-0.1938016,-0.003592341,-0.004400347,-0.0003189666,-0.01619751,-0.5044273,-0.4198457,-0.005205031,-0.006722156,-0.01042072,-0.1689349,-0.03715014,-0.04032143,-0.08284233,-0.02292092,-0.1133772,0.0003866879,0.03002921,0.04941295,0.01089178,0.01469879,-0.002983742,-0.0225122,-0.06204593,-0.02853866,-0.01390641,0.07502014,-0.1998302],
        [0.4305236,0.004511856,-0.1079401,1.062231,0.03058817,0.02156269,-0.1245194,-0.07792541,-0.1172668,0.04328328,-2.163832,-1.460805,-1.23797,1.805689,0.18391,-0.05978879,-0.1095514,-0.2088664,0.2177288,-0.2445891,0.01874753,0.1559005,0.1475249,0.3823122,0.003027563,0.03355578,-0.1803175,0.5441335,-0.003530688,-0.1240023,0.2239869,0.4308145,-0.06018242,-0.5478889,0.1891281,-0.3860259,0.09245401,-0.5058175,0.3972079,-0.2080272,0.01708631,-0.5750121,0.5307655,-0.2600018,-0.2300715,-0.3917728,0.7969027,0.00881239,-0.08473546,-0.1526435,-0.1681313,0.194547,0.1573203,-0.0185638,0.02085009,0.04831504,0.6634687,0.1467425,-0.0377051,0.4578649,0.09241324,0.3634145,-0.1373981,0.04525591,-0.4000535,-0.3027174,-0.189407,-0.3819763,-0.01676795,0.02616927,-0.04839455,-0.2995618,-1.33517,1.877207],
        [3.72743e-10,-4.247075e-10,-1.294507e-08,-5.322176e-08,-4.870781e-09,1.423633e-09,-4.001723e-09,-4.544998e-09,4.354569e-09,-2.896415e-07,7.357673e-07,-3.556069e-07,6.164802e-07,4.173855e-08,-6.561719e-09,3.32391e-09,-1.689869e-08,-7.835595e-08,1.058613e-09,4.217504e-10,4.5832e-09,3.812006e-08,3.945094e-09,-7.119426e-09,7.503128e-10,3.448721e-08,-1.626061e-08,-3.58784e-09,-4.155708e-09,-8.221959e-09,-1.224417e-07,1.043315e-08,3.322477e-09,1.349581e-09,-1.720793e-07,-1.059649e-08,-7.667063e-10,1.691151e-10,-7.117227e-08,-4.292612e-09,1.474935e-09,4.528975e-08,-3.441385e-08,2.820725e-08,-1.188492e-08,-5.15425e-09,8.430491e-09,-2.944202e-09,2.614244e-09,5.735815e-10,1.966239e-10,-2.777846e-07,5.651505e-07,-1.403069e-09,-1.682273e-09,-1.496619e-09,-3.199603e-09,-2.978206e-10,-2.274399e-08,-7.00645e-09,-1.751549e-08,1.848886e-08,-2.859998e-08,-2.263242e-08,1.429221e-09,1.0031e-08,-1.202157e-09,2.920995e-09,4.463421e-09,1.637642e-08,1.321587e-09,3.885051e-09,-2.677446e-07,1.393268e-08],
        [-0.001875835,-9.612421e-05,-0.001302412,-0.009693372,-0.0001864117,5.027754e-06,0.001826914,0.000399172,2.077172e-05,0.0113722,-0.07569815,-0.0004272791,-0.01825452,0.05022493,-0.0004572867,-3.646825e-05,-0.01150851,-0.004497975,3.394494e-05,7.115938e-05,-9.35196e-05,0.0001048037,0.0002382864,-0.0004047556,-5.059495e-05,-2.545675e-05,-0.0005860484,-0.0001713001,2.443059e-05,0.000396771,-0.002560483,0.002239988,-3.647121e-05,0.004022768,-0.008329423,0.00789773,0.0002127305,-0.00173408,-0.001765884,-0.0006641663,-4.476361e-05,-0.001414883,-0.00042366,-0.001456672,7.652149e-05,-0.0006049735,-0.002322757,-0.0001171295,-8.706193e-06,-0.0001342818,-7.388816e-05,0.01046561,0.01069281,4.136809e-06,4.695751e-05,-6.537162e-05,0.002725165,0.001260247,0.0009833804,0.000630376,-0.0006713918,0.003493521,-0.0008555671,-0.003531139,-0.001094447,-0.0004001155,-0.0001173951,-0.0002239008,-0.000257968,0.000463585,0.000320151,-0.0001709514,0.003083768,0.0004056451],
        [-0.05499596,0.01006141,-0.05708929,0.4773284,-0.0004405837,-0.06070654,0.01372651,-0.02191578,0.06110623,0.1960466,-0.8863588,-1.208649,0.4879288,0.06693783,0.0868128,0.08206966,-0.195261,-0.37752,0.1125499,0.05283016,-0.0455469,-0.3644608,-0.4332844,0.8445313,-0.006181939,-0.0006862799,-0.01943429,0.03725884,-0.02649342,-0.1786472,-0.03108601,-0.06567331,0.08206775,-0.123954,-0.7009098,0.2997106,-0.05857122,0.06158432,-0.138315,0.1193623,-0.05364714,0.04395728,-0.3086568,-0.01281678,-0.05321593,-0.1202126,-0.297137,-0.0574792,-0.05742792,-0.0863277,-0.1507516,0.778831,-0.1355432,0.03144889,0.02154437,0.06122619,0.01735503,0.513092,0.1424355,0.1560779,0.1751481,0.3492471,0.188336,0.2456095,0.2450132,0.07725847,0.01050135,0.1247537,0.1129382,-0.005860939,-0.005170844,0.1171901,-0.9938332,-1.371218],
        [-0.314245,-0.002966924,-0.0364285,-0.5697789,-0.01179413,0.02649122,0.02057135,0.07777258,-0.07083776,-0.209883,-1.845473,-0.1370732,0.3859143,-0.551208,-0.1517368,-0.1183051,0.07738313,0.5693028,0.3672694,0.13521,-0.01521984,0.1462002,0.1104167,-0.3947773,0.01729327,0.1334023,0.3793819,-0.3898064,0.07860899,-0.04257417,0.3395709,-0.7251685,-0.1092974,-0.2586119,-0.5450294,-0.1454645,0.1524229,-0.1602503,-0.1718782,0.150892,0.1031802,0.008231701,-0.5945675,-0.2855999,0.1464508,0.1491852,-0.6391798,0.05629332,0.09094659,0.01104371,0.3822816,1.017366,0.07895127,0.007010691,0.0001654744,0.04031417,0.8554102,0.4801636,0.4005846,0.02098122,-0.0920903,0.6178983,0.1105263,-0.4159531,-0.369323,-0.1435558,-0.1581396,0.03874119,-0.05750809,0.2999571,0.1897312,0.04502341,1.027597,1.156502],
        [0.03906928,0.0001673634,0.001707764,0.0744051,-0.006049939,0.006355809,0.0013482,0.0085686,0.001681345,-0.004064633,-0.225546,-0.2689332,-0.01931524,-0.07067913,0.0045199,0.0009405903,0.02767869,-0.04208298,0.009543091,0.005328604,0.0003092301,-0.0340241,-0.00577027,-0.06430002,0.00503568,0.01383291,0.02836861,-0.01795608,0.007920525,0.03575406,0.02619455,-0.01513553,0.0009374167,-0.06845312,-0.1580793,-0.01501657,0.006198091,0.003825976,-0.0004043674,0.05729409,0.004587825,-0.02980191,0.07521708,0.04318245,-0.00548086,-0.0008733601,-0.02788781,0.002123628,0.0008496398,0.001020777,0.008898937,0.1196922,-0.01544481,-0.00419113,-0.001917057,0.0001084059,0.05324074,-0.05753268,0.006314837,0.005963782,-0.03173752,-0.0442276,-0.01402174,-0.06206762,-0.01984019,-0.001315208,-0.0112559,0.0007484021,0.01554399,0.03004224,0.008667266,0.006498612,0.07816873,0.04636757],
        [-0.002962638,-7.6565e-05,0.001396925,-0.001015052,-6.837861e-05,-0.0002893333,-0.0004914441,-0.000685166,6.97627e-05,-0.02085053,0.1267382,0.004724893,-0.04750055,-0.01218253,0.0003645608,0.0005242904,0.003639245,0.01233688,-0.0006895105,-0.0004691843,6.92614e-05,-0.0001335564,-0.001732687,-0.0003621263,-2.152162e-05,-0.001517438,-0.001092306,0.002198065,-0.0001912865,-0.00330867,-0.001651673,-0.001541548,0.0005242909,-0.005064843,-0.000273896,-0.008893916,-0.0007043429,0.003573231,0.002944054,0.001054883,-0.0002924821,-0.001081405,0.001603271,-0.0004351479,-0.0006742968,-0.001432478,-0.007290763,-8.681613e-06,-0.0001824581,-5.34391e-05,-0.0001818964,-0.002305244,-0.03086906,-8.895646e-05,-0.000201351,-0.0002508633,-0.007071729,0.001227206,-0.0007386687,-0.003137114,0.0008106185,-0.003507784,0.001428735,0.003790236,0.002226716,0.0009682011,0.0007871481,0.0003498431,-0.000527893,-0.001590232,-0.0005787008,-9.999646e-05,0.004086553,-0.004293916],
        [0.3099952,0.002310758,0.001030862,0.10624,0.03964317,0.0003278357,-0.1150802,0.008595279,-0.1154428,-0.3636839,2.405903,-2.295896,-0.1090174,0.1218198,0.03521551,-0.03585847,0.2935944,0.1337951,0.03818987,0.2363851,-0.0008165495,-0.3034536,-0.09539681,-0.2313399,0.05283814,-0.1622687,0.2643573,0.07812546,0.1991552,-0.04123393,0.7316849,0.1103072,-0.02173107,-0.9250719,-0.3203034,-0.4551178,0.04013282,-0.1905897,-0.32177,0.3220611,-0.05895543,-0.07041235,0.4998349,0.9406028,0.1141495,-0.06142958,-0.186505,0.05350749,-0.01300564,-0.05672279,0.08790237,-0.364394,-0.4383301,-0.0197915,0.003923271,0.0282947,0.7407832,-0.5958497,0.3241171,0.0501317,-0.1345166,-0.4548972,0.01195223,-0.3822897,-0.5026341,-0.2173888,-0.1934814,-0.2769102,0.05683332,0.2207264,0.09557957,-0.202679,0.8918108,1.104448],
        [0.005870393,-0.002319858,-0.01747758,-0.01125642,0.008440114,-0.00323555,0.00486335,-0.004863287,-0.001173766,0.02543413,0.7187293,0.6212298,0.05750266,0.01804594,-0.008980551,-0.01290475,-0.06919586,-0.05402344,0.03422728,0.002187521,0.001344198,-0.04236314,0.06584472,0.0163078,0.002309357,-0.01607919,-0.02144998,-0.01988487,0.01344122,0.1169836,0.1046673,0.05317858,-0.01290477,0.006486302,0.1515219,-0.03896733,0.00434992,-0.07953189,0.04669168,-0.07441426,-0.004520443,-0.05937009,0.05811923,0.0145818,0.009198576,0.007515098,0.118965,0.004607865,0.003240893,0.002391959,-0.0009119446,-0.1762153,0.1190364,0.001516209,0.001418457,0.0004235466,0.03620508,-0.02677894,-0.006136463,0.005240625,-0.007174962,-0.008399047,-0.02113638,-0.02138481,-0.02290053,-0.01597517,-0.00676768,-0.01569407,0.0007960233,0.01553255,0.006080417,-0.008258334,-0.2243582,0.2032496],
        [0.008653777,-0.0006347158,0.0235831,0.05493759,-0.01147452,-0.01391596,-0.004792496,-0.00304435,-0.008115191,0.02815057,0.1903204,-0.6449762,-0.1880321,-0.2875587,0.02305729,0.04574956,0.2097871,0.1197643,0.02276463,-0.02747908,0.008619425,-0.1047182,-0.181001,-0.0681805,0.02126768,0.05138822,0.006807636,0.008285331,0.01952576,-0.0008608489,0.1016542,-0.08949843,0.04574975,-0.2422862,0.01586683,-0.3693122,-0.05397349,0.1072657,0.2355713,0.08923841,-0.01505218,0.05219915,0.2282564,0.2033768,-0.002047793,0.0002757074,-0.124825,0.01446032,0.01091542,0.01923538,0.03969991,0.03002457,-0.07733942,-0.005499385,-0.005494895,-0.002341474,-0.0974694,-0.05050577,-0.002208355,-0.02738858,-0.01116577,-0.1323402,0.01738558,0.02204744,0.05760832,0.05002969,0.00861537,-0.01645567,0.02055375,0.004135318,-0.005569473,-0.01379548,-0.3475262,-0.4189597],
        [-3.965122e-10,-7.762152e-12,-3.581674e-11,-5.790932e-10,-7.286425e-12,-2.511601e-11,5.90068e-10,-2.134862e-11,-6.116505e-11,-1.787489e-09,-1.085513e-09,6.326123e-10,4.314462e-09,2.166621e-09,-3.791159e-11,-5.100941e-11,-7.42136e-10,6.91548e-09,8.332652e-13,7.508364e-12,-6.540789e-11,-3.541265e-10,-4.895545e-10,-2.203361e-10,-4.162868e-11,-3.280428e-10,-3.719474e-10,-1.569766e-10,-2.426042e-11,1.604003e-12,-2.007645e-10,-2.83001e-10,-5.100987e-11,-7.181545e-10,-1.487301e-10,-4.215498e-10,-1.203205e-10,-1.900671e-10,-1.81462e-10,-1.714832e-10,-1.2336e-10,-4.078119e-10,-2.420899e-10,-2.757921e-10,-4.280736e-11,-5.165109e-11,-9.292996e-10,-1.621613e-11,-6.3367e-11,-5.15759e-11,-9.901871e-11,-1.512763e-09,-1.514569e-09,-7.644117e-12,-7.072006e-12,-1.305788e-11,-1.559392e-10,-3.329609e-10,-1.118078e-11,-4.873048e-11,-6.782095e-11,-5.250152e-10,1.539918e-11,4.349811e-11,-1.493578e-10,-1.608407e-10,-5.206189e-11,-1.502068e-10,-1.938039e-10,-2.214511e-10,-9.503563e-11,-1.695024e-10,-3.806951e-09,-1.302024e-10],
        [-8.953053e-05,-1.676849e-05,-0.0001506012,-0.0002736827,3.105054e-05,-4.919624e-05,-3.026665e-05,-5.795256e-05,7.234615e-06,-0.0007225919,0.004963451,-0.0003534194,0.0001370183,-0.001884981,-3.49716e-05,-1.501693e-06,-0.001366921,-0.0007066851,1.700493e-06,-2.653206e-05,7.446252e-06,0.0001732796,0.0003171699,-0.0001548011,-7.574723e-06,4.214509e-06,4.866691e-05,-0.000215957,-6.660175e-06,0.0003246875,0.0005659919,0.0002981157,-1.496913e-06,0.0001608661,0.0009201084,1.144472e-05,3.075572e-06,-0.0003161527,-0.0001250332,-0.0003245364,-8.419516e-06,-0.0001079972,-3.146578e-05,2.532903e-05,2.639906e-05,9.389906e-07,0.0008598034,1.791036e-05,7.203574e-06,8.066435e-06,-1.436021e-05,8.619089e-05,0.001552828,2.250864e-05,5.591435e-06,1.626624e-05,7.603092e-05,-0.0002828616,5.351314e-07,-2.839151e-06,-0.0001266966,-1.971085e-05,-7.56285e-05,-0.0001790911,-0.0001029179,-6.979822e-05,-3.719491e-05,-5.777815e-05,-5.193238e-05,-2.118017e-05,-3.735164e-05,-4.141003e-05,-0.002071395,9.253841e-05],
        [0.06863191,-0.0003355752,-0.0187737,-0.4652493,-0.05028503,0.103937,0.06060102,0.0967198,-0.2007974,0.960018,0.01595543,-0.3531025,1.312231,0.2060755,-0.06847674,-0.1378777,0.06418304,-0.1037068,-0.3577665,0.4064362,-0.04625427,-0.1722405,-0.2394061,0.1279138,0.02362704,-0.1586925,-0.0008714033,-0.407533,0.03816107,-0.3467366,-0.332278,-0.149315,-0.1320119,0.164795,-0.1093393,0.9923352,0.17581,0.3086942,-0.1821505,0.7634628,0.1659685,0.4101613,0.09731461,0.05121836,0.1450074,-0.03635746,-0.3991874,0.00380839,0.006206469,0.01450696,0.231789,-1.546812,0.1596104,-0.0004614365,0.002855483,0.01147272,0.5399292,-0.4141399,0.1389458,0.2395786,-0.1887328,-0.1191297,-0.07704783,-0.4162947,-0.3864185,-0.1045849,-0.2050175,-0.06832902,-0.04040732,0.2657036,0.1188892,-0.01843678,1.338091,1.269175],
        [-0.08560264,0.005701847,-0.0174213,0.1972674,-0.003038816,-0.0163365,0.03638867,0.005388228,0.03256302,0.05826984,1.252982,1.875304,-0.6209892,0.2615381,-0.02121012,0.00952095,-0.1345087,-0.07741493,0.2220574,-0.1777322,0.01823089,0.1501027,0.3166968,-0.5558251,0.009886377,0.3096994,0.4589995,-0.4395453,-0.06583406,0.01915488,0.4112602,-0.6402607,0.009638601,0.0744365,-0.1312675,-0.117451,0.01785829,0.05745992,-0.1200694,-0.04494351,-0.0002322534,0.007843239,-0.1664273,0.001919909,-0.06166133,0.09257666,-0.3022046,-0.04625183,-0.009143254,0.01704746,-0.005509836,0.06756858,-0.3823382,0.0136686,0.004009296,0.03331356,-0.01033669,0.09371425,-0.01368992,-0.1558559,0.1510422,0.02013157,0.07705011,0.06624942,0.09364506,-0.0197472,0.03927425,0.06095556,-0.03731748,-0.1197854,-0.004961315,0.03103934,-0.9180587,-0.9945176],
        [1.828419e-11,9.143457e-13,6.073096e-12,2.370568e-11,5.788753e-12,6.449755e-12,8.263116e-12,3.071003e-12,1.771853e-12,1.616623e-11,-9.94069e-12,-3.805758e-11,-1.401127e-10,1.428281e-10,1.055886e-11,1.539786e-12,8.417296e-11,-2.408821e-11,2.555042e-13,-6.756745e-12,7.252401e-12,2.302584e-11,2.282317e-11,1.950015e-12,9.071047e-12,2.81833e-11,3.828572e-11,2.608919e-11,7.972613e-12,2.356777e-11,4.143896e-11,5.184694e-11,1.545085e-12,1.774111e-11,4.294916e-11,3.257818e-11,7.870982e-12,8.727501e-12,2.706511e-11,1.531402e-11,5.278182e-12,1.21797e-11,5.658219e-12,5.723884e-12,1.055092e-11,4.403493e-12,3.75039e-11,2.433188e-12,-5.85794e-13,1.232082e-12,5.895376e-12,3.058429e-11,9.280496e-11,2.99915e-12,1.409065e-12,4.931458e-12,1.251105e-11,2.709076e-11,1.024136e-11,9.382629e-12,1.258259e-11,2.719061e-11,1.074314e-11,8.892344e-12,5.196391e-12,8.350918e-12,4.980686e-12,4.23789e-12,6.86502e-12,8.334861e-12,3.936152e-12,5.106393e-12,-4.517848e-11,3.37483e-11],
        [-0.07595977,0.001482535,0.08757547,-0.08449541,-0.00476448,-0.09719017,0.08252323,-0.06303028,0.1412904,0.2248976,0.7372849,-2.453414,-0.6054933,-0.1224274,0.04600066,0.137065,-0.118447,-0.06674499,-0.1972899,-0.1829796,0.0788214,0.1411523,-0.5668668,-0.7499009,0.0341136,-0.003119333,-0.6097669,-0.1944501,0.02015478,0.6799948,0.7064777,0.6579264,0.1256385,-0.2538077,-0.06395472,-0.828356,-0.1970816,0.5417704,0.05731567,-0.1567199,-0.0318186,-0.01937556,0.2448291,-0.02948232,0.08359102,-0.1059613,-0.06712515,0.05083389,-0.05832153,0.002447367,0.05461616,0.1625995,0.1050537,0.005261157,0.01703551,-0.02025342,-0.9144584,-0.08099068,-0.01059769,-0.1216108,0.04845262,0.2292737,0.2057647,0.3608488,0.5574386,0.1907606,0.1926943,0.1238771,0.02662984,-0.3857919,-0.06505902,0.1051804,0.9703985,-1.192594],
        [-0.0175964,0.00974001,0.03555534,-0.1375863,-0.05367855,-0.1240562,-0.05122575,-0.02798029,0.1575342,-0.6584329,5.699355,-2.157093,0.2802634,0.4515281,0.02341622,0.1276235,-0.02317085,0.1674131,-0.05401896,-0.1680199,0.05260247,0.208392,-0.4847451,0.104278,0.002086666,0.006559085,-0.4949798,-0.05925184,0.08703195,0.514331,0.2052527,0.527725,0.1466235,0.04289617,0.0349184,-0.6516001,-0.1260852,0.05524734,0.008738398,-0.346926,-0.05872737,0.2747786,0.5044507,0.3689887,0.04779985,-0.09511163,-0.1214279,0.01324254,-0.02692116,0.08418859,-0.03534574,-0.1042077,0.3596208,0.0106351,-0.01330071,-0.0298586,-0.6023744,-0.1040073,-0.1315309,-0.3115565,0.2455655,0.1111325,0.05000889,0.4071998,0.458287,0.1128279,0.1818765,0.1834658,0.1112166,-0.1509217,-0.00885927,0.06855752,0.8583852,-0.9123504],
    ]

    static func score(_ x:[Double]) -> Double {
        var result = 0.0
        for row in weights {
            var z = 0.0
            for i in x.indices { z += x[i]*row[i] }
            result += (max(0,row[72]+z)-max(0,row[72]-z))*row[73]
        }
        return result
    }
}


private enum DirectRanker {
    struct Input {
        let values:[Double]
        let startError, endError:Double
    }

    // Generated by Training/direct.py. Each row holds the weights for
    // one hidden unit followed by its bias and output coefficient.
    private static let weights: [[Double]] = [
        [0.4941289,0.2088002,-0.09915216,0.08457965,-0.5891124,-1.837988,-0.3106557,-0.5157159,0.3564377,-0.01166963,0.6831749,0.2161149,0.03955794,2.437594,1.235305,0.0217767,0.658038,0.7446184,-0.5264988,0.9303423,0.852079,2.072144,0.01168513,-0.698843,-0.5834729,1.225359,-4.528136,-0.8312895],
        [0.1578686,0.04590066,-0.05089481,-0.09051872,-0.2888755,6.352078,-0.03505287,0.4852385,0.1116748,-0.422244,0.3284966,0.5543787,-0.0451014,0.5562036,-0.6795383,0.9085043,-1.745817,-2.294571,0.2584334,0.6456038,-0.3775319,-0.3976693,-0.6283385,1.019362,0.7807248,-0.294259,-1.601859,-0.8367147],
        [-0.04166707,0.2260408,-0.1249631,-0.08502623,-0.3876749,-1.121217,0.04460849,0.1978022,0.7416124,-2.060314,0.6661577,0.907213,-0.2303826,-3.536238,-0.4951236,0.02534124,-1.029475,-0.3389799,0.1110188,0.06969814,0.8527803,0.403122,1.0711,0.2525662,-0.0563414,0.7604425,-2.386941,-1.193021],
        [-0.1507928,0.1803099,0.04204345,0.3309751,-0.2384082,-0.4386702,0.0690181,0.7665478,1.123862,1.310747,-0.4652307,-0.7048527,0.06906329,-3.480962,0.4342401,-0.6195715,0.6157995,-0.658494,0.3969067,-0.9296094,0.08963355,-0.6619103,-0.9619248,0.7780696,-0.2745303,-0.08093141,2.69031,0.6037464],
        [-0.05614015,0.01387408,-0.1223763,0.1670033,0.1510738,2.02277,0.1588924,1.434707,0.2241202,-0.9523881,-0.3044584,-0.7254713,0.2639924,-4.762692,0.1767475,0.009797674,-0.6731401,0.09341828,0.2421918,-1.147444,-0.5533814,-2.041673,0.4843018,-0.02291858,-0.6060612,1.501717,3.237348,0.7923303],
        [-0.340501,-0.1083678,-0.1789786,-0.304044,0.2654363,-0.1740815,-0.0224165,-0.8946508,0.1083859,-1.681124,0.01991512,-0.3195536,-0.2750232,1.778373,0.3392866,0.2521563,0.1354438,1.616384,-0.09324329,-0.02863248,0.2686266,-0.6859867,-1.278779,-0.6537069,0.0155982,-0.3174992,5.292655,0.6555195],
        [-0.2127859,-0.2289168,0.01782932,-0.01468771,0.02681993,0.5544533,0.2608968,-0.1394642,0.2978116,-0.09855056,-0.5439278,-0.367368,0.0474996,-0.05811578,-1.044875,0.8295666,0.1126717,-0.1862667,0.1011674,-1.714019,-1.355866,-0.1751702,-0.7400952,-0.8600769,0.5986616,-1.119175,5.498856,0.7251227],
        [0.108475,0.2352458,-0.2227123,0.07029014,-0.3755619,6.442587,-0.3508044,-1.555981,0.925977,1.111802,0.5268938,-0.0695566,-0.2330317,0.3676922,-0.3141871,0.2858205,-2.222905,-0.1765082,0.5844215,1.026473,0.4622226,0.3555006,-0.8251832,1.839052,0.09258789,-0.8187107,0.8032872,-0.8601569],
        [-0.2121243,-0.9363579,0.4418012,-0.1410695,0.1515141,3.589005,0.3643472,0.1837309,-1.08243,-0.2588156,0.8204449,1.396295,0.04962371,1.637821,-0.3058456,1.586858,-0.992413,1.560525,-0.511355,0.7504016,0.09798777,-2.104964,0.4251328,-0.8429515,-0.1114291,0.08569474,-7.996172,1.494187],
        [-0.4843038,-0.2500211,0.124311,-0.06727653,0.10068,-1.507267,0.05420915,0.1578528,-1.413639,2.155162,-0.1415533,-0.4470088,-0.08489239,2.432363,-0.3107661,-0.1220646,-0.8832261,-0.401887,0.009534,-0.447342,-0.3535477,-0.6671063,0.9014827,-0.3144029,-0.03321529,0.1859542,3.412689,0.4789917],
        [0.3618286,0.8800893,-0.07769223,0.0286667,-0.1087223,0.2054603,-0.1309433,-0.2798018,0.6100073,0.4736482,-1.176779,-1.401146,-0.2763246,-2.643564,-0.1223796,0.681347,-0.30382,1.00223,-0.4020779,-1.279448,-0.3970941,-1.925497,-1.223055e-05,0.1687968,-0.0374782,-0.4351828,7.903232,1.069735],
        [-0.1364364,-0.8183806,0.05702001,0.1734072,0.2285847,-3.158654,-0.1121982,0.4490353,0.1525069,-1.603393,-0.3773112,-0.2801529,0.4232123,2.204343,0.05079427,0.029781,0.380801,-1.952714,-0.3553494,-0.6391169,-0.5536816,-0.9584954,0.799964,0.6509026,0.1526492,0.5736331,0.6728615,0.5494987],
    ]

    static func score(_ values:[Double]) -> Double {
        var result = 0.0
        for row in weights {
            var sum = row[26]
            for i in values.indices { sum += row[i]*values[i] }
            result += max(0,sum)*row[27]
        }
        return result
    }
}

private enum LiftRanker {
    // Generated with Training/lift.py. Each hidden neuron uses the
    // 48 joint inputs, four ranking features and six per endpoint.
    private static let weights:[[Double]] = [
        [-0.02501035,-0.9391645,-0.2029906,0.2634414,0.006955192,0.6379908,-0.8794175,0.1672071,0.02438705,-0.2058623,-1.407209,-0.3368808,0.4102234,-0.3561862,-0.9317648,0.2673532,-0.04268158,0.2976694,-0.05984815,0.6025933,-0.3867171,0.4083405,0.6222716,0.1784351,-0.2999891,-0.7626169,0.4402341,-0.09370876,1.355769,0.2830079,-0.1438371,0.9262414,-2.140783,0.1645283,0.01359164,0.0004236795,-0.0001940918,3.783227,0.1761749,-0.2179759,-1.071556,3.477952,0.6401462,2.516045,0.9225702,0.007757311,0.07095263,0.008949525,0.5425437,-0.3549581,0.009159626,-0.4613592,-0.05749985,0.09613038,-0.1142948,-0.4614753,0.3810352,-0.03692103,-0.1899964,1.549143,0.5716423,-0.6627903,-0.1526479,0.1120262,-2.810321,-0.8557959],
        [-0.2001785,0.6233465,-0.2002209,-0.2332769,-0.01175145,0.5486873,-0.352407,-0.6357161,-0.4615914,-0.8026499,0.4222359,-0.2112789,-1.036517,0.3071942,-1.211036,0.4081752,0.2446578,0.1316556,0.1261475,0.3336843,0.7238592,0.816751,0.2439834,0.1361024,0.6455362,0.02155475,0.7543443,0.671563,-2.290166,-1.163092,-0.6979446,-0.06191463,-1.293619,-0.07253695,0.03282315,-0.001235728,0.1649595,-2.740127,0.1820178,-0.06223917,-0.3142729,-1.041101,-0.4774113,-1.074377,1.980542,-0.540288,-0.330728,0.02980526,0.1879814,-0.5138312,0.01465097,0.4237112,-0.1738745,-0.81379,0.144532,-1.108101,-0.1024252,0.2240195,0.08965841,-0.647712,0.4030489,-1.167352,-0.0844705,0.04009558,7.081394,0.7306713],
        [0.9318406,1.234713,0.429837,-0.1024366,-0.003101891,-1.101979,-0.659038,-1.033024,-0.1166235,-0.5884583,1.336736,0.8477357,0.2489871,0.08676593,-0.3634959,0.4595946,0.1792988,-0.06137338,-0.007059264,-0.2822278,0.4552539,1.810876,-0.2434396,-0.2950716,-0.1629146,-0.03772713,0.2860462,0.6099723,-2.410407,-0.5227891,-0.1215645,-1.466505,2.922589,-1.164567,-0.01326094,-0.09464363,-0.2411328,-1.483842,-0.2357184,-0.2649879,0.4197944,-1.918951,0.09976188,-3.895606,1.595415,0.04783788,-0.05501704,0.0009011875,0.1212818,0.8238463,0.01154931,0.9278023,0.07378065,-0.9768915,0.2085897,-0.05052799,0.1373049,0.07459063,-0.01683659,-0.04970086,0.500796,-2.019546,-0.09692081,0.028595,0.3040523,-0.8952226],
        [-0.3019644,1.583777,0.4293053,-0.06525381,0.001064823,1.266653,-1.231139,-0.5008985,-0.3477007,1.604907,-0.4704403,-0.2182417,-1.524235,-0.5462219,1.627879,0.7153432,0.3343017,-0.1513693,0.003550145,1.190782,-0.1019776,0.6293932,0.3665091,0.5030634,0.1967949,0.6425567,-0.7623964,-1.043097,-1.502197,0.2794161,-0.1863852,-0.6995572,1.640997,-0.2250656,-0.02421896,0.01434513,0.3271629,-0.7234845,0.02297282,0.1040956,0.1239743,-0.8365246,0.5230752,3.164262,0.3537212,0.1339563,-0.1413241,-0.0002543485,0.3880094,-0.1215588,0.01541398,-0.5952054,0.3785641,-0.5738671,1.1877,0.216429,0.1206439,0.051707,0.1827224,-1.553131,0.4058609,0.7378501,-0.1134897,0.1595017,-3.396307,-0.9028134],
        [-1.027866,1.183998,-0.3102911,0.04189757,0.06548437,-0.7070829,0.6302751,-0.8139231,-0.5818025,-1.181473,-2.101051,0.4676375,-0.1837061,-0.04778992,-0.4501125,-0.8637545,0.1136893,-0.2232506,0.05124306,-0.7570996,-0.2741245,0.1807639,0.06685756,0.4156669,0.05922209,0.1405843,1.270239,0.07435456,0.8767378,-0.09512615,-0.796054,0.9699227,-1.343327,-0.1806347,-0.1305147,0.02251728,0.02893359,2.900426,0.05875507,0.07826719,0.2672026,-0.8406534,-0.4244713,-1.746558,1.697458,-0.06498749,-0.3346722,-0.001761891,0.2579574,-0.1455219,0.03082027,0.08294782,0.3575251,0.9374899,0.0928141,2.028351,-0.06297388,0.5034739,-0.1641866,-0.1932291,-0.2467604,0.5023746,-0.3967436,-0.2116982,1.125945,0.9143298],
        [-0.5237398,0.3947271,0.2543066,0.3449956,0.04103114,-0.7037277,0.6980503,1.215352,0.06391814,0.08737379,-2.422036,0.120266,0.2711763,-0.1932983,-0.07907274,0.7064136,-0.4350981,-0.02428119,0.01989163,-1.324519,0.2959655,-1.120347,-0.1712663,0.4512418,-0.09773165,0.5731416,-0.4201643,0.660268,-0.03944156,-0.3578424,0.4641993,0.2007184,-0.1243175,0.4459136,-0.04544451,-0.1019493,-0.243576,-2.47374,-0.009908656,-0.3292185,-0.4243361,0.1825703,-0.2051113,-2.340936,0.5103005,-0.183035,-0.08879898,0.03533834,0.2369571,1.658852,-0.02904649,0.9146786,-0.01398792,0.07666226,0.2190306,-0.9286305,0.05225538,-0.02687593,0.3814044,-0.5336276,0.2266071,-0.7979654,-0.1585938,-0.1367342,-0.5229069,-0.8551065],
        [1.046179,0.9895642,0.08063979,0.3699752,-0.05249077,-0.5014693,0.02653267,0.08592013,0.2740288,0.3912268,-1.404146,-0.2723909,-0.8592816,-0.268795,1.114347,-0.8113484,0.09080922,-0.9202419,-0.08840931,-0.775829,-0.1584257,0.4630853,0.6433201,0.3775165,0.2591083,-0.6033403,-0.3051579,-0.01642264,-1.252411,0.3334448,0.3263307,0.3109235,-0.6914149,0.2172561,-0.08956286,0.154538,-0.4983714,0.9960709,-0.4275087,0.1269915,0.2575482,-0.6616856,0.7305283,-1.241146,2.998174,0.006724274,-0.09870799,0.09258322,0.5525165,-0.4897145,-0.01367828,-0.04460294,-0.3205222,0.03918859,-0.5106269,0.09041927,-0.1061728,0.206438,-0.08231094,0.6877597,0.5180111,-0.2335725,-0.5978105,-0.1872677,-0.5403621,-0.9363859],
        [-1.596089,0.5053207,1.247793,-0.06419914,-0.01079982,-0.4613864,0.8736638,-0.5746814,0.3201293,-0.8592774,-1.266227,-0.682914,-0.9360533,-0.1076138,-0.1869457,0.07265111,-0.1279865,0.2221102,-0.1817863,1.33711,0.04922469,0.5032608,-0.342137,0.1460087,0.2251772,-0.01967961,-0.3279978,0.2303264,1.023278,-0.267647,-1.467578,0.3485798,-0.9079048,-0.4955047,0.09791907,0.1058882,0.1572005,-2.868601,0.1032815,-0.2837147,0.5966537,1.634472,-0.6380835,-5.286459,-1.928977,-0.2219169,-0.1809853,0.07270564,0.4669058,-0.6727724,0.002798263,1.602935,-0.1047376,-0.5716923,0.4350001,-0.5769576,-0.1294129,0.3735002,-0.5059047,-1.139834,-0.2650157,-0.04425677,0.09877939,-0.08478189,1.528375,1.05677],
        [-0.6206757,-0.1165559,-0.1484814,0.2285647,0.1127152,2.494552,0.3340633,0.5660725,0.3480948,0.6883845,-0.926947,-0.8708288,-0.5043128,0.08044887,-2.260688,0.08839011,0.5036879,0.4732207,-0.03454459,-0.668463,0.240895,-0.0174034,-0.03841777,0.1192153,-0.430192,-0.2101533,0.3944851,0.4589248,1.543848,0.4104826,-0.8198403,-1.378997,0.08485264,-0.3644251,-0.01787037,-0.1669001,0.007280288,0.5173864,0.2054064,0.09131458,-0.3387524,-0.1310391,-0.721635,0.930702,-0.1310839,-0.3066222,0.0690472,0.0135623,-0.3023625,-0.1077772,-0.01838594,-0.1386142,0.4988752,0.0340156,0.9884341,-0.2286916,0.08248068,0.1681016,-0.170912,-1.011479,0.1316909,-0.5548592,0.07481225,0.6661418,-1.811487,1.044575],
        [-0.8183449,-1.107388,0.3200057,0.1595845,0.05090345,-1.499692,0.130574,-1.159044,-0.07894416,-1.022924,-0.8689523,0.4742999,-1.134659,-0.1237153,0.2243874,-0.05873469,0.4460025,0.2271126,0.1431358,2.192072,0.1613454,0.05483582,-0.07908886,-0.1657076,0.6422231,0.03035268,-0.3490651,0.3001835,-0.2931038,-0.2046643,-0.1036506,-0.3297053,0.9282438,0.02483683,0.05799669,-0.05998544,0.0211791,0.3095165,-0.3135788,-0.2578204,-0.003637333,-0.8668029,0.293991,0.07791646,-0.03055182,-0.03998372,0.1382187,0.04239669,-1.161399,-0.00423692,0.03078635,-0.3528709,-0.3720373,-1.529801,-1.678936,0.09459518,-0.05137253,0.06204085,-0.1122782,-0.4309205,0.1465313,-0.6109243,0.2233116,-0.0557786,1.726984,1.006541],
        [0.1162679,-0.1069164,-0.2278108,0.5123206,0.08337142,-2.41427,-1.208331,-0.8061342,-0.3376036,0.3153461,1.985965,0.1168491,-0.1541337,-0.1734156,-0.8348545,2.671868,0.2092288,0.5591854,0.1086366,0.195615,-0.1527888,1.181051,0.2601784,-0.1607107,1.147025,-0.6003307,0.7981571,0.8623587,-0.2717265,-0.5648703,0.8189684,-0.2375028,0.8201247,-0.3891663,0.009268279,-0.03801213,0.1924408,0.3500216,0.009278783,0.1682754,-0.1977564,-0.4579472,-0.434301,0.9231008,0.7224845,-0.01125272,-0.05273104,-0.008285063,0.5982068,-0.2414461,-0.01934389,-1.889031,0.1371994,-0.9896248,-0.1906289,0.8676833,0.3661935,-0.007195339,-0.478276,-1.065919,-0.6953099,1.01328,-0.09940464,-0.0490125,-1.544119,-0.9853558],
        [-0.3033426,-0.09038218,-0.7256231,0.3204857,0.01425246,1.140726,0.01567965,-0.5179959,0.09310819,-1.252377,2.336336,-0.7423765,-1.233028,0.2014618,-2.277485,1.703885,-0.589304,-0.212211,-0.1822639,0.4618617,-0.1024927,-0.4036775,-0.0530579,-0.2305482,0.4566649,0.09202974,1.516614,1.001402,0.8375207,0.9003777,-1.56432,0.8115383,-3.057012,0.9942646,0.04904302,-0.06357747,0.01222123,0.4604415,0.07764731,0.3309128,0.1198526,1.266445,-0.4207502,3.411235,-1.208812,-0.5990421,0.3996801,-0.02012803,-0.3636778,-0.9328619,-0.01967456,-0.01705183,0.2380888,0.2488789,0.2994874,0.7645736,-0.3035038,0.333833,0.04553276,-0.2979227,-0.107565,0.2171684,-0.3498011,0.1285826,1.939083,1.23766],
        [-1.101256,-1.275279,0.2068557,0.03083254,-0.02083268,-0.499556,0.6286085,-0.5128454,0.1046142,-0.02679376,-1.614095,0.6457918,0.3719067,-0.04044566,0.3543102,0.6393541,-0.1144095,0.1662954,-0.03048616,-1.257558,0.3510068,0.1809316,-0.4704928,0.4603935,0.004717214,0.2574114,0.7249585,0.7182384,0.5537216,0.03710583,1.517404,-0.09863768,-0.4749528,0.3949124,-0.01735296,-0.0761818,-0.2707889,0.3707199,0.02320786,-0.03809722,1.345216,-0.3721328,-0.285979,-1.442913,-1.955173,-0.1255613,0.2968134,0.03021747,0.4022917,-0.7765225,-0.01239979,-2.784489,0.00602802,-0.6120755,0.2409182,-0.0730749,0.00448101,0.1196271,-0.08953799,-0.1067423,-0.8006351,0.5894162,0.3301225,-0.167022,0.01229174,-0.8936775],
        [1.093829,1.546271,-1.338054,0.1958763,-0.05520626,0.6496533,1.193076,0.6643228,0.6276635,0.4822747,1.048338,1.213933,0.7912135,-0.4931911,1.876276,0.7895717,-0.4134566,-0.6084234,-0.5027378,0.8792847,0.3437764,-0.03276663,0.2902862,0.2593456,-0.7692637,-0.08565982,-0.9597175,0.7132883,-0.2545162,0.3152176,-0.3244704,-0.2584026,-0.7830924,-0.1789443,0.03374246,0.09883112,-0.06195615,0.2418864,0.04227758,-0.2582067,-0.1102095,0.0227215,-0.1443742,-3.563308,0.9205023,-0.3217115,-0.1129278,0.06323849,-0.4007966,0.8656713,0.00113491,-0.1991421,0.5176133,0.2233729,-0.0619534,-1.158956,-0.08599715,0.1034593,-0.05095978,-1.195617,0.4458202,-0.8246323,0.690914,-0.2812605,-1.219787,1.030486],
        [-0.712121,-0.1938752,-0.08198977,0.1886354,-0.05660295,0.6165985,-0.09672823,-0.543181,-0.3744133,-1.032144,1.981364,-0.04838737,-0.06780501,0.08450128,-1.006867,0.2735484,0.3711042,0.1850149,0.2333002,0.7748832,-0.2397355,-0.03033007,0.03262271,0.02542745,-0.2753404,0.2298054,0.526427,1.189662,0.4969647,0.2974042,0.5548914,-0.3576457,-0.3624559,0.4380999,0.009624364,0.006875049,-0.06352998,0.6486653,0.08233641,0.6059469,0.05100051,-2.719898,0.3415518,0.593567,1.864126,0.1774829,-0.0288654,-0.02134484,-0.3974812,1.773995,0.01138901,-1.074451,0.1906589,-0.6662421,-0.7820136,0.2004217,0.3929796,-0.1941815,0.2407321,-0.2291416,-0.2740996,-1.209609,-0.04530057,0.04541692,-1.074278,0.8573727],
        [1.028822,-0.4227552,0.1603961,-0.4147933,-0.1827742,-0.01156238,-1.059725,-0.1765349,-0.1857599,-0.9043661,2.038394,-0.1450041,2.314985,-0.09655554,0.8215414,-0.7183078,0.1127208,-0.1473164,-0.01553669,-0.9480157,-0.3750059,0.9638013,0.05646793,0.00357711,0.217081,0.1616309,-1.01029,-0.2004469,-1.592351,-0.204277,2.215698,-0.2445236,2.05702,-0.8007897,0.1262363,-0.0318541,0.08778568,-3.101598,-0.05236543,0.1504163,-0.129949,-0.6111045,0.4310693,3.866282,0.1548698,0.6145215,0.2873604,-0.03775177,-0.02080367,0.4128714,0.03613016,-1.118608,0.04550958,-0.1339526,-0.5420154,-0.2175577,0.3960962,-0.2892082,0.3445625,0.9119728,-0.09965985,-0.8723507,0.1385563,-0.1645131,-0.6083996,1.22983],
        [0.7421541,-0.2656844,0.5761133,-0.1248133,0.128696,1.674618,0.7595413,-0.1780449,-0.3251683,-0.126908,0.6509431,2.035418,0.6787745,0.2241343,-1.013925,-0.03046747,-0.2093793,0.1315106,-0.1742839,-1.166084,-0.05070735,1.897897,-0.2878727,-0.6320383,0.2775177,0.7485577,1.060938,0.2269338,0.2962185,0.4456774,0.5295824,0.3094598,-0.03293285,-0.6010453,-0.03558601,-0.01616115,-0.03955908,-0.07865013,-0.3661664,0.002044912,-0.5662433,0.4162974,1.030492,2.081198,-0.09432908,-0.1381646,-0.1422353,0.00810765,0.6143215,0.5246707,0.01204434,1.026489,0.2215638,-0.6554788,0.7277231,0.1870533,0.01486375,-0.08577852,-0.04735091,0.4088979,-0.1571526,-0.2280784,-0.597699,0.151927,-6.109958,-1.003076],
        [2.113109,-0.7793491,0.01196428,-0.8648075,0.06346294,-0.7882735,0.004214352,0.0320186,-0.237803,2.217466,1.724179,-0.7389367,-2.511654,-0.56503,3.663253,-0.1830987,0.2484813,-0.7026114,-0.009138458,1.455693,0.4772242,0.1192654,-0.1117855,-0.1877245,-0.1734224,-0.2635213,-0.4440206,1.058754,0.3642831,0.3689053,0.2216821,1.63046,0.7851446,0.2757329,-0.08793781,-0.05535214,-0.01962747,0.313309,-0.1246411,0.10746,0.3610103,-2.186072,-0.1843037,0.01643885,-2.044227,-0.5839251,-0.2018111,-0.04230072,-0.4327069,0.09937661,-0.004901586,0.6003022,0.2835781,-0.8854119,-0.1461063,0.3493361,0.2519375,0.1556359,-0.02630559,0.07917914,-0.3319858,0.5497252,0.8065274,-0.01030936,1.229378,-1.303101],
        [-0.04942752,0.738181,0.04374234,0.1111448,0.07372763,-1.066907,0.2194214,0.02630322,-0.06694177,0.1947218,-1.525268,-0.02141542,-0.2221447,-0.001281288,0.8165212,-1.444409,0.3484965,-0.1471151,0.1371089,0.6487488,-0.1447794,0.5173626,0.1353557,0.01629747,1.403049,-0.4857348,0.724517,0.05325205,-0.074566,0.02567463,0.1569974,-0.3250693,-1.94817,-0.4301618,-0.1621696,0.1363801,0.02664943,2.928082,0.1535881,0.000673207,-0.3562838,-0.6233575,0.03966434,-5.745681,0.4191441,0.2507229,0.01877513,-0.03239032,-0.1485691,-0.5457106,0.01261119,-0.2631764,-0.4056908,0.6471659,0.3369296,-0.3479422,-0.2916448,-0.538817,0.2383836,-0.518547,0.2230922,1.10923,-0.6987532,0.4708451,1.52547,1.018319],
        [-0.5553088,-0.6912572,-0.2381474,-0.2082943,0.0373354,-0.2250526,-0.3609852,-1.007507,-0.04656642,0.270843,0.3067213,1.572015,0.7412416,0.7722125,-0.09013726,0.9420721,-0.03607267,0.3072723,-0.1957534,0.10205,-0.6370238,-3.595083,0.3598726,0.3710401,-0.5439272,-0.08993268,-1.850613,-0.3237548,0.07778146,0.01128107,0.1147657,-0.4165233,0.04404394,-0.908583,-0.01773533,0.03171887,0.08511032,-2.538382,0.01852819,0.1486632,0.1224222,0.4624626,0.5628092,4.863401,0.5852433,-0.08909547,0.3451007,0.002718468,0.550832,0.007857709,0.004510669,0.1967968,0.5096814,0.830094,-0.3184541,0.906195,0.31421,-0.06971257,-0.1126666,0.1720329,0.374482,0.2539226,-0.0001862647,0.1288943,-3.393761,-0.9412119],
    ]
    static func score(_ values:[Double]) -> Double {
        var result = 0.0
        for row in weights {
            var sum = row[64]
            for i in values.indices { sum += row[i]*values[i] }
            result += max(0,sum)*row[65]
        }
        return result
    }
}

private enum JointRanker {
    // Generated by Training/train.py --joint. Each row contains the
    // input weights, bias and output weight for one hidden unit.
    private static let weights: [[Double]] = [
        [-0.252898,0.9347801,0.04572844,0.3157354,-0.02555427,-0.7222559,-0.9563299,0.2896373,-0.1167939,-0.2144322,0.8882389,-0.3898762,1.41593,0.02218855,-1.851198,1.318753,-0.2304266,0.7103321,-0.1074304,-0.5980981,0.0046197,0.07712641,0.0256077,0.2107461,-0.0158331,0.004954657,0.2637913,-0.9243775,-2.120493,0.1233727,0.8087212,-0.3493468,0.5707769,0.1294204,-0.1691815,-0.5899312,0.2004048,-2.332956,0.05989041,0.3078171,-0.4236464,1.885807,-0.1327253,-1.271165,0.4492357,0.1248795,0.06939237,-0.05492204,-0.6873341,-1.195443],
        [0.2814396,0.6934623,0.4580124,0.03293888,0.04966211,-0.1659615,0.4804531,0.2822768,0.2369329,-0.07716875,2.770492,0.1403789,-0.3654583,0.3780602,0.4963241,-0.6025597,0.3038108,-0.3024799,0.09801113,-0.5089636,0.2157713,-2.403005,0.3587708,1.838125,-0.3241873,-0.3439763,0.2328753,-0.005519427,0.9597568,-0.08992029,0.1875407,-0.3291685,0.1244548,-0.4198922,-0.03506014,-0.002568088,-0.1693603,-0.1311856,-0.162089,-0.2064526,0.3680561,1.17189,-0.367012,2.645376,-0.4833467,-0.142341,-0.1868445,0.006713957,-3.515747,-0.8871989],
        [-0.8018948,-0.01851095,-0.2853882,-0.2023983,0.1372615,1.871909,0.2279666,-0.7831604,0.2857869,-0.2380098,-1.216113,-0.2529654,-0.6028591,-0.1659216,-1.414918,-0.6302916,-0.3207854,0.3370867,-0.03393633,1.125567,0.1339649,-0.5862951,-0.01662185,-0.4037304,-0.237199,0.1197473,0.4405867,-0.2497963,3.267025,0.9078919,-2.162476,1.662064,-1.126344,0.7260856,0.08701607,-0.0176856,0.01489538,-1.470766,0.07656258,-0.4700333,0.2517546,1.271579,-0.924447,0.6678286,-1.499512,-0.2049239,-0.06049517,-0.001709479,1.143083,1.53028],
        [-0.6319121,-0.52186,-0.0967347,0.1247309,-0.06054033,-0.05292238,0.2741667,0.4800815,-0.4295115,-1.967686,1.395158,0.968461,1.848228,0.09663553,0.06785676,0.5184273,-0.7310461,-0.5367842,-0.1903501,0.1141812,-0.1052527,0.6709737,-0.07571752,0.01991324,0.4203867,0.1830897,0.1687431,0.8036196,-1.606271,0.06930037,1.744309,-0.7483891,2.00097,-0.4657928,0.03995294,-0.01651336,0.4597511,-1.292993,0.06031476,0.4425501,0.05702231,-2.08677,0.1773022,0.5741134,1.11461,0.4674295,0.3683096,-0.04065347,-1.599706,1.401688],
        [-0.6524983,0.1859413,-1.005281,-0.01909208,0.0222385,-0.9576466,0.3771775,0.9638858,0.1278414,-0.6921647,-1.714454,0.3368916,1.113847,-0.08371359,0.3130369,0.05191197,0.005353184,0.0946957,0.007260477,0.5753268,0.0003523562,0.04033506,0.05613016,-0.1533905,1.117648,-0.5049244,-0.3298768,-0.4865606,1.195285,1.077697,-0.6989682,-0.8554535,-0.9447679,-1.147596,-0.04341479,0.07419877,0.01657538,1.71792,-0.1307759,-0.1103278,0.1764307,-0.4063216,-0.6752787,-3.553489,-0.7721367,-0.2298658,-0.3400605,-0.01237962,4.656361,0.9026998],
        [-0.8644673,-0.3183525,-0.109762,-0.1538403,0.1533302,0.9158659,-0.01969776,-0.8512839,-0.2863841,-1.966024,-2.045108,-0.8417248,-0.6535906,-0.2084677,-2.345523,-1.246206,-0.1273721,0.3531257,0.2149281,1.241416,-0.3631404,0.2796464,-0.1226831,-0.1616298,-0.3534341,-0.2485969,0.2824624,-0.4172387,1.413814,-0.1134236,0.974541,0.2043999,0.6262813,0.6714391,-0.06107947,0.0008676512,-0.160317,1.865496,0.005473439,0.1395242,-0.3341702,-2.279731,-0.09326228,-1.569852,1.794436,-0.05524664,-0.09942809,0.05175454,1.958587,1.191551],
        [-0.04995753,0.7852486,0.06580661,-0.05640156,-0.0183323,2.882035,-0.5142126,-0.3921717,0.1791185,-0.9486083,-0.02418028,0.7550629,0.07638691,0.1494546,-1.938728,-0.8030308,-0.374315,-0.6261871,0.09936641,-0.722164,-0.5428202,-0.04400912,-0.001980818,0.4866393,-1.075185,-0.2016562,1.397743,-0.6652758,2.037054,-0.5306064,-1.021291,-0.287511,-2.735479,-0.04641074,0.1046305,-0.03212915,-0.2598154,2.004133,0.3857703,0.2431019,-0.08746837,2.190812,-0.2904703,-2.019307,0.2575215,-0.006014012,0.0693507,-0.02707959,4.356184,1.145612],
        [-1.817108,-0.5192545,0.2418003,-0.3309459,0.008570442,0.08880299,-0.1321186,-0.9616007,0.2193674,-3.28631,1.090233,0.7738019,-0.03168157,-0.06624113,-2.1271,-0.1537859,0.01437401,-0.2126395,0.09590402,1.11106,0.3990807,0.08018507,0.3254893,0.1365496,0.5518908,0.4978983,0.6853306,0.5363585,0.3812104,0.125366,-0.02421225,-1.362526,0.3315456,-0.3108452,0.04375078,-0.08819734,0.122022,-0.4659192,0.1284443,0.2101492,0.28727,1.769898,0.7247604,7.977763,-1.908046,-0.1431814,-0.02468007,-0.01182469,2.384019,1.200703],
        [0.233008,-0.2121096,0.4803855,0.0859672,0.1254854,-1.411132,-0.6085255,0.4351854,0.2767679,0.3680338,1.462653,-0.427102,-0.7610234,-0.3121168,1.71494,0.1300909,0.06983131,-0.01068169,-0.1810004,0.2682455,0.1823394,0.8877628,-0.1718193,-0.6510791,-0.4405436,0.02159683,-0.4050125,0.03962017,-2.198472,-0.1313939,-0.200787,0.8376837,1.300887,0.7742476,-0.05913167,0.1265524,0.2240741,0.5700861,-0.0924127,0.5448342,-0.2132972,0.8071887,0.1003939,2.937804,2.08129,-0.07700164,0.09771465,0.125172,-5.646418,-1.250901],
        [0.06389732,-1.116562,-0.8042602,0.1877049,-0.0008979116,0.2868919,0.6983772,0.7938336,-0.4778454,-0.4454365,0.1096433,0.0260129,0.02110309,-0.1472576,1.104579,-0.2076112,-0.1848319,-0.2850958,0.1183325,0.8640651,0.7019237,-0.1035468,0.6906206,0.02895112,-0.9608331,1.741432,-0.4048192,0.265016,-1.061668,0.1193345,-0.08138797,0.6203563,-0.6217371,0.0140726,0.04809577,-0.05965552,-0.02464921,1.772642,-0.5336411,0.07658318,0.08119257,-0.2917523,-0.7485149,4.828537,0.3043091,0.3826026,-0.05211511,0.01355209,0.2145684,0.8689024],
        [-0.7171773,0.3644366,0.1148495,0.1997169,0.0007827412,-0.4790822,0.2318607,-0.6145948,0.07790492,-0.661003,-1.294099,-0.01836555,-0.4646822,0.3280219,1.050023,-0.1407645,-0.3482283,-0.008166147,0.160367,1.918169,-0.2013704,-0.0247203,-0.05601383,0.01086476,0.3664944,0.6386295,-0.8323105,-0.9727028,-0.8003738,0.20142,-0.5463328,0.01212561,-2.221015,-0.6109017,0.05724379,0.05119355,-0.4520441,3.114639,0.2433598,0.04836571,-0.01342542,-0.6751919,-0.09626817,-7.751105,-1.582242,0.4324936,0.01314581,0.0176959,2.096698,0.8840206],
        [-0.4208223,-0.0693707,0.3997344,-0.0177239,0.03840717,-0.5169642,0.362233,-1.087997,-0.7067771,-0.1921465,0.4669447,0.2926373,-0.2913105,0.333221,0.9116491,-0.2555146,-0.6299647,-0.2391764,-0.2161753,0.405514,0.8717229,0.201189,-0.1745608,0.1624373,1.53578,0.02108215,0.1523383,0.5173773,-0.9180598,-1.009088,0.1735936,-0.1108475,-1.713501,0.3914592,-0.1376103,0.1125785,0.124552,-2.776497,-0.07650266,-0.1004266,-0.6413456,0.1435429,-0.4342999,-1.251859,1.481802,-0.1176285,0.09675422,0.0205542,3.359582,0.8424766],
        [1.141023,-1.333408,0.3867183,-0.2752546,0.005042358,-0.01108896,-0.5281014,-0.8011947,-0.0005957503,1.369689,2.987054,-0.1230181,-0.5820962,0.2650085,2.248266,-0.888402,0.6509938,-0.1309343,-0.01282436,-0.7825034,0.2158704,0.9189289,-0.07087982,-1.118127,-0.03442561,-0.1250866,-0.2974777,1.304397,0.7659683,-0.1711353,0.3504268,-0.1438223,0.9336849,-0.3068269,-0.01740597,-0.0854795,-0.1403918,0.2782013,-0.1098194,-0.1999032,0.4915414,0.1081053,0.5719631,1.980734,-1.294935,-0.08782059,0.002326106,0.0002445431,-1.96644,-1.039816],
        [0.5541519,1.052459,-1.281202,0.3084764,0.1064074,1.819324,0.9119993,0.9288482,-0.07451213,0.5346394,0.5657081,-0.9336602,-0.6485996,-0.2739214,0.08627507,0.01812407,0.0707366,0.3416262,0.2900064,-0.7465559,0.08641233,0.1623081,0.02967732,0.352863,-0.5160927,0.110767,-0.2986173,0.1935211,0.2240196,0.2746037,-1.431106,0.01686126,-0.4403823,0.6219625,0.05536427,0.06138111,0.1136545,-0.3395153,0.001516959,-0.04798934,0.0599502,-1.56936,-0.4593813,-0.8233215,0.348725,0.1886472,0.6585726,-0.01203658,-1.491914,1.368734],
        [-1.234511,0.3241273,-0.4185265,-0.1396668,-0.00514521,-0.1090943,0.4766224,-0.1964974,-0.08504458,-1.286502,-0.808673,0.04759881,-0.1714227,-0.2456824,-1.36569,-0.2021647,0.2469624,0.2644884,0.05685394,0.521041,-0.7269247,0.7223204,-0.384594,-0.3035167,0.02699923,-0.05747777,0.1543157,-0.02233031,-1.667067,-0.2972151,0.2355344,-0.2564531,-0.3561029,-0.09178046,-0.01257209,0.05040523,0.1613857,-3.615313,0.6266611,-0.126193,-0.6574612,-1.229733,0.05795465,0.1376406,2.497719,0.229432,-0.07238057,-0.03088212,4.914527,0.6688577],
        [-0.2724083,0.5175428,-0.01397493,0.3644323,-0.04603725,-0.4465949,-0.5648543,1.250454,-0.4339989,-0.266464,-5.991648,-0.2520095,-0.2544648,0.0350963,0.07935881,-0.05334906,-0.2649351,-0.0336504,-0.02624717,0.4595779,-0.3994819,0.153525,0.1531404,-0.2781958,-0.670107,0.18243,-0.1221319,-0.474926,1.862999,0.9582988,0.5636842,1.614086,-0.8657027,0.4460357,-0.008771908,0.02487133,-0.4567868,-2.085124,0.02964984,0.06701635,-0.3116316,1.210432,0.1393822,0.6897676,0.5890472,-0.3396987,-0.1968943,-0.02944593,-1.704842,-1.275109],
    ]

    static func score(_ values:[Double]) -> Double {
        var result = 0.0
        for row in weights {
            var sum = row[48]
            for i in values.indices { sum += row[i]*values[i] }
            result += max(0,sum)*row[49]
        }
        return result
    }
}

// Resolve ambiguous two-letter strokes. The opening row is specific
// to a single preceding word. A longer phrase uses the general row
// and the neural reading of both preceding words.
private struct SwipePairContext: Decodable {
    let counts: [String:[String:Int8]]
    let choice: SwipeDecision

    func margin(_ lead:String, _ other:String, previous:String, opening:Bool,
                original:[Double], candidate:[Double], comparison:[Double],
                motion:Double, protected:Bool) -> Double {
        let a = original, b = candidate
        // Respect a precise start, a plausible conversational shortcut
        // and a word well supported by the preceding phrase.
        let phrase = b[13]-a[13], pair = b[14]-a[14]
        // When only the first key differs, e.g. in/on, the same lift
        // supports both words. Only reconsider a near-tie at the start.
        let startTolerance = lead.last == other.last ? 0.08 : 0.25
        guard max(b[0],b[1]) < 1, b[0] < a[0]+startTolerance,
              phrase+pair >= -1.5 || b[16] > 0.6,
              b[19] == 0 || phrase >= -0.5 else { return -.infinity }
        if protected {
            // A shortcut such as "ig" should not turn into "if" just
            // because ordinary prose is much more common in training.
            guard max(a[0],a[1]) > 0.55, b[1] < a[1]+0.35,
                  b[16] > 0.6 || (phrase+pair > 1 && b[1]+0.2 < a[1])
            else { return -.infinity }
        }

        let row = (opening ? counts["^"+previous] : nil) ?? counts[previous]
        let left = Double(row?[lead] ?? 0)*0.1, right = Double(row?[other] ?? 0)*0.1
        // Same order as Training/pairs.py. Share the direction, drift and
        // language measurements already computed for the motion model.
        var x = [comparison[1],comparison[3],comparison[4],comparison[5],
                 comparison[7],comparison[8],motion,opening ? 1.0 : 0.0]
        x.reserveCapacity(38)
        for f in [a,b] {
            x += [f[0],f[1],f[2],f[3],f[9],f[10],f[13],f[14],f[16],f[17],f[19],f[20]]
        }
        x += [left,right,right-left,phrase,pair,b[16]-a[16]]
        let threshold = protected ? 1.25 : (right-left > 1.5 ? 0.4 : 0.8)
        return choice.score(x)-threshold
    }
}

// The suffix classes and their order are shared with Training/endings.py.
// These are spelling patterns, not a grammatical tagger. Compare a pair
// only when both spellings are already plausible readings of this stroke.
private struct SwipeEnding: Decodable {
    let cues: [String:[Int8]]
    let choice: SwipeDecision

    static func split(_ word:String) -> (stem:Substring,form:Int)? {
        guard word.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        var stem = word[...], form = 0
        if word.hasSuffix("ers") { form = 1; stem = word.dropLast(3) }
        else if word.hasSuffix("ing") { form = 2; stem = word.dropLast(3) }
        else if word.hasSuffix("ed") { form = 3; stem = word.dropLast(2) }
        else if word.hasSuffix("er") { form = 4; stem = word.dropLast(2) }
        else if word.hasSuffix("s") && !word.hasSuffix("ss") { form = 5; stem = word.dropLast() }
        if (1...4).contains(form), stem.utf8.count >= 3, stem.last == stem.dropLast().last {
            stem = stem.dropLast()
        }
        if stem.last == "e" { stem = stem.dropLast() }
        return stem.utf8.count < 3 ? nil : (stem,form)
    }

    struct Reading {
        let word:String
        let score, prior, distance, likelihood, frequency, phrase:Double
        let form:Int
    }

    func score(_ a:Reading,_ b:Reading,after prev:String) -> Double {
        let context = cues[prev]
        func cue(_ form:Int) -> Double {
            guard let context, context.indices.contains(form) else { return 0 }
            return Double(context[form])*0.1
        }
        let left = cue(a.form), right = cue(b.form)
        let lift = right-left
        let signal = b.likelihood-a.likelihood
        // Require either a clear difference in the key sequence or
        // contextual support. Avoid displacing a familiar ending for
        // a rare spelling when only the sequence model favors it.
        guard b.distance < 1.2, signal > -2.5, lift > -0.75,
              lift >= 0.75 || signal > 2.5,
              b.prior >= 0 || lift >= 0.75 || (b.distance < 0.5 && signal > 2.5)
        else { return -.infinity }
        // A plural is often optional. Require evidence of its final S,
        // and preserve familiar words when the number is unclear.
        if b.form == 5 && signal < 1 { return -.infinity }
        if (a.form == 5 && b.form == 0) || (a.form == 0 && b.form == 5) {
            guard lift >= 0.75 || (b.distance+0.35 < a.distance && b.prior >= a.prior-3)
            else { return -.infinity }
        }
        let x = [b.score-a.score,min(5,a.score),min(5,b.score),a.prior,b.prior,b.prior-a.prior,
                 a.distance,b.distance,b.distance-a.distance,min(a.likelihood+40,40),min(b.likelihood+40,40),
                 min(15,max(-15,signal)),left,right,lift,Double(a.word.utf8.count),
                 Double(b.word.utf8.count-a.word.utf8.count),a.word.last == b.word.last ? 1.0 : 0.0,
                 a.frequency,b.frequency,a.phrase,b.phrase]
        return choice.score(x)
    }
}

// A small binary network shared by the candidate selection stages.
// Each stage has its own input features and trained parameters.
// Two quantized distributions over 16 learned word classes. Their
// overlap estimates how much more likely this word is after the cue
// than in isolation. Missing vocabulary contributes no evidence.
private struct SwipeFluency: Decodable {
    let data: Data
    let prior: [Double]
    let decision: SwipeDecision
    func lift(previous:Int, word:Int, count:Int) -> Double {
        guard previous > 0, word > 0, previous < count, word < count,
              prior.count == 16, data.count == count*32 else { return 0 }
        let a = 16*previous, b = 16*(count+word)
        var ratio = 0.0
        for j in 0..<16 {
            let joint = Double(data[a+j])*Double(data[b+j]) / 65025
            ratio += joint*joint / prior[j]
        }
        return log(min(25,max(0.04,ratio)))
    }

    // A strong class association alone isn't enough. Check the phrase
    // networks, endpoint accuracy and the independent motion reading.
    func margin(_ x:[Double], cue:Double, lift:Double, shortcut:Bool) -> Double {
        let phrase = x[68]+x[69], next = x[59]+x[60], signal = x[76]
        let threshold:Double
        if shortcut {
            guard max(x[13],x[14]) >= 0.52, x[14] > 0.40,
                  next >= 1.5 || x[63] >= 0.6 else { return -.infinity }
            threshold = 1.15
        } else {
            guard phrase >= 0, lift >= 1.45 || (phrase >= 4 && x[77] <= 0),
                  signal >= -1 || (phrase >= 6 && x[70] >= 0),
                  x[28] < 4 || next >= 1.4 || signal >= 3 else { return -.infinity }
            if next > 2 && phrase > 3 && cue > 0.7 && lift > 2 {
                threshold = -0.65
            } else {
                threshold = phrase > 3 || signal > 1 ? 0.2 : 0.75
            }
        }
        return decision.score(x)-threshold
    }
}

// Compare the left and right keys in a fixed order, independent of the
// decoder's initial preference. For the tense pair the thumb turns at A.
// For the two-key pairs, use the shared final key to estimate lateral bias.
private struct NeighborSwipe {
    let left, right: String
    let isLeft: Bool
    var other:String { isLeft ? right : left }
    init?(_ word:String) {
        switch word {
        case "has","had": (left,right) = ("has","had")
        case "in","on": (left,right) = ("in","on")
        #if DUCKING_TRAIN_NEIGHBORS
        // Additional examples of horizontal drift at the starting key.
        case "us","is": (left,right) = ("us","is")
        case "if","of": (left,right) = ("if","of")
        #endif
        default: return nil
        }
        isLeft = word == left
    }

    func features(_ points:[Point],length:Double,deviation:Double) -> [Double] {
        let turn = left == "has"
        let keys = Layout.path(left)
        let shared = turn ? keys[0] : keys[1]
        let boundary = turn ? keys[2] : keys[0]
        let end = points.count-1
        let p = points[turn ? end : 0], q = points[turn ? 0 : end]
        let dx = p.x-boundary.x-0.5, dy = p.y-boundary.y
        let bias = q.x-shared.x
        let k = turn ? points.indices.min(by:{ points[$0].x < points[$1].x })! : end
        let pivot = points[k]
        let offset = pivot.x-(turn ? keys[1].x : shared.x)
        let count = Double(end)
        var values = [turn ? 1.0:0.0,left == "in" ? 1:0,left == "us" ? 1:0,left == "if" ? 1:0,
                      dx,dy,bias,q.y-shared.y,dx-bias,dx-offset,offset,pivot.y-shared.y,
                      Double(k)/count,log(count),abs(dx),abs(dy)]
        for step in [1,2,max(1,end/6),max(1,end/3)] {
            let near = points[turn ? end-step : step]
            values += [near.x-p.x,near.y-p.y]
        }
        var dwell = 0.0, stretch = 0.0
        for j in 0...end/2 {
            let here = points[turn ? end-j : j]
            dwell += max(0,1-p.distance(here)/0.5)
            stretch = max(stretch,here.x-p.x)
        }
        values += [dwell/count,stretch,length,deviation]
        return values
    }

    struct Cues {
        let phrase, association, chat:Double
    }

    func replace(_ x:[Double],using model:SwipeDecision,previous:String,before:String?,
                 lead:Cues,alternative:Cues,gap:Double) -> Bool {
        let direction = isLeft ? 1.0 : -1.0
        let score = model.score(x)
        guard score.isFinite else { return false }
        let movement = direction*score, crossing = direction*x[4]
        if left == "has" {
            // Keep agreement and explicit tense cues. When both tenses
            // fit, measure the return from A as well as the lift itself.
            let modifiers = ["both","all","also","already","just","still","ever","never","really","always"]
            let subject = modifiers.contains(previous) ? before ?? previous : previous
            guard lead.chat <= 0.8, !subject.isEmpty, !["we","i","you","they"].contains(subject),
                  !["already","recently","just","ever","never","now","still","always"].contains(subject),
                  alternative.association >= -0.25 || alternative.association >= lead.association else { return false }
            if max(lead.association,alternative.association) < 0.4 { return movement > 1.8 }
            let relative = direction*x[9]
            if lead.phrase-alternative.phrase > 1 || lead.chat > 0.55 {
                return movement > 1.5 && crossing > 0.14 && relative > 0.2
            }
            return movement > 1 && crossing > 0.05 && relative > 0.1 && crossing < 0.78
        }
        // For a particle such as "turn on", a familiar phrase can
        // break a tie at I/O. A clear landing still takes precedence.
        guard lead.chat <= 0.3, crossing > -0.2 else { return false }
        if alternative.chat > 0.6 {
            // Both "log in" and "log on" occur frequently. Only use
            // the phrase cue in the narrow band where the motions tie.
            if min(lead.association,alternative.association) > 1.4 {
                return movement > -0.4 && crossing > -0.08
            }
            return movement > -1.2
        }
        if alternative.association > 1.4, alternative.association-lead.association > 1,
           alternative.phrase-lead.phrase > 0.4 { return movement > -0.3 }
        return movement > 1.1 && lead.association <= 0.5 && lead.phrase <= 0.5 && gap < 2.8
    }
}

// Compact evidence for spelling plausibility, independent of the
// conversational vocabulary. A zero marks the start or end of a word.
private struct SpellingEvidence: Decodable {
    let short, windows:Data

    let extra:Set<String>?
    let neighboringForms:Set<String>?

    private func rank(_ text:String) -> Int {
        guard short.count == 26*26*26, text.utf8.count == 3 else { return 255 }
        var index = 0
        for c in text.utf8 {
            guard (97...122).contains(c) else { return 255 }
            index = index*26+Int(c-97)
        }
        return Int(short[index])
    }

    func attested(_ text:String) -> Bool {
        rank(text) != 255 || extra?.contains(text) == true
    }

    func protects(_ raw:String, against word:String) -> Bool {
        guard word.utf8.count == 3 else { return false }
        let source = rank(raw)
        // For an attested three-letter spelling require the alternative
        // to have a rank number at least eight times smaller.
        return source != 255 && source-rank(word) < 24
    }

    // Return starts of the first and last unattested four-letter sequences.
    // A single substituted key must be able to explain both.
    func unusual(_ input:[UInt8]) -> (first:Int,last:Int,count:Int)? {
        guard windows.count == (27*27*27*27+7)/8 else { return nil }
        var code = 0, first = 0, last = 0, count = 0
        for i in 0...input.count {
            let c = i == input.count ? 0 : Int(input[i])-96
            guard (0...26).contains(c) else { return nil }
            code = (code % (27*27*27))*27+c
            if i >= 2 && windows[code/8] & (1 << (code%8)) == 0 {
                if count == 0 { first = i-3 }
                last = i-3
                count += 1
            }
        }
        return count == 0 ? nil : (first,last,count)
    }
}

private struct SwipeDecision: Decodable {
    let weights: [[Double]]
    let bias: Double

    func score(_ x:[Double]) -> Double {
        var score = bias
        for row in weights {
            guard row.count == x.count+2 else { return -.infinity }
            var value = row[x.count]
            for i in x.indices { value += row[i]*x[i] }
            score += max(0,value)*row[x.count+1]
        }
        return score
    }
}

// Predict likely short paths independently of the endpoint buckets.
// The first output represents words outside the classifier vocabulary.
private struct StrokeRecognizer {
    struct Parameters: Decodable {
        struct Layer: Decodable {
            let data: Data
            let scales, bias: [Float]
        }
        let selection: SwipeDecision?
        let words: [String]
        let layers: [Layer]
    }

    private struct Dense {
        let weights, bias: [Float]
        init?(_ layer:Parameters.Layer, input:Int, output:Int) {
            guard layer.scales.count == output, layer.bias.count == output,
                  layer.data.count == input*output else { return nil }
            bias = layer.bias
            weights = layer.data.enumerated().map { i, byte in
                Float(Int8(bitPattern:byte))*layer.scales[i/input]
            }
        }

        func callAsFunction(_ x:[Float], rectify:Bool = true) -> [Float] {
            var result = [Float](repeating:0,count:bias.count)
            vDSP_mmul(weights,1,x,1,&result,1,vDSP_Length(result.count),1,vDSP_Length(x.count))
            for i in result.indices {
                let z = result[i]+bias[i]
                result[i] = rectify ? max(0,z) : z
            }
            return result
        }
    }

    private let words:[String]
    private let labels:Set<String>
    private let selection:SwipeDecision?
    private let first, second, final:Dense

    init?(_ p:Parameters) {
        guard p.layers.count == 3, (2...1024).contains(p.words.count), p.words.first == "?",
              let first = Dense(p.layers[0],input:96,output:96),
              let second = Dense(p.layers[1],input:96,output:96),
              let final = Dense(p.layers[2],input:96,output:p.words.count) else { return nil }
        self.first = first
        self.second = second
        self.final = final
        guard p.words.dropFirst().allSatisfy({ $0.utf8.count <= 12 && Layout.path($0).count >= 2 }) else { return nil }
        words = p.words
        labels = Set(p.words)
        selection = p.selection
    }

    // A closed vocabulary cannot weigh a specialist term it never
    // learned. A near spelling may still be useful as an alternative.
    func preserveSpecific(_ word:String,over other:String,listed:Bool) -> Bool {
        guard word.utf8.count >= 5, !labels.contains(word) else { return false }
        if listed { return true }
        guard word.utf8.count == other.utf8.count else { return false }
        return zip(word.utf8,other.utf8).filter { $0 != $1 }.count <= 1
    }

    func confidence(_ features:[Double],original:String,candidate:String) -> Double {
        guard let selection else { return -.infinity }
        var x = features
        x += [labels.contains(original) ? 1:0, Double(original.utf8.count), Double(candidate.utf8.count),
              original.first == candidate.first ? 1:0, original.last == candidate.last ? 1:0,
              features[6]-features[17],features[7]-features[18],features[8]-features[19]]
        return selection.score(x)
    }

    func recognize(_ points:[Point], trail:[Point], length:Double) -> (word:String,margin:Double)? {
        guard points.count >= 6, trail.count == 24, (0.25...15).contains(length) else { return nil }
        var input = [Float](repeating:0,count:96)
        for (i,p) in trail.enumerated() {
            input[i] = Float(p.x)
            input[i+24] = Float(p.y)
        }
        // Sample both by distance and by event order, keeping the
        // speed and direction changes that an arc-length path loses.
        var last = points[0]
        for i in 0..<12 {
            let t = Double(i)*Double(points.count-1)/11
            let a = points[Int(t)], b = points[min(points.count-1,Int(t)+1)]
            let u = t-Double(Int(t))
            let p = Point(a.x+u*(b.x-a.x),a.y+u*(b.y-a.y))
            input[48+i] = Float(p.x)
            input[60+i] = Float(p.y)
            if i > 0 {
                input[71+i] = Float(p.x-last.x)
                input[82+i] = Float(p.y-last.y)
            }
            last = p
        }
        input[94] = Float(length)
        input[95] = Float(length-points[0].distance(last))
        let logits = final(second(first(input)),rectify:false)
        var best = 0, next = -Float.infinity
        for i in 1..<logits.count {
            if logits[i] > logits[best] {
                next = logits[best]
                best = i
            } else { next = max(next,logits[i]) }
        }
        guard best > 0 else { return nil }
        return (words[best],Double(logits[best]-next))
    }
}

// The transcript identifies keys, not the moment a finger intended each
// one. CTC sums every possible alignment of a spelling to the 32 frames.
// Apostrophes and consecutive repeated letters share the same physical path.
private struct KeySequence {
    private struct Layer {
        let weights, bias:[Float]
        init?(_ data:StrokeRecognizer.Parameters.Layer, input:Int, output:Int) {
            guard data.scales.count == output, data.bias.count == output,
                  data.data.count == input*output else { return nil }
            bias = data.bias
            // Transpose once for frame-major batches at inference time.
            weights = (0..<(input*output)).map { i in
                let row = i % output
                return Float(Int8(bitPattern:data.data[row*input+i/output]))*data.scales[row]
            }
        }
        func batch(_ x:[Float],rows:Int,rectify:Bool = true) -> [Float] {
            let width = bias.count, columns = x.count/rows
            var y = [Float](repeating:0,count:rows*width)
            vDSP_mmul(x,1,weights,1,&y,1,vDSP_Length(rows),vDSP_Length(width),vDSP_Length(columns))
            for i in stride(from:0,to:y.count,by:width) {
                for j in bias.indices {
                    let v = y[i+j]+bias[j]
                    y[i+j] = rectify ? max(0,v) : v
                }
            }
            return y
        }
    }
    private let input, hidden, head:Layer
    private let temporal:Layer?
    private static let alphabet = Layout.path("abcdefghijklmnopqrstuvwxyz")
    private static let frames = 32

    init?(_ parameters:[StrokeRecognizer.Parameters.Layer]) {
        guard (3...4).contains(parameters.count),
              let x = Layer(parameters[0],input:51,output:64),
              let y = Layer(parameters[parameters.count-1],input:48,output:27) else { return nil }
        if parameters.count == 4 {
            guard let t = Layer(parameters[1],input:192,output:64),
                  let h = Layer(parameters[2],input:192,output:48) else { return nil }
            temporal = t
            hidden = h
        } else {
            guard let h = Layer(parameters[1],input:64,output:48) else { return nil }
            temporal = nil
            hidden = h
        }
        input = x
        head = y
    }

    // Temporal convolutions at offsets 1 and 3 cover a nine-frame window.
    // Gather the three channels into one matrix for a single vDSP call.
    // At each edge, leave missing frames at zero just as in training.
    private func neighbors(_ x:[Float], step:Int) -> [Float] {
        let n = Self.frames, width = x.count/Self.frames
        var rows = [Float](repeating:0,count:x.count*3)
        x.withUnsafeBufferPointer { source in
            rows.withUnsafeMutableBufferPointer { dest in
                for t in 0..<n {
                    for j in 0..<3 {
                        let k = t+(j-1)*step
                        guard k >= 0, k < n else { continue }
                        (dest.baseAddress!+(3*t+j)*width).update(from:source.baseAddress!+k*width,count:width)
                    }
                }
            }
        }
        return rows
    }

    func read(_ points:[Point]) -> Reading? {
        let n = Self.frames
        guard points.count >= 6 else { return nil }
        var distance = [0.0]
        distance.reserveCapacity(points.count)
        for i in 1..<points.count {
            distance.append(distance[i-1]+points[i].distance(points[i-1]))
        }
        guard let length = distance.last, length > 0.45 && length < 68 else { return nil }
        // Event order preserves dwell. Distance prevents long stationary
        // stretches from absorbing the entire frame budget.
        let step = 0.6/Double(points.count-1), scale = 0.4/length
        var curve = [Point]()
        curve.reserveCapacity(n)
        var j = 1
        for i in 0..<n {
            let t = Double(i)/Double(n-1)
            while j < points.count-1 && Double(j)*step+distance[j]*scale < t { j += 1 }
            let low = Double(j-1)*step+distance[j-1]*scale
            let f = (t-low)/(step+(distance[j]-distance[j-1])*scale)
            let a = points[j-1], b = points[j]
            curve.append(Point(a.x+f*(b.x-a.x),a.y+f*(b.y-a.y)))
        }
        let count = Float(log1p(Double(points.count))/4), extent = Float(log1p(length)/3)
        var x = [Float]()
        x.reserveCapacity(n*51)
        for (i,p) in curve.enumerated() {
            for key in Self.alphabet { x.append(Float(max(0,1.65-key.distance(p)))) }
            x.append(Float((p.x-5)/4))
            x.append(Float((p.y-1.5)/1.5))
            x.append(Float(i)/Float(n-1))
            x.append(i == 0 ? 1:0)
            x.append(i == n-1 ? 1:0)
            x.append(count)
            x.append(extent)
            for offset in [-1,1,-3,3,-6,6] {
                let q = curve[max(0,min(n-1,i+offset))]
                x.append(Float(q.x-p.x))
                x.append(Float(q.y-p.y))
                x.append(Float(q.distance(p)))
            }
        }
        let first = input.batch(x,rows:n)
        let h:[Float]
        if let temporal {
            let local = temporal.batch(neighbors(first,step:1),rows:n)
            h = hidden.batch(neighbors(local,step:3),rows:n)
        } else {
            h = hidden.batch(first,rows:n)
        }
        let logits = head.batch(h,rows:n,rectify:false)
        // Divide by each frame's largest value. All spellings share
        // the same normalizer, which cancels in a likelihood ratio.
        var scores = [Double]()
        scores.reserveCapacity(logits.count)
        for t in stride(from:0,to:logits.count,by:27) {
            let row = logits[t..<(t+27)], peak = row.max()!
            for v in row { scores.append(exp(max(-20,Double(v-peak)))) }
        }
        return Reading(scores:scores)
    }

    struct Reading {
        let scores:[Double]

        // A bit per frame gives a cheap necessary condition for a
        // plausible CTC alignment. Consecutive identical letters share
        // one key. Blank frames can separate any two visits.
        struct Masks {
            var keys = [UInt32](repeating:0,count:26)
            var start = UInt32(0), end = UInt32(0)
            func accepts(_ word:String) -> Bool {
                var available = UInt32.max, last = UInt8(0)
                for byte in word.utf8 where byte != 39 && byte != last {
                    guard byte >= 97 && byte <= 122 else { return false }
                    let slots = keys[Int(byte-97)] & available
                    if slots == 0 { return false }
                    available = UInt32.max << (slots.trailingZeroBitCount+1)
                    last = byte
                }
                return true
            }
        }

        func alignmentMasks() -> Masks {
            var masks = Masks()
            var left = 1.0, right = 1.0
            for frame in 0..<frames {
                let t = frame*27, u = (frames-1-frame)*27
                for j in 0..<26 {
                    let p = scores[t+j+1]
                    if p > 0.0006 { masks.keys[j] |= 1 << frame }
                    if left*p > 0.0015 { masks.start |= 1 << j }
                    if right*scores[u+j+1] > 0.0015 { masks.end |= 1 << j }
                }
                left *= scores[t]
                right *= scores[u]
            }
            return masks
        }

        func likelihood(_ word:String) -> Double? {
            var labels = [0]
            for c in word.utf8 where c != 39 {
                guard (97...122).contains(c) else { return nil }
                let key = Int(c)-96
                if labels.count == 1 || labels[labels.count-2] != key {
                    labels.append(key)
                    labels.append(0)
                }
            }
            guard (5...33).contains(labels.count) else { return nil }
            var mass = [Double](repeating:0,count:labels.count)
            mass[0] = 1
            for t in 0..<frames {
                // Descending order keeps the preceding frame intact.
                for i in stride(from:min(labels.count-1,2*t+1),through:1,by:-1) {
                    var total = mass[i]+mass[i-1]
                    if i > 1 && labels[i] != 0 { total += mass[i-2] }
                    mass[i] = total*scores[27*t+labels[i]]
                }
                mass[0] *= scores[27*t]
            }
            return log(mass[labels.count-2]+mass[labels.count-1])
        }
    }
}

// Separate from gesture geometry. Compare the odds of a common word
// after the current prefix to its general frequency. Rare and unknown
// candidates share a neutral reference, and never require a full softmax.
private final class SwipeLanguage {
    private struct Matrix: Decodable {
        let scale: Float
        let data: Data
        var values: [Float] { data.map { Float(Int8(bitPattern:$0))*scale } }
    }
    // The trained comparison is distilled into a sparse lookup. Both
    // spellings share one set of scores, with opposite signs.
    private struct DoubleLetter: Decodable {
        let other: String
        let scores: [String:Int]
        let left: [String:Int]
        let opening: [String:Int]?
    }
    // Shared across pairs. No tagging or language-model pass on the UI thread.
    private struct Roles: Decodable {
        let verbs, predicates, subjects, clauses: Set<String>
    }
    private let roles: Roles?
    private let doubles: [String:DoubleLetter]
    private let single: [String:String]

    func paired(_ word:String,_ other:String) -> Bool {
        doubles[word]?.other == other || single[word] == other
    }

    func hasApostrophePair(_ word:String) -> Bool {
        doubles[single[word] ?? word]?.other.contains("'") == true
    }

    func apostrophe(after previous:String, for word:String, before:String? = nil) -> String? {
        let key = single[word] ?? word
        guard let pair = doubles[key], pair.other.contains("'") else { return nil }
        if let vote = pair.left[previous] { return vote > 0 ? pair.other : key }
        // A determiner and a subject give independent evidence for the
        // singular verb in phrases such as "the website lets you".
        if key == "lets", let before,
           ["the","a","an","this","that","my","his","her","your","our","their"].contains(before),
           roles?.subjects.contains(previous) == true { return key }
        return nil
    }

    func spellingChoice(_ word:String, previous:String, right:String, partial:Bool = false) -> String? {
        let key = single[word] ?? word
        guard let pair = doubles[key] else { return nil }
        let direction = key == word ? 1 : -1
        if pair.left[previous] == -direction { return word }
        // A following modifier can begin a possessive phrase ("its only
        // flaw"). Suppress unrelated repairs such as "is only" as well.
        if key == "its", ["only","still","very","quite","too","most","more"].contains(right) { return word }
        guard let value = pair.scores[right] ?? (previous.isEmpty ? pair.opening?[right] : nil) else {
            // Distributional roles generalize to words that rarely appear
            // with this contraction. Require a complete continuation and
            // keep ambiguous mid-sentence subjects out of this fallback.
            guard !partial, let roles else { return nil }
            switch key {
            case "were", "its":
                if (previous.isEmpty || pair.left[previous] == 1 || (key == "its" && roles.clauses.contains(previous))),
                   roles.predicates.contains(right) { return pair.other }
            case "well", "ill", "lets":
                if (previous.isEmpty || pair.left[previous] == 1),
                   roles.verbs.contains(right) { return pair.other }
            default: break
            }
            return nil
        }
        // Both "they were working" and "we're working" fit this
        // predicate. Don't infer a missing subject in mid-sentence.
        if key == "were", !previous.isEmpty, pair.left[previous] == nil, value > 0 { return word }
        // "We'll play" and "well played" disagree until the word ends.
        // Defer the preview while an opposing continuation is possible.
        if partial && pair.opening != nil && pair.scores.contains(where:{
            $0.value != value && $0.key.hasPrefix(right)
        }) { return word }
        return value > 0 ? pair.other : key
    }

    private struct Window: Decodable {
        let embedding, weights, head: Matrix
        let bias, offsets: [Float]
    }
    private let window: Window?
    // The network shares the base vocabulary IDs. Keep matrices in int8
    // form and decode only the five input rows and competing output rows.
    func laterChoice(_ keys:[String],left:[String],right:[String]) -> String? {
        guard let w = window, let last = input[right[2]], last > 1,
              let base = output[keys[0]], candidates[keys[0]] != nil else { return nil }
        let alternatives = keys.dropFirst().compactMap { key -> (String,Int)? in
            guard let id = output[key], candidates[key] != nil else { return nil }
            return (key,id)
        }
        guard !alternatives.isEmpty else { return nil }
        let indices = Array(([1,1]+left.suffix(2).map { input[$0] ?? 0 }).suffix(2)) +
            [input[right[0]] ?? 0,input[right[1]] ?? 0,last]
        let width = Self.width, units = Self.units
        var vector = [Float]()
        vector.reserveCapacity(width*5)
        for i in indices {
            for j in 0..<width {
                vector.append(Float(Int8(bitPattern:w.embedding.data[i*width+j]))*w.embedding.scale)
            }
        }
        let unknown = w.embedding.data.prefix(width).map { Float(Int8(bitPattern:$0))*w.embedding.scale }
        var full = w.bias, masked = w.bias
        let scale = w.weights.scale
        w.weights.data.withUnsafeBytes { raw in
            let weights = raw.bindMemory(to:Int8.self)
            for i in 0..<units {
                let start = i*5*width
                var sum:Float = 0
                for j in 0..<(4*width) { sum += vector[j]*Float(weights[start+j]) }
                var partial = sum
                for j in (4*width)..<(5*width) {
                    let weight = Float(weights[start+j])
                    sum += vector[j]*weight
                    partial += unknown[j-4*width]*weight
                }
                full[i] = max(0,w.bias[i]+sum*scale)
                masked[i] = max(0,w.bias[i]+partial*scale)
            }
        }
        func scores(_ id:Int) -> (Float,Float) {
            var a = w.offsets[id], b = a
            for j in 0..<units {
                let weight = Float(Int8(bitPattern:w.head.data[id*units+j]))*w.head.scale
                a += weight*full[j]
                b += weight*masked[j]
            }
            return (a,b)
        }
        let (before,partial) = scores(base)
        var best:Float = -.infinity, runner = before, missing:Float = 0
        var choice:String?
        for (key,id) in alternatives {
            let (score,reduced) = scores(id)
            if score > best {
                runner = max(runner,best)
                best = score
                missing = reduced
                choice = key
            } else { runner = max(runner,score) }
        }
        let gain = best-before
        guard gain > 6.5, best > 4.5, best-runner > 1.2, gain-(missing-partial) > 0.3 else { return nil }
        // Context may favor a different meaning while still supporting
        // the literal. Only identical gesture spellings can override that.
        guard let choice, before < 0 || paired(keys[0],choice) else { return nil }
        return choice
    }

    private final class Parameters: Decodable {
        let window: Window?
        let spelling: SpellingEvidence?
        let roles: Roles?
        let doubles: [String:DoubleLetter]?
        let bridge: Parameters?
        let stroke: StrokeRecognizer.Parameters?
        let pairContext:SwipePairContext?
        let fluency:SwipeFluency?
        let endings:SwipeEnding?
        let sequence, temporal:[StrokeRecognizer.Parameters.Layer]?
        let recovery, phrasing, detail, preference, diagonal, initials, tapContext, sequenceChoice, turnChoice, brief, search, anchors, reread, finish, priority, drift, neighbors, shortChoice, typingChoice, shortTaps, twoKeys: SwipeDecision?
        let inputs, outputs: [String]
        let embedding, weights, head: Matrix
        let bias, offsets, prior: [Float]
    }
    let candidates: [String:Double]
    private let input: [String:Int]
    let output: [String:Int]
    var outputCount:Int { offsets.count }
    private let embedding, weights, head, bias, offsets: [Float]
    private static let width = 24, units = 48

    let bridge: SwipeLanguage?
    let recognizer: StrokeRecognizer?
    let pairContext:SwipePairContext?
    let fluency:SwipeFluency?
    let endings:SwipeEnding?
    let sequence, temporal:KeySequence?
    let spelling: SpellingEvidence?
    let recovery, phrasing, detail, preference, diagonal, initials, tapContext, sequenceChoice, turnChoice, brief, search, anchors, reread, finish, priority, drift, neighbors, shortChoice, typingChoice, shortTaps, twoKeys: SwipeDecision?

    convenience init?(directory:URL) {
        guard let data = try? Data(contentsOf:directory.appendingPathComponent("context.txt")),
              let p = try? JSONDecoder().decode(Parameters.self,from:data) else { return nil }
        self.init(p)
    }

    private init?(_ p:Parameters) {
        guard p.inputs.prefix(2).elementsEqual(["?","^"]), p.outputs.first == "?",
              p.embedding.data.count == p.inputs.count*Self.width,
              p.weights.data.count == 2*Self.width*Self.units, p.bias.count == Self.units,
              p.head.data.count == Self.units*p.outputs.count, p.offsets.count == p.outputs.count,
              p.prior.count == p.outputs.count
        else { return nil }
        // Names prominent in the source sentences do not make good
        // unsolicited completions. Keep them out of the prediction strip.
        let excluded: Set<String> = ["tom","mary","john","japan","japanese","english","french","boston","s","t","m","d"]
        candidates = Dictionary(zip(p.outputs.dropFirst(),p.prior.dropFirst().map(Double.init))
            .filter { !excluded.contains($0.0) },uniquingKeysWith:{ a,_ in a })
        input = Dictionary(p.inputs.enumerated().map { ($1,$0) },uniquingKeysWith:{ a,_ in a })
        output = Dictionary(p.outputs.enumerated().map { ($1,$0) },uniquingKeysWith:{ a,_ in a })
        if let w = p.window, w.embedding.data.count == p.embedding.data.count,
           w.weights.data.count == 5*Self.width*Self.units, w.bias.count == Self.units,
           w.offsets.count == p.outputs.count, w.head.data.count == p.head.data.count {
            window = w
        } else { window = nil }
        embedding = p.embedding.values
        weights = p.weights.values
        head = p.head.values
        bias = p.bias
        offsets = p.offsets
        recognizer = p.stroke.flatMap(StrokeRecognizer.init)
        recovery = p.recovery
        phrasing = p.phrasing
        detail = p.detail
        preference = p.preference
        diagonal = p.diagonal
        initials = p.initials
        tapContext = p.tapContext
        sequence = p.sequence.flatMap(KeySequence.init)
        pairContext = p.pairContext
        endings = p.endings
        sequenceChoice = p.sequenceChoice
        temporal = p.temporal.flatMap(KeySequence.init)
        turnChoice = p.turnChoice
        brief = p.brief
        search = p.search
        anchors = p.anchors
        reread = p.reread
        finish = p.finish
        priority = p.priority
        drift = p.drift
        neighbors = p.neighbors
        shortChoice = p.shortChoice
        typingChoice = p.typingChoice
        shortTaps = p.shortTaps
        twoKeys = p.twoKeys
        spelling = p.spelling
        fluency = p.fluency
        roles = p.roles
        doubles = (p.doubles ?? [:]).filter { key, pair in
            key != pair.other && VisitRanker.path(key) == VisitRanker.path(pair.other)
        }
        single = Dictionary(doubles.map { ($0.value.other,$0.key) },uniquingKeysWith:{ a,_ in a })
        bridge = p.bridge.flatMap { SwipeLanguage($0) }
    }

    func classLift(_ word:String,after previous:String) -> Double {
        guard let fluency, let i = input[previous], let j = input[word] else { return 0 }
        return fluency.lift(previous:i, word:j, count:input.count)
    }

    func encode(previous:String,prefix:[String]) -> [Float]? {
        guard !previous.isEmpty else { return nil }
        let prev = input[previous] ?? 0
        let before = prefix.count > 1 ? (input[prefix[prefix.count-2].lowercased()] ?? 0) : 1
        guard prev != 0 || before > 1 else { return nil }
        return encode(before,prev)
    }

    func context(left:String,right:String = "^") -> [Float]? {
        guard let r = input[right], r != 0 else { return nil }
        return encode(left.isEmpty ? 1 : input[left] ?? 0,r)
    }

    private func encode(_ before:Int,_ prev:Int) -> [Float] {
        let a = before*Self.width, b = prev*Self.width
        var layer = bias
        for i in layer.indices {
            var sum = layer[i]
            let row = i*Self.width*2
            for j in 0..<Self.width {
                sum += weights[row+j]*embedding[a+j] + weights[row+Self.width+j]*embedding[b+j]
            }
            layer[i] = max(0,sum)
        }
        return layer
    }

    func lift(_ word:String,after hidden:[Float]) -> Double {
        guard let index = output[word] else { return 0 }
        return lift(index,after:hidden)
    }

    func lift(_ index:Int,after hidden:[Float]) -> Double {
        max(-3,min(3,evidence(index,after:hidden)))
    }

    func evidence(_ word:String,after hidden:[Float]) -> Double? {
        guard let index = output[word] else { return nil }
        return evidence(index,after:hidden)
    }

    private func evidence(_ index:Int,after hidden:[Float]) -> Double {
        var score = offsets[index]
        for j in hidden.indices { score += hidden[j]*head[index*Self.units+j] }
        return Double(score)
    }
}
