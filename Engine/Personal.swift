import Foundation

enum SwipeInk: String, Codable, CaseIterable {
    case blue, mint, purple, orange, graphite, hidden
}

struct Preferences: Codable {
    private var ink: SwipeInk?
    private var thickness: Int?
    private var saved: [String]?
    var trailColor: SwipeInk {
        get { ink ?? .blue }
        set { ink = newValue }
    }
    var trailWidth: Int {
        get { min(10,max(2,thickness ?? 6)) }
        set { thickness = newValue }
    }
    var snippets: [String] { saved ?? [] }
    static let snippetLimit = 16
    @discardableResult mutating func saveSnippet(_ text:String, replacing:String? = nil) -> Bool {
        let value = text.trimmingCharacters(in:.whitespacesAndNewlines)
        var items = snippets
        guard !value.isEmpty, value.utf8.count <= 1024,
              value == replacing || !items.contains(value) else { return false }
        if let replacing {
            guard let index = items.firstIndex(of:replacing) else { return false }
            items[index] = value
        } else {
            guard items.count < Self.snippetLimit else { return false }
            items.append(value)
        }
        saved = items
        return true
    }
    mutating func removeSnippet(_ text:String) {
        saved?.removeAll { $0 == text }
    }

    var words: [String] = []
    var haptics = true
    var previews = true
    var doubleSpace = true
    var calibration: TouchProfile?
    var calibrationID: UUID?

    // Missing settings from an earlier install must preserve words and calibration.
    private var repeatDelayMS: Int?
    private var activation: SwipeSensitivity?
    private var showEmoji: Bool?
    var emojiSuggestions: Bool {
        get { showEmoji ?? true }
        set { showEmoji = newValue }
    }
    private var typingHistoryEnabled: Bool?
    var learnFromTyping: Bool {
        get { typingHistoryEnabled ?? true }
        set { typingHistoryEnabled = newValue }
    }
    private var learnCorrections: Bool?
    private var preferFrequent: Bool?
    var learnSwipes: Bool {
        get { learnCorrections ?? true }
        set { learnCorrections = newValue }
    }
    var preferCommon: Bool {
        get { preferFrequent ?? true }
        set { preferFrequent = newValue }
    }
    private var areas: TapAreas?
    var tapAreas: TapAreas {
        get { areas ?? TapAreas() }
        set { areas = newValue }
    }
    static let delayRange = 100...600
    var deleteDelay: Int {
        get { min(Self.delayRange.upperBound,max(Self.delayRange.lowerBound,repeatDelayMS ?? 200)) }
        set { repeatDelayMS = newValue }
    }
    var swipeSensitivity: SwipeSensitivity {
        get { activation ?? .balanced }
        set { activation = newValue }
    }

    static var url: URL? {
        #if os(iOS)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:"group.com.yajasmalhotra.ducking")?
            .appendingPathComponent("preferences.json")
        #else
        return nil
        #endif
    }

    static func load(from location:URL? = url) -> Self {
        #if os(macOS)
        if location == nil, let data = UserDefaults.standard.data(forKey:"ducking.settings") {
            return (try? JSONDecoder().decode(Self.self,from:data)) ?? Self()
        }
        #endif
        guard let location, let data = try? Data(contentsOf:location) else { return Self() }
        return (try? JSONDecoder().decode(Self.self,from:data)) ?? Self()
    }

    static var fileOptions: Data.WritingOptions {
        #if os(macOS) && DUCKING_TEST_FIXTURES
        // The command-line suite writes invented fixtures. A locked Mac
        // refuses to create files with complete protection (Cocoa 513).
        return [.atomic]
        #else
        return [.atomic,.completeFileProtection]
        #endif
    }

    func save(to location:URL? = url) throws {
        let data = try JSONEncoder().encode(self)
        #if os(macOS)
        if location == nil {
            UserDefaults.standard.set(data,forKey:"ducking.settings")
            return
        }
        #endif
        guard var location else { throw CocoaError(.fileNoSuchFile) }
        try data.write(to:location,options:Self.fileOptions)
        var metadata = URLResourceValues()
        metadata.isExcludedFromBackup = true
        try? location.setResourceValues(metadata)
    }
    static func clean(_ value:String) -> String? {
        let word = value.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:"’",with:"'")
        guard (1...40).contains(word.count), word.first?.isLetter == true,
              word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "'" }) else { return nil }
        return word
    }
    mutating func add(_ value:String) {
        guard let word = Self.clean(value) else { return }
        words.removeAll { $0.lowercased() == word.lowercased() }
        words.append(word)
        words.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    mutating func calibrate(_ profile: TouchProfile?) {
        calibration = profile
        calibrationID = UUID()
    }
}

struct Calibration {
    // All letters on the same staggered grid as the extension.
    static let prompts = ["quick","brown","fox","jumps","over","the","lazy","dog"]
    static let text = prompts.joined()
    private(set) var count = 0
    private(set) var retries = 0
    private(set) var profile = TouchProfile()
    private var lastTime = -Double.infinity
    private var origin: Point?
    var target: Character? { Self.text.dropFirst(count).first }
    var finished: Bool { count == Self.text.count }
    mutating func accept(_ point:Point, now:Double) {
        guard let letter = target, let center = Layout.centers[letter] else { return }
        guard point.distance(center) < 0.80 else { retries += 1; return }
        profile.learn([.init(point:point,fast:now-lastTime < 0.17,origin:origin)],word:String(letter))
        count += 1
        origin = point
        lastTime = now
    }
}

enum Field: Equatable {
    case normal, email, url, number, decimal, credential
    var numeric: Bool { self == .number || self == .decimal }
    var literal: Bool { self != .normal }
}

enum SuggestionBar {
    enum Shortcut: String, CaseIterable {
        case automatic, paste, snippets, review, hidden

        func visible(pasteEnabled:Bool, hasSnippets:Bool, canReview:Bool, canUndo:Bool, emoji:Bool) -> Action? {
            if self == .hidden { return nil }
            if self == .automatic && canUndo { return .undo }
            if (self == .automatic || self == .paste) && pasteEnabled { return .paste }
            if self == .snippets && hasSnippets { return .snippets }
            if canReview && (self == .review || (self == .automatic && !emoji)) { return .review }
            return nil
        }
    }
    enum Action { case paste, snippets, review, undo }

    // iOS 27.3 portrait: the native 44 pt strip ends 8 pt before Q.
    // UIKit already draws 17 pt above the extension. Q has 4 pt of top padding.
    static let height = 44.0
    static let portraitReserve = height + 8 - 17 - 4
    static func keyboardHeight(compact:Bool) -> Double {
        compact ? height + 4*41.5 : portraitReserve + 4*56
    }
    static let minimumWidth = 56.0

    // Keep equal targets for short predictions. Transfer just enough space
    // from shorter words to fit a long one, keeping a tappable minimum.
    static func widths(available:Double, ideal:[Double]) -> [Double] {
        guard !ideal.isEmpty else { return [] }
        let equal = max(0,available)/Double(ideal.count)
        let minimum = min(equal,minimumWidth)
        let demand = ideal.map { max(0,$0-equal) }
        let spare = ideal.map { max(0,equal-max(minimum,$0)) }
        let needed = demand.reduce(0,+)
        let free = spare.reduce(0,+)
        guard needed > 0, free > 0 else { return Array(repeating:equal,count:ideal.count) }
        let transfer = min(needed,free)
        return ideal.indices.map { equal + transfer*(demand[$0]/needed - spare[$0]/free) }
    }
}

struct TapAreas: Codable, Equatable {
    var leftShare = 50
    var upperShare = 50
    var edgeReach = 100
    var letterShare = 75
}

enum GridHit: Equatable {
    case key(Character), shift, delete, ignored
}

// Coordinates use key pitches. Derive each boundary from the actual padding
// in points so even extreme preferences leave the visible keycaps intact.
struct TapGrid {
    static let outerInset = 3.5
    static let horizontal = 3.0
    static let vertical = 4.1
    static let controlSpacing = 0.20

    let width: Double
    let height: Double
    var areas = TapAreas()
    var rows = Layout.rows

    private func fraction(_ percent:Int) -> Double { Double(min(100,max(0,percent))) / 100 }

    var rowShift: Double { (2*fraction(areas.upperShare)-1)*Self.vertical }
    private var columnShift: Double { (2*fraction(areas.leftShare)-1)*Self.horizontal }
    private var controlBoundary: Double {
        1.5*width + Self.horizontal - (Self.controlSpacing*width + 2*Self.horizontal)*fraction(areas.letterShare)
    }
    func row(_ point:Point) -> Int {
        min(2,max(0,Int(point.y-rowShift/height)))
    }

    // Actual UIKit targets in points. Side strips are separate controls.
    func keyFrame(row:Int,column:Int,top:Double) -> CGRect {
        let count = rows[row].count
        let offset = Double(10-count)*width/2
        let start = offset + Double(column)*width + columnShift
        let boundary = row == 2 ? controlBoundary : offset + Self.horizontal
        let left = column == 0 ? boundary : start
        let right = column == count-1 ? 10*width-boundary : start+width
        let y = row == 0 ? 0 : top+Double(row)*height+rowShift
        let bottom = top+Double(row+1)*height+(row == 2 ? 0 : rowShift)
        return CGRect(x:Self.outerInset+left,y:y,width:right-left,height:bottom-y)
    }

    // Measure the blank strip in screen points, starting at the outer edge.
    func sideMargin(row:Int) -> (blank:Double, active:Double) {
        let blank = Self.outerInset + Self.horizontal + (10-Double(rows[row].count))*width/2
        return (blank,blank*fraction(areas.edgeReach))
    }

    func resolve(_ point:Point) -> GridHit {
        let y = row(point)
        let letters = Array(rows[y])
        let offset = (10-Double(letters.count))/2
        if y == 2 {
            let cutoff = controlBoundary/width
            if point.x < cutoff { return .shift }
            if point.x >= 10-cutoff { return .delete }
        } else if areas.edgeReach < 100 {
            let margin = sideMargin(row:y)
            let distance = min(point.x,10-point.x)*width + Self.outerInset
            if distance < margin.blank - margin.active { return .ignored }
        }
        let shift = columnShift/width
        let index = min(letters.count-1,max(0,Int(point.x-offset-shift)))
        return .key(letters[index])
    }

    // Keep learned offsets inside the keycaps. A tap in a shared gap or
    // outer margin already has an explicit owner, even at a staggered corner.
    func inGap(_ point:Point, for letter:Character) -> Bool {
        guard let center = Layout.centers[letter] else { return false }
        return abs(point.x-center.x)*width >= width/2-Self.horizontal ||
               abs(point.y-center.y)*height >= height/2-Self.vertical
    }
}

// UIKit can report the same batch through more than one pad. Each contact
// starts once. Keep a thumb until lift even after its letter is committed.
struct ThumbRoll<ID: Hashable> {
    private var down: [ID:Double] = [:]
    private(set) var pending: ID?

    func contains(_ id:ID) -> Bool { down[id] != nil }
    mutating func begin(_ id:ID, time:Double, letter:Bool) -> Bool? {
        guard down[id] == nil else { return nil }
        let quickPair = letter && down.values.contains { time >= $0 && time-$0 < 0.145 }
        down[id] = letter ? time : -.infinity
        pending = id
        return quickPair
    }
    mutating func committed() { pending = nil }
    mutating func lift(_ id:ID) -> Bool {
        down[id] = nil
        return id == pending
    }
}

// Track only the first substantial move. A long press ending with a
// sudden slip has a very short movement interval despite its duration.
struct SwipeMotion {
    private var onset: Double?
    mutating func observe(start:Point, point:Point, at time:Double) {
        guard onset == nil else { return }
        if start.distance(point) >= 0.16 { onset = time }
    }
    func movingTime(until end:Double) -> Double { max(0,end-(onset ?? end)) }
}

enum SwipeSensitivity: String, Codable, CaseIterable {
    case off, low, balanced, high

    // Use key widths and rows instead of pixels. Short adjacent-key words
    // need a continuous, deliberate drag, not just a displaced lift sample.
    func accepts(_ path:[Point], duration:Double, midWord:Bool, rollover:Bool = false,
                 movingFor:Double? = nil) -> Bool {
        guard self != .off, let start = path.first, let end = path.last else { return false }
        if self == .high {
            if rollover && duration < 0.15 { return path.contains { start.distance($0) >= 1.8 } }
            return path.contains { start.distance($0) > 0.76 }
        }
        guard path.count >= 4 else { return false }
        let low = self == .low
        guard duration >= (low ? 0.085 : 0.055) else { return false }
        let radius = midWord ? (low ? 2.3 : 1.85) : (low ? 1.6 : 1.18)
        let moving = path.dropLast()
        // Overlapping short taps stay taps even when one thumb lingers.
        if rollover && !moving.contains(where:{ start.distance($0) >= 1.8 }) { return false }
        if !midWord, let movingFor, movingFor < 0.036,
           !moving.contains(where:{ start.distance($0) >= 1.8 }) {
            // A fast drag can still be deliberate if the finger reached
            // its target before the final lift event.
            let jump = path[path.count-2].distance(end)
            if movingFor < 0.025 || jump > 0.34*start.distance(end) { return false }
        }
        if moving.contains(where:{ start.distance($0) >= radius }) { return true }
        // Short sweeps must make ordered progress through both halves.
        // For a partial key width also require evidence for a familiar pair.
        if !low && !midWord && !rollover && duration >= 0.08 && path.count >= 6 {
            let distance = start.distance(end)
            let minimum = duration < 0.11 ? 0.82 : 0.56
            // Compact turns can finish close to where they started.
            // Look for a distinct corner or a return over a second key.
            if duration >= 0.15, path.count >= 8, distance < 0.82,
               Self.hasTurn(path,start,end,distance) { return true }
            if distance >= minimum && distance < 1.35 &&
               (distance >= 0.82 || Self.adjacentSweep(start,end) ||
                (duration >= 0.15 && distance >= 0.65 && moving.contains { start.distance($0) >= 0.82 })) {
                var early = false
                for p in moving.dropFirst() {
                    let t = ((p.x-start.x)*(end.x-start.x)+(p.y-start.y)*(end.y-start.y))/(distance*distance)
                    if early && (0.54...0.88).contains(t) { return true }
                    if (0.12...0.46).contains(t) { early = true }
                }
            }
        }
        guard !midWord, duration >= (low ? 0.16 : 0.105),
              start.distance(end) >= (low ? 0.95 : 0.82) else { return false }
        let halfway = Point((start.x+end.x)/2,(start.y+end.y)/2)
        return path.dropFirst().dropLast().contains { $0.distance(halfway) < 0.36 }
    }

    private static func hasTurn(_ path:[Point],_ a:Point,_ b:Point,_ distance:Double) -> Bool {
        let dx = b.x-a.x, dy = b.y-a.y
        // Ignore lift noise and a single errant sample. The corner should
        // be away from both ends and well off the line joining them.
        var support = 0
        for p in path.dropFirst(2).dropLast(2) {
            let cross = abs(dx*(p.y-a.y)-dy*(p.x-a.x))
            if distance >= 0.55 && cross > 0.38*distance &&
               p.distance(a) >= 0.57 && p.distance(b) >= 0.47 {
                support += 1
                if support >= 2 { return true }
            } else { support = 0 }
        }
        // For an out-and-back stroke the chord can vanish entirely.
        // Only accept a reversal that visits a plausible neighboring key.
        guard distance < 0.68 else { return false }
        for (start,turn) in reversals where a.distance(start) < 0.7 && b.distance(start) < 0.7 {
            // A shifted thumb can miss the middle key on the same side
            // as both endpoints. Move the expected turn partway with it.
            let target = Point(turn.x+0.25*(a.x+b.x-2*start.x),turn.y+0.25*(a.y+b.y-2*start.y))
            var count = 0
            for p in path.dropFirst(2).dropLast(2) {
                if target.distance(p) < 0.54 && a.distance(p) > 0.54 && b.distance(p) > 0.5 {
                    count += 1
                    if count >= 2 { return true }
                } else { count = 0 }
            }
        }
        return false
    }

    private static let reversals: [(Point,Point)] = ["pop","lol","dad"].map { word in
        let keys = Layout.path(word)
        return (keys[0],keys[1])
    }

    // Only very short drags need a language prior. Longer gestures still
    // have the entire swipe vocabulary. Cache the QWERTY landmarks once.
    private static let neighbors: [(Point,Point)] = [
        "we","as","uh","ok","hi","er","aw","dr","re","ik","jk","nm","fr","ty",
        "dw","tf","ft","op","gf","ed","de","gc"
    ].map { word in
        let keys = Layout.path(word)
        return (keys[0],keys[1])
    }

    private static func adjacentSweep(_ a:Point,_ b:Point) -> Bool {
        let dx = b.x-a.x, dy = b.y-a.y
        for (start,end) in neighbors where a.distance(start) <= 0.72 && b.distance(end) <= 0.76 {
            let x = end.x-start.x, y = end.y-start.y
            // Accept similar offsets at both ends. Reject sideways drift,
            // especially when the movement only grazes the next key.
            let along = x*dx+y*dy, across = abs(x*dy-y*dx)
            if along > 0.42 && across < along*0.9 { return true }
        }
        return false
    }
}

enum Editing {
    static func deletionCount(_ before:String) -> Int {
        let input = before.reversed()
        let spaces = input.prefix { $0 == " " || $0 == "\t" }.count
        let rest = input.dropFirst(spaces)
        guard let c = rest.first else { return spaces }
        if c.isNewline { return max(1,spaces) }
        func part(_ x:Character) -> Bool { x.isLetter || x.isNumber || "'’_".contains(x) }
        guard part(c) else { return spaces+1 }
        return spaces + rest.prefix(while:part).count
    }

    // The delay setting only affects the first repeat. Twelve single
    // characters and a pause give the thumb time to lift before word mode.
    static func deleteRepeat(_ index:Int, literal:Bool) -> (words:Int, interval:Int) {
        if literal || index < 11 { return (0,90) }
        if index == 11 { return (0,310) }
        return (index < 19 ? 1 : 2,360)
    }

    static func repeatCount(_ before:String, words:Int) -> Int {
        guard words > 0 else { return min(1,before.count) }
        var count = deletionCount(before)
        // Give a paragraph break its own tick. Limit the number of proxy
        // calls per tick for long unbroken runs of text.
        if words > 1, count < before.count, before.last?.isNewline == false {
            let rest = String(before.dropLast(count))
            if rest.last?.isNewline == false { count += deletionCount(rest) }
        }
        return min(count,24)
    }

    static func cursorSteps(_ distance:Double) -> Int { Int(distance / 7) }
    static func deleteSteps(_ distance:Double) -> Int {
        distance < 22 ? 0 : 1 + Int((distance-22)/42)
    }
    static let alternates: [Character:String] = [
        "q":"1","w":"2","e":"3éèêëē","r":"4","t":"5","y":"6ÿ","u":"7úùüû","i":"8íìîï",
        "o":"9óòöôøœ","p":"0","a":"@áàâäãåæ","s":"#ßśš","d":"$","f":"%","g":"&",
        "h":"-","j":"+","k":"(","l":")ł","z":"*žź","x":"\"","c":"çćč","v":"'",
        "b":":","n":"ñń","m":"?",".":"…","?":"¿","!":"¡","$":"€£¥₹","-":"–—•"
    ]
    static func alternatives(_ key:String, shifted:Bool) -> [String] {
        guard let c=key.first, let choices=alternates[c] else { return [] }
        return choices.map { shifted ? String($0).uppercased() : String($0) }
    }
}

struct EmojiSuggestion: Equatable {
    let emoji: String
    let suffix: String

    init?(_ text: String, committed: Bool) {
        let spaced = text.last == " "
        let end = text.dropLast(spaced ? 1 : 0)
        let word = end.reversed().prefix(24).prefix { $0.isLetter }
        guard !word.isEmpty else { return nil }
        let boundary = end.dropLast(word.count).last
        if let boundary, !boundary.isWhitespace, !"([“\"".contains(boundary) { return nil }
        let token = String(word.reversed())
        guard let match = Self.lookup[token.lowercased()] else { return nil }
        emoji = match
        suffix = spaced ? (committed ? token+" " : "") : token
    }

    // Each line groups exact aliases. Keep emoji out of the language model.
    private static let lookup: [String:String] = {
        var result = [String:String]()
        for line in """
        👋 hi hello hey bye goodbye wave howdy
        🙏 thanks thank thankful please pray prayers praying grateful thx ty
        😂 lol loll laughing laugh haha hahaha funny hilarious tears
        🤣 lmao lmfao rofl
        💀 dead skull
        😭 crying sob sobbing cry
        🥹 touched
        🥺 pleading
        😊 happy smile smiling glad
        😁 grin grinning
        😍 gorgeous beautiful adorable obsessed
        🥰 cute lovely
        😘 kiss kisses
        🤗 hug hugs
        😉 wink
        😎 cool sunglasses
        😏 smirk
        😅 awkward sweat
        😢 sad unhappy
        😔 disappointed
        😡 angry mad furious
        😱 scared screaming scream
        😴 tired sleepy sleeping sleep nap
        🤔 thinking hmm
        🤷 shrug idk
        🤦 facepalm smh
        🙄 eyeroll
        🤯 mindblown
        😮 wow omg
        🤩 amazing
        🤫 shh quiet
        🤞 fingerscrossed
        🤝 handshake deal
        👍 yes yep ok okay sure agreed
        👎 nope dislike
        👏 clap clapping applause
        🙌 yay hooray
        💪 strong muscle gym workout
        ✌️ peace
        🫶 support
        ❤️ love heart hearts ily luv
        💔 heartbroken heartbreak
        💕 loves
        💋 lipstick
        💯 hundred facts
        🔥 fire lit flames hot
        🧢 cap
        🐐 goat
        👀 eyes looking
        🧠 brain
        🎉 party congrats congratulations celebrate celebration
        🎂 birthday bday cake
        🎁 gift gifts present
        🎈 balloon balloons
        🍻 cheers beers
        🥂 toast
        🎄 christmas xmas
        🎃 halloween pumpkin
        💍 ring engaged engagement
        💒 wedding
        🎓 graduation graduate
        🏆 trophy winner win winning
        👑 crown king queen
        💎 diamond gem
        ✨ sparkles sparkle magic
        ⭐ star stars
        ☀️ sunny sun sunshine morning
        🌙 moon night goodnight
        🌧️ rain raining rainy
        ⛈️ storm thunder
        ⚡ lightning energy
        ❄️ snow snowing winter cold
        🌈 rainbow
        ☁️ cloud cloudy clouds
        🌊 ocean sea waves
        🏖️ beach vacation
        🏔️ mountain mountains
        🌍 earth world planet
        🌹 rose roses
        🌸 flower blossom spring
        💐 flowers bouquet
        🌻 sunflower
        🌳 tree trees
        🌱 plant plants
        🍂 autumn fall
        🍀 luck lucky
        🐶 dog dogs puppy puppies
        🐱 cat cats kitten kittens kitty
        🦆 duck ducks ducking
        🐥 chick
        🐦 bird birds
        🐧 penguin
        🐻 bear
        🐼 panda
        🐰 bunny rabbit
        🦊 fox
        🐺 wolf
        🦁 lion
        🐯 tiger
        🐵 monkey
        🐘 elephant
        🐷 pig
        🐮 cow
        🐴 horse
        🦄 unicorn
        🦋 butterfly
        🐝 bee bees
        🐍 snake
        🐸 frog
        🐢 turtle
        🐟 fish
        🐬 dolphin
        🦈 shark
        🍕 pizza
        🍔 burger burgers hamburger
        🍟 fries
        🌮 taco tacos
        🌯 burrito
        🍣 sushi
        🍜 ramen noodles
        🍝 pasta spaghetti
        🍚 rice
        🍞 bread
        🥐 croissant
        🥞 pancakes
        🧀 cheese
        🍗 chicken
        🥓 bacon
        🥩 steak
        🥗 salad
        🍎 apple apples
        🍌 banana bananas
        🍓 strawberry strawberries
        🍇 grapes
        🍉 watermelon
        🍍 pineapple
        🥭 mango
        🥑 avocado
        🍑 peach
        🍒 cherry cherries
        🍋 lemon
        🍊 orange
        🌶️ spicy chili
        🍿 popcorn
        🍪 cookie cookies
        🍩 donut donuts doughnut
        🍫 chocolate
        🍦 icecream
        🍬 candy
        ☕️ coffee espresso latte cappuccino
        🍵 tea matcha
        💧 water
        🍺 beer
        🍷 wine
        🍸 cocktail drinks
        🍽️ food dinner lunch hungry
        ⚽️ soccer
        🏈 football
        🏀 basketball
        ⚾️ baseball
        🎾 tennis
        🏏 cricket
        🏃 running run
        🚲 bike bicycle cycling
        🚗 car cars driving drive
        🚕 taxi cab
        🚂 train
        🚌 bus
        ✈️ plane flight flying travel airplane
        🚀 rocket launch
        🏠 home house
        📍 location pin
        📱 phone iphone mobile
        📞 call calling
        💻 laptop computer coding
        📸 photo photos picture pictures camera
        🎧 headphones
        🎵 music song songs
        🎤 sing singing karaoke
        🎸 guitar
        🎬 movie movies film
        🎮 game games gaming
        📚 books study studying
        📖 book reading
        💡 idea
        💰 money cash
        ⏰ alarm
        🔑 key keys
        ✅ done check completed
        ❌ wrong cancel
        🚨 emergency urgent
        ⚠️ warning
        👻 ghost
        🤡 clown
        🤖 robot
        👽 alien
        💩 poop
        """.split(separator:"\n") {
            let parts = line.split(separator:" ")
            for alias in parts.dropFirst() { result[String(alias)] = String(parts[0]) }
        }
        return result
    }()
}
