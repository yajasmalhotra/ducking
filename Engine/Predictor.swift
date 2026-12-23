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
    private var language: SwipeLanguage?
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
    // These everyday texting forms need a modest prior too. Books and
    // subtitle lists undercount them, particularly at sentence openings.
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
    // Keyed by first and last letter. Extra entries stay out of tap autocorrection.
    private struct Stroke {
        let text: String
        let prior: Double
        let bonus: Double
        let span: Float
        let left, right, top, bottom: UInt8
        init(text:String,prior:Double,bonus:Double) {
            self.text = text
            self.prior = prior
            self.bonus = bonus
            var last:Point?, length = 0.0
            var x0 = 19.0, x1 = 0.0, y0 = 2.0, y1 = 0.0
            for byte in text.utf8 where (97...122).contains(byte) {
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
            top = UInt8(y0)
            bottom = UInt8(y1)
        }
    }
    private var baseCounts = [Int]()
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
    private var spoken = [String:Double]()
    private var preferredDoubles = Set<String>()
    private var terms = [String:String]()
    init(_ data: String, directory: URL? = nil) {
        if let directory {
            func read(_ name: String) -> String {
                (try? String(contentsOf:directory.appendingPathComponent(name),encoding:.utf8)) ?? ""
            }
            #if !DUCKING_TRAINING && !DUCKING_SKIP_NEURAL && !DUCKING_SKIP_LANGUAGE
            language = SwipeLanguage(directory:directory)
            #endif
            let ranked = read("recognized.txt").split(separator:"\n").filter { !$0.hasPrefix("#") }.map(String.init)
            recognized = Set(ranked)
            // Allow a broader vocabulary for longer, more distinctive paths.
            for (rank,word) in ranked.prefix(12000).enumerated() {
                if rank < 4096 { spoken[word] = log(4097/Double(rank+1)) }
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
        // Keep general frequency ranks and technical vocabulary strictly
        // in the swipe index. They must not whitelist a tapped misspelling.
        var general = [String:Double]()
        var supplement = [Substring]()
        #if !DUCKING_TRAINING && !DUCKING_SKIP_LEXICON
        if let directory, let data = try? String(contentsOf:directory.appendingPathComponent("lexicon.txt"),encoding:.utf8) {
            let lines = data.split(separator:"\n").drop(while:{ $0.hasPrefix("#") })
            if let ranks = lines.first {
                for (i,word) in ranks.split(separator:" ").enumerated() {
                    let text = String(word)
                    general[text] = log(200000.0/Double(i+1))
                    if word.utf8.count >= 4 && i < 2500 { common.insert(text) }
                }
                supplement = Array(lines.dropFirst())
            }
        }
        #endif
        func adjusted(_ text:String,_ prior:Double) -> Double {
            guard let broad = general[text] else { return prior }
            let factor = text.utf8.count <= 3 || prior < 0 ? 0.75 : 0.63
            return max(prior,(1-factor)*max(0,prior)+factor*broad)
        }
        for w in words { index(w.text,prior:adjusted(w.text,w.prior)) }
        // Include conversational two-letter words such as "hi". Other
        // two-letter subtitle fragments stay out even in full vocabulary mode.
        for w in recognized.union(Self.everyday).sorted() where !known.contains(w) && terms[w] == nil {
            guard (3...18).contains(w.utf8.count) || (w.utf8.count == 2 && common.contains(w)) else { continue }
            index(w,prior:adjusted(w,common.contains(w) ? log(12.0) : -3))
        }
        baseCounts = strokes.map(\.count)
        for word in supplement {
            let text = String(word)
            guard !known.contains(text), !recognized.contains(text), terms[text] == nil,
                  !Self.everyday.contains(text) else { continue }
            index(text,prior:-3)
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
        agentic workflows. coding agent. model context protocol. large language model
        context compaction. context window. tool calling. reasoning model
        try vibe coding. agent orchestration. evaluation harness
        pull requests. merge conflicts. parallel subagents. semantic search
        generative ai. ai slop. recommendation algorithm. neural network
        parasocial relationship. clipping economy. rage baiting. friction maxxing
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
        assign a task. finish the task. delegate a task. split the work. take a break
        pick a date. set a deadline. book a meeting. plan a trip. fix the issue
        send the invite. share a link. send an email. attach a file. deploy an app
        pick a time. give it a try. have a look. how about lunch. what about you
        are you here. come over here. still here. just got here. it's here
        what happened to you. it happened here. this happened before. almost there
        have you eaten yet. have you seen it. have you tried. what did you eat
        have you heard. what have you done. how have you been. has been a while
        he has a point. she has been. it has to be. had a good time. as far as
        as long as. as well as. same as before. as much as. as a result
        on its way. in its own. at its best. it's been a while. it's time to go
        one of them. some of the. end of the day. top of the list. in front of
        instead of. because of. kind of. sort of. side of. couple of days
        we were just talking. they were here. you were right. there were a few
        here we go. is it working. what is it. all of us. both of us
        with the team. with me. with you. with a friend. with my family
        """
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

    #if DUCKING_TRAINING || DUCKING_TRAIN_JOINT
    var trainingRow: ((String,[Double]) -> Void)?
    #endif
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
        let length = zip(trail,trail.dropFirst()).reduce(0.0) { $0 + $1.0.distance($1.1) }
        let detail = min(1,max(0,(length-9)/9))
        let shortlist = 18
        let learned = memory?.matchingSwipes(trail,prefix:phrasePrefix) ?? [:]
        let hasHistory = habits?.hasHistory == true || !learned.isEmpty
        func match(_ word:String) -> EditMemory.SwipeMatch? {
            guard !learned.isEmpty, let memory else { return nil }
            return learned[memory.swipeID(word)]
        }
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
        var path = [Point]()
        // Reuse the same storage for all three rounding passes and all
        // candidates. Grow only for unusually long dictionary entries.
        var lengths = Array(repeating:0.0,count:24)
        var template = Array(repeating:a,count:24)
        // Compare both the straight polyline and a path with rounded turns.
        // Short paths and repeated letters retain their actual endpoints.
        func error(_ rounding: Double, cutoff: Double) -> Double {
            if path.count > lengths.count {
                lengths = Array(repeating:0,count:path.count)
                template = Array(repeating:a,count:path.count)
            }
            template[0] = path[0]
            for i in 1..<path.count {
                var q = path[i]
                if rounding > 0 && i+1 < path.count {
                    let before = path[i-1], after = path[i+1]
                    q = Point(q.x+(before.x+after.x-2*q.x)*rounding,q.y+(before.y+after.y-2*q.y)*rounding)
                }
                lengths[i] = lengths[i-1]+template[i-1].distance(q)
                template[i] = q
            }
            var j = 1, total = 0.0
            let step = lengths[path.count-1]/Double(trail.count-1)
            for i in 1..<(trail.count-1) {
                let target = step*Double(i)
                while j < path.count-1 && lengths[j] <= target { j += 1 }
                let t = (target-lengths[j-1])/max(0.000001,lengths[j]-lengths[j-1])
                let u = template[j-1], v = template[j]
                let dx = u.x+(v.x-u.x)*t-trail[i].x, dy = u.y+(v.y-u.y)*t-trail[i].y
                total += (dx*dx+dy*dy).squareRoot()
                if total >= cutoff*5 { break }
            }
            return total/5
        }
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
            for stroke in candidates.prefix(count) {
                let restricted = preferCommon && stroke.bonus == 0 && (personal.isEmpty || personal[stroke.text] == nil)
                // Long paths with multiple turns can identify specialist
                // words. Short gestures keep the conversational filter.
                let letters = stroke.text.utf8.count
                let specific = restricted && letters >= 5 && length > 5 &&
                    endpoints < (letters >= 7 ? 1.68 : 1.20)
                if restricted {
                    if !hasHistory && !specific { continue }
                    // A rounded path can be much shorter than its template.
                    // Discard only implausible spans before the full fit.
                    if Double(stroke.span)+3 < length || Double(stroke.span) > length*2.6+4 { continue }
                }
                let language = stroke.prior*0.055 + (restricted ? 0 : (context?[stroke.text] ?? 0)*0.14*pairWeight)
                let bias = endpoints + 0.035*Double(letters) - language - (preferCommon ? stroke.bonus : 0)
                var limit = best.count < shortlist ? Double.infinity : best[shortlist-1].score-bias
                let shapeLimit = (letters >= 7 ? 2.2 : 1.65)+2.6*detail
                if specific && !hasHistory { limit = min(limit,shapeLimit) }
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
                let direct = error(0,cutoff:limit)
                let softened = path.count > 2 ? error(0.095,cutoff:min(limit,direct))+0.07 : direct
                let curved = path.count > 2 ? error(0.18,cutoff:min(limit,direct,softened))+0.19 : direct
                let score = bias + min(direct,softened,curved)
                if best.count == shortlist && score >= best[shortlist-1].score { continue }
                if specific && min(direct,softened,curved) < shapeLimit {
                    offer((stroke.text,score+0.36,stroke.prior),to:&best)
                    continue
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
                if (habits?.bonus(hit.text,after:[]) ?? 0) > 0 || match(hit.text) != nil {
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
            let everyday = preferCommon ? everydayBonus(word) * min(1,fit*2) * (1-0.75*short) : 0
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
                let hidden = language?.encode(previous:prev,prefix:phrasePrefix)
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
            let hidden = preferCommon ? language?.encode(previous:prev,prefix:phrasePrefix) : nil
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
        // Apply feedback after ordinary ranking. A near replay of a
        // corrected choice can reverse that exact decision. Keep a clean
        // swipe for the original word, and never promote distant paths.
        if !learned.isEmpty, !exact, let lead = best.first, let memory {
            let winner = memory.swipeID(lead.text)
            // Prefer the new gesture when it follows the winning word's
            // keys more closely than a coarse match to an old example.
            let template = Self.sample(Layout.path(lead.text))
            let error = zip(template,trail).reduce(0.0) { $0 + $1.0.distance($1.1) }/24
            let uncertainty = min(1,max(0,(error-0.24)/0.26))
            for i in best.indices {
                guard let signal = match(best[i].text) else { continue }
                let gap = best[i].score-lead.score
                if signal.precise, signal.rejected == winner, i < 3 {
                    best[i].score -= max(signal.boost,gap+0.35)
                } else if gap < 2.4 {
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
                      term.allSatisfy({ $0.isUppercase }) else { return false }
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

    // Reuse the same hidden state for all three slots. Limit the scan to
    // frequent words and continuations already observed after this prefix.
    private func nextWords(_ previous:String,prefix:[String],language:SwipeLanguage) -> [String] {
        let prev = previous.lowercased()
        let hidden = language.encode(previous:prev,prefix:prefix)
        let context = pairs[prev] ?? [:]
        var chat = conversation(prev,prefix:prefix)
        if prefix.count >= 2, let endings = Self.conversationalEndings[prefix.suffix(2).joined(separator:" ").lowercased()] {
            for (rank,word) in endings.enumerated() { chat[word] = 2.4 - 0.15*Double(rank) }
        }
        // An uncommon word with just a few attested endings often
        // introduces a technical phrase. Keep the small network from
        // burying these endings below generic filler.
        let specific = chat.count <= 6 && (language.candidates[prev] == nil || (spoken[prev] ?? 0) < 1.3)
        var best = [(text:String,score:Double)]()
        func offer(_ word:String,prior:Double) {
            let lift = hidden.map { language.lift(word,after:$0) } ?? 0
            let cue = chat[word] ?? 0
            let evidence = specific && cue > 0 ? max(0,lift) + 6.7*cue : lift + 3.1*cue
            let score = 0.77*prior + 0.16*(context[word] ?? 0) + evidence
            if best.count == 3 && score < best[2].score { return }
            best.append((word,score))
            best.sort { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
            if best.count > 3 { best.removeLast() }
        }
        for (word,prior) in language.candidates { offer(word,prior:prior) }
        for word in chat.keys where language.candidates[word] == nil { offer(word,prior:-6.8) }
        return best.map { known.contains($0.text) ? $0.text : terms[$0.text] ?? $0.text }
    }

    func suggest(_ input: String, after previous: String = "", phrasePrefix:[String] = []) -> [String] {
        if input.isEmpty, !previous.isEmpty, let language {
            return nextWords(previous,prefix:phrasePrefix,language:language)
        }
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
    func habitVocabulary() -> Set<String> {
        recognized.union(known).union(terms.keys)
    }
    func spelling(_ word:String) -> String {
        known.contains(word) || Self.shorthand.contains(word) ? word : terms[word] ?? word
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

// Separate from gesture geometry. Compare the odds of a common word
// after the current prefix to its general frequency. Rare and unknown
// candidates share a neutral reference, and never require a full softmax.
private final class SwipeLanguage {
    private struct Matrix: Decodable {
        let scale: Float
        let data: Data
        var values: [Float] { data.map { Float(Int8(bitPattern:$0))*scale } }
    }
    private struct Parameters: Decodable {
        let inputs, outputs: [String]
        let embedding, weights, head: Matrix
        let bias, offsets, prior: [Float]
    }
    let candidates: [String:Double]
    private let input, output: [String:Int]
    private let embedding, weights, head, bias, offsets: [Float]
    private static let width = 24, units = 48

    init?(directory:URL) {
        guard let data = try? Data(contentsOf:directory.appendingPathComponent("context.txt")),
              let p = try? JSONDecoder().decode(Parameters.self,from:data),
              p.inputs.prefix(2).elementsEqual(["?","^"]), p.outputs.first == "?",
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
        embedding = p.embedding.values
        weights = p.weights.values
        head = p.head.values
        bias = p.bias
        offsets = p.offsets
    }

    func encode(previous:String,prefix:[String]) -> [Float]? {
        guard !previous.isEmpty else { return nil }
        let prev = input[previous] ?? 0
        let before = prefix.count > 1 ? (input[prefix[prefix.count-2].lowercased()] ?? 0) : 1
        guard prev != 0 || before > 1 else { return nil }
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
        var score = offsets[index]
        for j in hidden.indices { score += hidden[j]*head[index*Self.units+j] }
        return Double(max(-3,min(3,score)))
    }
}
