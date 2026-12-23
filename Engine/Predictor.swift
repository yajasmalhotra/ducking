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
    // Keyed by first and last letter. Extra entries stay out of tap autocorrection.
    private struct Stroke {
        let text: String
        let prior: Double
        let bonus: Double
        let span: Float
        init(text:String,prior:Double,bonus:Double) {
            self.text = text
            self.prior = prior
            self.bonus = bonus
            var last:Point?, length = 0.0
            for byte in text.utf8 where (97...122).contains(byte) {
                let here = Predictor.keys[Int(byte-97)]
                if let last { length += here.distance(last) }
                last = here
            }
            span = Float(length)
        }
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
    private var preferredDoubles = Set<String>()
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
                if rank < limit {
                    if (4...6).contains(word.utf8.count) {
                        var simple = ""
                        for letter in word where simple.last != letter { simple.append(letter) }
                        if simple != word && !common.contains(simple) { preferredDoubles.insert(word) }
                    }
                    common.insert(word)
                }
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

    // A zero bonus marks a full-vocabulary entry. Short technical terms
    // compete only when common in conversation or personally learned.
    private func everydayBonus(_ word:String) -> Double {
        if personal[word] != nil { return 0.32 }
        if Self.shorthand.contains(word) { return 0.23 }
        if common.contains(word) { return 0.24 }
        if word.utf8.count >= 4, let term = terms[word] {
            // Unfamiliar acronyms make poor suggestions for short paths.
            if word.utf8.count == 4 && term.allSatisfy({ $0.isUppercase }) { return 0 }
            return 0.15
        }
        return 0
    }

    // Back off from two words of conversational context to one. A row's
    // contribution is capped so even a strong association can lose to shape.
    private static let corpus = """
        i'll be there soon. i'll be there in five. i'm on my way. i'm running late
        i don't know. let me know. thanks for letting me know. hope you feel better
        what time works for you. would you mind. do you have a minute. let's catch up
        as soon as possible. looking forward to it. have a great day. keep me posted
        please let me know. give me a call. how's it going. take care of yourself
        are you free today. how are you doing. how do you know. how was your day
        hi how are you. hey how are you. hello how are you. hi what's up. hey what's up
        can we talk. can we go. if we can. do we have time. are we there yet
        i think we should go. when can we meet. let's meet for lunch. nice to meet you
        can you help me. could you send it. would you like to. i can do it
        do you want to come over. how about we go. what's up with you
        what do you think. let me see. let me check. let us know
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
        i hope so. i guess so. is it ok. it is what it is. if you want
        idk if i can. ig we could. lmk if you need me. i got you. be right back
        text me when you get home. in a minute. in an hour. on my phone
        looks like rain. pick me up. thanks for your help. can i ask you
        i should be there. how soon can you come. are you on your way
        be back soon. talk to you soon. as soon as possible. soon as i can
        meeting at work. open a pull request. check out the repo. run the tests
        ai agent. ai agents. ai slop. vibe coding. vibe coded. vibe coder
        prompt engineering. context engineering. harness engineering. agentic coding
        agentic workflows. coding agent. model context protocol. language model
        machine learning. deep learning. test flight. git commit. git push
        lock in. locked in. clock it. stop glazing. this is rage bait
        context window. context windows. agent skills. coding agents. ai agents
        inference time. prompt caching. code review. review comments. latest build
        left a comment. fix a bug. file a bug. report a bug. software bug
        book a table. book a flight. catch a train. take the train. make a call
        the big game. a big deal. the last time. this song. favorite song
        there you go. oh my god. that's so good. feel good. get food
        remember when we met. last time we met. did we meet. we met last year
        are you sure. see you later. check the comments. take your time
        rage bait. aura farming. brain rot. doom scrolling. group chat. low key
        """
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

    private func conversation(_ previous:String, prefix:[String]) -> [String:Double] {
        let article = previous == "the" || previous == "a" || previous == "an"
        // An article alone tells us little. Back off across articles only
        // when no exact two-word context is available, e.g. "book a" can
        // suggest some of the same nouns as "book the".
        var result = Self.chat[previous] ?? [:]
        if article { result = result.mapValues { $0*0.25 } }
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

    #if DUCKING_TRAINING
    var trainingRow: ((String,[Double]) -> Void)?
    #endif
    func swipe(_ points: [Point], after previous: String = "", memory:EditMemory? = nil, preferCommon:Bool = true,
               habits:TypingHabits? = nil, phrasePrefix:[String] = [],
               closeMatches: ((Int)->Void)? = nil) -> [String] {
        let trail = Self.sample(points)
        guard let a = trail.first, let b = trail.last else { return [] }
        let context = pairs[previous.lowercased()]
        let chat = conversation(previous.lowercased(),prefix:phrasePrefix)
        let length = zip(trail,trail.dropFirst()).reduce(0.0) { $0 + $1.0.distance($1.1) }
        let detail = min(1,max(0,(length-9)/9))
        let shortlist = 18
        let hasHistory = habits?.hasHistory == true || memory?.hasSwipeExamples == true
        typealias Match = (text:String,score:Double,prior:Double)
        var best = [Match](), restrictedMatches = [Match]()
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
                    // Long paths with multiple turns can identify specialist
                    // words. Short gestures keep the conversational filter.
                    let specific = restricted && length > 7 && endpoints < 1.42 && stroke.text.utf8.count >= 7
                    if restricted {
                        if !hasHistory && !specific { continue }
                        // A rounded path can be much shorter than its template.
                        // Discard only implausible spans before the full fit.
                        if Double(stroke.span)+3 < length || Double(stroke.span) > length*2.6+4 { continue }
                    }
                    let language = stroke.prior*0.055 + (context?[stroke.text] ?? 0)*0.14
                    let bias = endpoints + 0.035*Double(stroke.text.utf8.count) - language - (preferCommon ? stroke.bonus : 0)
                    var limit = best.count < shortlist ? Double.infinity : best[shortlist-1].score-bias
                    let shapeLimit = 1.45+1.75*detail
                    if specific && !hasHistory { limit = min(limit,shapeLimit) }
                    if restricted && !specific && restrictedMatches.count == shortlist {
                        limit = min(limit,restrictedMatches[shortlist-1].score-bias)
                    }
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
                    if specific && min(direct,softened,curved) < shapeLimit {
                        offer((stroke.text,score+0.5,stroke.prior),to:&best)
                        continue
                    }
                    if restricted && hasHistory {
                        offer((stroke.text,score,stroke.prior),to:&restrictedMatches)
                        continue
                    }
                    if !restricted { offer((stroke.text,score,stroke.prior),to:&best) }
                }
            }
        }
        // A second shortlist keeps dictionary noise from crowding out
        // everyday words and bounds the number of local history lookups.
        if !restrictedMatches.isEmpty {
            for hit in restrictedMatches {
                if best.count == shortlist && hit.score > best[shortlist-1].score { break }
                if (habits?.bonus(hit.text,after:[]) ?? 0) > 0 || (memory?.swipeBoost(hit.text,trail:trail) ?? 0) > 0 {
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
        for i in best.indices {
            let keys = Layout.path(best[i].text)
            let fit = Self.flexibleFit(trail,keys:keys)
            fits.append(fit)
            #if DUCKING_TRAINING
            trainingRow?(best[i].text,GestureRanker.features(trail,keys:keys,length:length,fit:fit))
            #endif
            let evidence = min(0.65,(context?[best[i].text] ?? 0)*0.1)
            // Conversational priors help on short, uncertain strokes. Ease off
            // when landmarks agree or the path supplies its own evidence.
            let uncertainty = keys.count <= 4 ? min(1,fit/1.4)*(1-detail) : 0
            let frequency = best[i].prior * (0.052-0.027*short)
            if fit < 0.12 { exact = true }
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
                        if liftCost < cost {
                            cost = liftCost
                            directLifts.insert(i)
                        }
                    }
                }
            }
            let prior = chat[word,default:0] * (0.9-0.55*detail)
            let repeatBias = preferredDoubles.contains(word) && a.distance(keys[0]) < 0.55
                ? 0.115 * min(1,fit*2) : 0
            best[i].score = cost - frequency - evidence - informal - everyday - learned
            let commonBoost = keys.count <= 2 ? best[i].prior*0.037*uncertainty : max(0,best[i].prior-7)*0.08*uncertainty
            boosts.append(prior + (previous.isEmpty && keys.count > 2 ? 0 : commonBoost) + repeatBias)
        }
        if !exact {
            for i in best.indices { best[i].score -= boosts[i] }
            #if !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL
            // Re-evaluate only plausible readings. Replace part of the
            // geometric cost, keeping context and local corrections intact.
            if points.count > 4, length > 2,
               let leader = best.indices.min(by:{ ordered(best[$0],best[$1]) }),
               !directLifts.contains(leader) {
                let floor = best[leader].score
                // Tangent estimates need more than isolated key landmarks.
                let support = min(1,(Double(points.count)-4)/max(8,length*0.75))
                let weight = 0.65 * support * min(1,(length-2)/4)
                for i in best.indices where best[i].score-floor < 1.6 {
                    let keys = Layout.path(best[i].text)
                    let logit = GestureRanker.score(trail,keys:keys,length:length,fit:fits[i])
                    let correction = fits[i] + (logit-14)*0.14
                    best[i].score -= weight * max(-1.4,min(1.4,correction))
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
        // Personal usage only settles close calls. Keep explicit corrections
        // stronger and never promote a word with a distant gesture.
        if let habits, let lead = best.first?.score {
            for i in best.indices where best[i].score-lead < 0.62 {
                best[i].score -= habits.bonus(best[i].text,after:phrasePrefix)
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
                      term.allSatisfy({ $0.isUppercase }) else { return false }
                return (habits?.bonus(hit.text,after:phrasePrefix) ?? 0) == 0 &&
                       (memory?.swipeBoost(hit.text,trail:trail) ?? 0) == 0
            }
        }
        if let lead = best.first {
            closeMatches?(best.prefix(3).prefix { $0.score-lead.score <= 0.74 }.count)
        }
        return best.prefix(3).map {
            personal[$0.text] ?? (known.contains($0.text) || Self.shorthand.contains($0.text) ? $0.text : terms[$0.text] ?? $0.text)
        }
    }
    // Revisit a bounded set of close alternatives after later words arrive.
    // Keep the literal reading in every round, and only offer a preview.
    func readings(_ choices:[[String]]) -> [(text:String, gain:Double)] {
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

// Candidate geometry only. No character identities, word frequencies,
// document text or user history are inputs to this network.
private enum GestureRanker {
    // 20 features → 12 ReLU neurons → one logit. The final two numbers
    // in each row are the neuron bias and its output weight.
    // Regenerate with python3 Training/train.py.
    private static let weights:[[Double]] = [
        [2.043571,1.142857,-1.419142,-0.05838799,-0.01806808,2.285615,0.1505918,0.4684292,-0.8089656,-0.7366514,-2.1392,0.6930542,3.306529,0.6329728,1.065447,-0.03260541,0.1155081,0.3115302,0.2830624,-3.374694,0.1601239,1.050326],
        [-1.506532,-4.405847,0.4263894,-0.3114161,-0.04217906,2.397996,1.82991,-0.2638622,-0.09667374,-0.2354417,0.4786556,0.2488115,-0.3576503,0.150313,1.869194,-0.6091823,0.1411815,-0.8431235,-0.04840517,-0.3801344,3.930766,-1.010952],
        [1.62617,1.089668,-0.2281591,-0.08489775,0.03102194,-3.880637,-2.299295,-0.0005568295,0.3716442,2.633905,5.545475,0.3670337,-0.1339451,-0.4733356,-1.76115,1.987378,1.08135,-0.0569713,-0.1420972,-0.1287561,-1.301359,-1.235666],
        [-0.8454232,-0.1230102,0.5475506,-0.07909506,0.112626,3.028582,-0.2184375,-1.057785,-0.359478,-2.694875,0.3542563,-0.02028981,-0.01090568,0.14459,-5.240378,0.0169384,0.3720946,-0.1899894,0.1158903,-0.3610381,2.356148,1.162624],
        [0.07819587,0.162608,-1.895251,0.3196013,-0.004184379,-1.838164,0.6132095,0.552255,-0.3937074,-0.1190923,-3.597248,1.441174,0.7794936,-0.596136,3.698007,0.5428631,-0.8088823,-0.4877952,-0.1137326,3.526225,-0.3794995,1.393371],
        [-2.475029,-1.78739,0.5439716,-0.1860367,0.1500148,-0.3351691,2.777498,-2.563253,-0.1550594,-4.241337,2.679069,0.5147003,-3.706682,0.6616888,-0.8051113,-0.7618831,-0.8786589,0.7501669,-0.1002656,3.844138,1.266194,1.594819],
        [0.6743852,0.1071353,0.2716128,-0.3833522,0.1362981,-3.266579,-1.999515,0.09679599,0.7718405,1.386325,-4.289692,-3.086652,-0.746138,0.7111807,4.763931,-0.4372223,0.1093524,0.06904474,0.1276238,-0.4737087,0.6942395,-2.015973],
        [1.211007,0.714485,-0.7000706,-0.2259868,0.03380907,2.385402,-2.175321,1.610058,0.6487041,0.8229521,3.997627,-1.166685,1.181505,0.02885074,-5.864657,-2.048815,0.5083386,0.9941093,-0.1251335,-1.874956,2.314143,0.9978533],
        [-0.9899138,-0.9256143,0.3831218,0.2030401,-0.03158686,-1.374095,-0.8662067,-1.038571,0.8556699,1.235121,8.598646,3.168207,0.1226672,0.2369379,-2.744194,-0.521829,-0.1119044,0.3876327,-0.4446621,-0.3172298,-2.814893,-1.19795],
        [0.002534663,0.5532866,0.6959097,-0.08183184,0.1168369,0.638459,1.832389,0.1976464,-0.3561253,-1.04385,-3.561223,-3.264616,0.5836943,0.8898647,2.089063,-0.2588754,-1.406554,-0.4374125,0.2068274,2.817771,-2.067888,-1.703511],
        [-0.1642643,-0.1579732,-1.340794,0.1194105,0.1199053,2.099683,-0.6389511,-0.09863601,-0.1272927,-0.5357946,-0.3192045,-1.290175,-0.3820813,-0.2135293,-2.134909,0.3294204,0.3835407,0.6177461,-0.02159142,0.7903728,2.303849,1.01343],
        [-1.657885,-0.4319235,0.917696,0.5076207,-0.1063533,-0.3290414,-1.540564,0.3637837,-0.1632616,0.537921,-2.929644,0.8243534,0.8949593,-0.2784782,0.5324194,-1.503965,1.155365,0.6122356,-0.2039331,0.07841714,-1.690308,-1.653591],
    ]

    static func score(_ trail:[Point],keys:[Point],length:Double,fit:Double) -> Double {
        let values = features(trail,keys:keys,length:length,fit:fit)
        var logit = 0.0
        for row in weights {
            var sum = row[20]
            for i in values.indices { sum += row[i]*values[i] }
            logit += max(0,sum)*row[21]
        }
        return logit
    }

    static func features(_ trail:[Point],keys:[Point],length:Double,fit:Double) -> [Double] {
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
        return values
    }
}
