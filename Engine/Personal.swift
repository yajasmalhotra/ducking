import Foundation

enum SwipeInk: String, Codable, CaseIterable {
    case blue, mint, purple, orange, graphite, hidden
}

// Persist sRGB components only. Text and outlines adapt to appearance.
struct KeyboardColors: Codable, Equatable {
    struct Tint: Codable, Equatable {
        let red, green, blue: UInt8
        var darkText: Bool {
            func linear(_ component:UInt8) -> Double {
                let s = Double(component)/255
                return s <= 0.04045 ? s/12.92 : pow((s+0.055)/1.055,2.4)
            }
            let luminance = 0.2126*linear(red)+0.7152*linear(green)+0.0722*linear(blue)
            return luminance > 0.179
        }
    }
    var suggestion, keys, action: Tint?
}

// Only user-reviewed imports are persisted. UIKit's supplementary
// dictionary is a separate, in-memory resource.
struct AppleEntry: Codable, Hashable, Identifiable, Sendable {
    let shortcut: String
    let text: String
    var id: String { shortcut.isEmpty ? "word:"+text.lowercased() : "key:"+shortcut }
    static let limit = 2048
    static let maxBytes = 2 * 1024 * 1024

    init?(_ shortcut:String, _ text:String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 1024, !text.contains(where:\.isNewline),
              shortcut.utf8.count <= 64, !shortcut.contains(where:\.isWhitespace) else { return nil }
        if shortcut.isEmpty || shortcut == text {
            guard Self.validSpelling(text) else { return nil }
            self.shortcut = ""
        } else {
            self.shortcut = shortcut
        }
        self.text = text
    }

    static func validSpelling(_ value:String) -> Bool {
        value.utf8.count <= 128 && value.first?.isLetter == true &&
            value.allSatisfy { $0.isLetter || $0.isNumber || "'’- ".contains($0) }
    }

    static func names(_ parts:[String]) -> [Self] {
        parts.flatMap { part in
            part.split(whereSeparator:\.isWhitespace).compactMap { Self("",String($0)) }
        }
    }

    // Both XML and binary property lists are produced by Apple tools.
    static func replacements(_ data:Data) throws -> [Self] {
        guard data.count <= maxBytes,
              let rows = try PropertyListSerialization.propertyList(from:data,format:nil) as? [[String:Any]]
        else { throw CocoaError(.fileReadCorruptFile) }
        return rows.compactMap { row in
            guard let text = (row["with"] ?? row["phrase"]) as? String else { return nil }
            let raw = row["replace"] ?? row["shortcut"] ?? ""
            guard let key = raw as? String else { return nil }
            return Self(key,text)
        }
    }

    static func newEntries(_ entries:[Self], for settings:Preferences) -> [Self] {
        var keys = Set(settings.imported.map(\.id))
        for word in settings.words { keys.insert("word:"+word.lowercased()) }
        let saved = Set(settings.words.map { $0.lowercased() })
        var result = [Self]()
        var ambiguous = Set<String>()
        var seen = [String:String]()
        for entry in entries where !keys.contains(entry.id) && !saved.contains(entry.shortcut.lowercased()) {
            if let other = seen[entry.id] {
                if !entry.shortcut.isEmpty && other != entry.text { ambiguous.insert(entry.id) }
                continue
            }
            seen[entry.id] = entry.text
            result.append(entry)
        }
        return result.filter { !ambiguous.contains($0.id) }
    }
}

struct CurrencyQuery {
    let amount:Decimal
    let base,quote:String

    func converted(at rate:Decimal,locale:Locale = .current) -> String {
        var digits:Int32 = 2
        if !CFNumberFormatterGetDecimalInfoForCurrencyCode(quote as CFString,&digits,nil) {
            digits = 2
        }
        let value = amount * rate
        let style = Decimal.FormatStyle(locale:locale).precision(.fractionLength(Int(digits)))
        let rendered = value.formatted(style)
        // Tiny conversions can be smaller than the destination's smallest unit.
        if value != 0 && rendered == Decimal.zero.formatted(style) {
            return value.formatted(style.precision(.significantDigits(2...3)))+" "+quote
        }
        return rendered+" "+quote
    }

    init?(_ query:String) {
        guard query.utf8.count <= 64, query.utf8.allSatisfy({ $0 < 128 }),
              let match = query.uppercased().wholeMatch(of:#/([0-9]{1,10}(?:\.[0-9]{1,4})?) *([A-Z]{3}) +(?:TO +)?([A-Z]{3})/#),
              let amount = Decimal(string:String(match.1),locale:Locale(identifier:"en_US_POSIX")),
              match.2 != match.3 else { return nil }
        self.amount = amount
        base = String(match.2)
        quote = String(match.3)
    }
}

enum ToolLink {
    static func make(_ template:String,query:String) -> String? {
        guard template.hasPrefix("https://"), template.count <= 256, query.count <= 150,
              let encoded = query.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
              let url = URL(string:template.replacingOccurrences(of:"{query}",with:encoded),encodingInvalidCharacters:false),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              !template.dropFirst(8).prefix(while: { !"/?#".contains($0) }).contains("{query}") else { return nil }
        return url.absoluteString
    }
}

struct Preferences: Codable {
    private var appleSuggestions: Bool?
    var useAppleSuggestions: Bool {
        get { appleSuggestions ?? true }
        set { appleSuggestions = newValue }
    }
    private var importedEntries: [AppleEntry]?
    var imported: [AppleEntry] {
        get { importedEntries ?? [] }
        set { importedEntries = newValue.isEmpty ? nil : Array(newValue.prefix(AppleEntry.limit)) }
    }

    // Short names can be ordinary words or initialisms. Reserve personal
    // swipe priority for longer spellings the user chose explicitly.
    var importedSwipeNames: [String] {
        imported.compactMap { item -> String? in
            guard item.shortcut.isEmpty, (5...24).contains(item.text.utf8.count),
                  item.text.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
            return item.text
        }
    }
    var writingStyle:String?
    var translateFrom:String?
    var translateTo:String?
    var writingCommands:[String]?
    var customKeys:[String]?
    var quicklinks:[String]?
    var giphyKey: String?
    private var palette: KeyboardColors?
    var colors: KeyboardColors {
        get { palette ?? KeyboardColors() }
        set { palette = newValue == KeyboardColors() ? nil : newValue }
    }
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
    private var impactPercent: Int?
    var hapticStrength: Int {
        get { min(100,max(5,impactPercent ?? 65)) }
        set { impactPercent = min(100,max(5,newValue)) }
    }
    var keyImpact: CGFloat? { haptics ? CGFloat(hapticStrength)/100 : nil }
    private var clicksEnabled:Bool?
    private var recentPasteEnabled:Bool?
    var suggestRecentPaste:Bool {
        get { recentPasteEnabled ?? true }
        set { recentPasteEnabled = newValue }
    }
    private var swipeTicksEnabled:Bool?
    private var cursorTicksEnabled:Bool?
    var keyboardSounds:Bool {
        get { clicksEnabled ?? true }
        set { clicksEnabled = newValue }
    }
    var swipeHaptics:Bool {
        get { swipeTicksEnabled ?? true }
        set { swipeTicksEnabled = newValue }
    }
    var cursorHaptics:Bool {
        get { cursorTicksEnabled ?? true }
        set { cursorTicksEnabled = newValue }
    }
    var swipeImpact:CGFloat? {
        guard swipeHaptics, swipeSensitivity != .off, let keyImpact else { return nil }
        return keyImpact * 0.15
    }
    var cursorImpact:CGFloat? {
        guard cursorHaptics, let keyImpact else { return nil }
        return keyImpact * 0.5
    }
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
        get { min(Self.delayRange.upperBound,max(Self.delayRange.lowerBound,repeatDelayMS ?? 575)) }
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

    private static func read(from location:URL?) -> Data? {
        #if os(macOS)
        if location == nil { return UserDefaults.standard.data(forKey:"ducking.settings") }
        #endif
        guard let location else { return nil }
        return try? Data(contentsOf:location)
    }

    static func load(from location:URL? = url) -> Self {
        guard let data = read(from:location) else { return Self() }
        return (try? JSONDecoder().decode(Self.self,from:data)) ?? Self()
    }

    // Keep one decoded copy per keyboard controller. Always read the file
    // so locked, removed or atomically replaced settings take effect on
    // the next appearance, even when the new file has the same length.
    struct SessionReader {
        private var last:(data:Data,settings:Preferences)?

        mutating func load(from location:URL? = Preferences.url) -> Preferences {
            guard let data = Preferences.read(from:location) else {
                last = nil
                return Preferences()
            }
            if let last, last.data == data { return last.settings }
            guard let settings = try? JSONDecoder().decode(Preferences.self,from:data) else {
                last = nil
                return Preferences()
            }
            last = (data,settings)
            return settings
        }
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

// The keyboard is hosted in a different window from the welcome screen.
// On Duo the side status bar constrains the prompt but not the letter grid.
struct CalibrationPlacement: Equatable {
    let width:Double
    let leading:Double
    let trailing:Double
    let bottom:Double
    let footer:Double
    let inlineGlobe:Bool

    init(safeWidth:Double,safeHeight:Double,top:Double,leading:Double,trailing:Double,bottom:Double,
         compact:Bool,hasDivision:Bool) {
        let sideBar = top == 0 && bottom > 0 && min(leading,trailing) == 0 && max(leading,trailing) > 0
        inlineGlobe = sideBar || hasDivision
        if inlineGlobe {
            // Measured extension margins in iOS 27.3. The wide layouts
            // have room on both ends, including when the hinge is open.
            let span = safeWidth + leading + trailing
            let wide = span > safeHeight + top + bottom
            let margin = wide ? 75.0 : 7.0
            width = max(0,span - 2*margin)
            self.leading = margin - leading
            self.trailing = margin - trailing
            self.bottom = (wide ? 16 : hasDivision ? 70 : 32) - bottom
            footer = 0
        } else {
            width = safeWidth
            self.leading = 0
            self.trailing = 0
            self.bottom = 0
            footer = !compact && bottom > 0 ? max(0,75-bottom) : 0
        }
    }
}

struct Calibration {
    // All letters on the same staggered grid as the extension.
    static let prompts = ["quick","brown","fox","jumps","over","the","lazy","dog"]
    static let text = prompts.joined()
    private(set) var count = 0
    private(set) var retries = 0
    private(set) var profile = TouchProfile()
    // At most one aggregate per prompt letter, in memory only. Restoring
    // the profile also reverses side, pace, spread and direction updates.
    private var history = [TouchProfile]()
    var canUndo:Bool { !history.isEmpty && !finished }
    private var lastTime = -Double.infinity
    private var origin: Point?
    var target: Character? { Self.text.dropFirst(count).first }
    var finished: Bool { count == Self.text.count }
    var currentPrompt:(word:String,offset:Int,index:Int) {
        var offset = count
        for (index,word) in Self.prompts.enumerated() {
            if offset < word.count { return (word,offset,index) }
            offset -= word.count
        }
        return ("",0,Self.prompts.count)
    }

    // The welcome exercise can be interrupted before preferences exist.
    // Only retain aggregate offsets and a position in the fixed exercise.
    // Never carry a touch origin or timing across the interruption.
    private struct Checkpoint:Codable {
        let exercise:String
        let date:Date
        let count:Int
        let profile:TouchProfile
    }
    static var checkpointURL:URL {
        URL.cachesDirectory.appendingPathComponent("ducking-welcome.json")
    }
    static func discardCheckpoint(at url:URL = checkpointURL) {
        try? FileManager.default.removeItem(at:url)
    }
    func pause(at url:URL = checkpointURL,now:Date = Date()) {
        guard count > 0, !finished else { Self.discardCheckpoint(at:url); return }
        let checkpoint = Checkpoint(exercise:Self.text,date:now,count:count,profile:profile)
        do {
            try JSONEncoder().encode(checkpoint).write(to:url,options:Preferences.fileOptions)
        } catch {
            // Never roll back to an older attempt if a new write fails.
            Self.discardCheckpoint(at:url)
        }
    }
    static func resume(from url:URL = checkpointURL,now:Date = Date()) -> Self? {
        guard let data = try? Data(contentsOf:url) else { return nil }
        guard let saved = try? JSONDecoder().decode(Checkpoint.self,from:data),
              saved.exercise == text, (1..<text.count).contains(saved.count),
              (0..<86400).contains(now.timeIntervalSince(saved.date)) else {
            discardCheckpoint(at:url)
            return nil
        }
        var session = Calibration()
        session.count = saved.count
        session.profile = saved.profile
        return session
    }
    mutating func breakSequence() {
        lastTime = -.infinity
        origin = nil
    }
    mutating func undo() {
        guard canUndo, let previous = history.popLast() else { return }
        profile = previous
        count -= 1
        breakSequence()
    }
    mutating func accept(_ point:Point, now:Double) {
        guard let letter = target, let center = Layout.centers[letter] else { return }
        guard point.distance(center) < 0.80 else {
            retries += 1
            breakSequence()
            return
        }
        history.append(profile)
        profile.learn([.init(point:point,fast:now-lastTime < 0.17,origin:origin)],word:String(letter))
        count += 1
        if finished {
            history.removeAll()
            breakSequence()
            return
        }
        origin = point
        lastTime = now
    }
}

enum Field: Equatable {
    case normal, name, email, url, number, decimal, numbersAndPunctuation, credential
    var numeric: Bool { self == .number || self == .decimal }
    var literal: Bool { self != .normal }
}

enum Capitalization {
    case none, sentences, words, allCharacters

    var shiftsAfterWord:Bool { self == .words || self == .allCharacters }

    func shifts(after text:String?) -> Bool {
        switch self {
        case .none: return false
        case .allCharacters: return true
        case .words:
            guard let text else { return false }
            guard let last = text.last else { return true }
            return last.isWhitespace || "-‐‑'’".contains(last)
        case .sentences:
            guard let text, text.last?.isLetter != true else { return false }
            let trimmed = text.trimmingCharacters(in:.whitespaces)
            return trimmed.isEmpty || text.last == "\n" ||
                (text.last == " " && ".!?".contains(trimmed.last ?? " "))
        }
    }
}

enum ReturnAction:String, CaseIterable {
    case `return`, search, send, go, next, done, join, route, `continue`, emergency
    var symbol:String {
        switch self {
        case .return: return "return"
        case .search: return "magnifyingglass"
        case .send: return "arrow.up"
        case .next: return "chevron.right"
        case .done: return "checkmark"
        case .go, .join, .continue: return "arrow.right"
        case .route: return "arrow.triangle.turn.up.right.diamond"
        case .emergency: return "phone.fill"
        }
    }
    var label:String { self == .emergency ? "Emergency Call" : rawValue.capitalized }
    var prominent:Bool { self != .return && self != .next }
}

enum InputLayout { case standard, webSearch, social }

// Keep the defaults in visual order, with .com under a stationary hold.
enum AddressEnding:CaseIterable {
    case net, org, com, regional, edu

    static func country(_ region:String?) -> String {
        guard let region, region.utf8.count == 2, region.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0)
        }) else { return ".io" }
        let code = region.lowercased()
        return code == "gb" ? ".uk" : "." + code
    }

    static let local = country(Locale.current.region?.identifier)
    var label:String {
        switch self {
        case .net: return ".net"
        case .org: return ".org"
        case .com: return ".com"
        case .regional: return Self.local
        case .edu: return ".edu"
        }
    }
}

enum SuggestionBar {
    enum Shortcut: String, CaseIterable {
        case automatic, paste, snippets, hidden, quickFix

        func visible(pasteEnabled:Bool, hasSnippets:Bool, canUndo:Bool, canReview:Bool = false) -> Action? {
            switch self {
            case .automatic: return canUndo ? .undo : nil
            case .paste: return pasteEnabled ? .paste : nil
            case .snippets: return hasSnippets ? .snippets : nil
            case .quickFix: return canUndo ? .undo : (canReview ? .quickFix : nil)
            case .hidden: return nil
            }
        }
    }
    enum Action { case paste, snippets, undo, quickFix }

    // Reserve the entire strip inside the extension. The portrait
    // backdrop starts at the extension's top edge. The first keycap
    // starts another four points below the first row's hit area.
    static let height = 44.0
    static let portraitReserve = height + 4
    // The system owns the bottom 75 pt on the 402 pt portrait phone.
    // Its 328 pt keyboard leaves 253 pt for the extension. Keep the
    // three letter rows at the native pitch and shorten the bottom inset.
    static let regularPitch = 54.0
    static let regularHeight = portraitReserve + 3*regularPitch + 43
    static func keyboardHeight(compact:Bool, width:Double) -> Double {
        if compact { return height + 4*41.5 }
        return width < 420 ? regularHeight : portraitReserve + 4*56
    }
    static let minimumWidth = 56.0

    // Measure the rendered labels (including their padding) before
    // applying a tap target minimum. Otherwise “I” measures like “The”.
    static func requiredWidth(ideal:[Double]) -> Double {
        ideal.reduce(0) { $0 + max(minimumWidth,$1) }
    }

    // Keep a pair's winner centered while the labels fit. As they grow,
    // give back the trailing space continuously, keeping up to 9 extra
    // points per button before reserving a blank third column.
    static func columnWidths(available:Double, ideal:[Double]) -> [Double] {
        guard ideal.count == 2 else { return widths(available:available,ideal:ideal) }
        let centered = widths(available:available,ideal:ideal+[ideal[0]])
        let spare = max(0,available-requiredWidth(ideal:ideal)-18)
        if centered[0] <= spare { return [centered[0],centered[1]] }
        return widths(available:available-spare,ideal:ideal)
    }

    static func widths(available:Double, ideal:[Double]) -> [Double] {
        // Equal extra space around every label puts the divider halfway
        // between its neighbors. A very short word can hit the touch
        // minimum first. Reserve it and share the rest among the others.
        var spare = max(0,available - ideal.reduce(0,+))
        var extra = 0.0
        for (i, width) in ideal.sorted().enumerated() {
            extra = spare / Double(ideal.count-i)
            if width + extra >= minimumWidth { break }
            spare = max(0,spare - (minimumWidth-width))
        }
        return ideal.map { max(minimumWidth,$0+extra) }
    }
}

struct TapAreas: Codable, Equatable {
    var leftShare = 50
    var upperShare = 50
    var edgeReach = 100
    var letterShare = 75
    // Older saved cutoffs have no toggle.
    var adaptive: Bool?
    var adaptiveKeys: Bool {
        get { adaptive ?? true }
        set { adaptive = newValue ? nil : false }
    }
}

// One quiet tick per distinct key crossed, with enough travel to avoid
// buzzing on a boundary. Never play back a backlog of coalesced samples.
struct SwipeTicks {
    private var point:Point
    private var key:Character
    private var time:TimeInterval

    init(start:Point, key:Character, time:TimeInterval) {
        point = start
        self.key = key
        self.time = time
    }

    mutating func crossed(_ next:Point, at now:TimeInterval, grid:TapGrid) -> Bool {
        guard now-time >= 0.045, next.distance(point) >= 0.72,
              (0..<10).contains(next.x), (0..<3).contains(next.y),
              case .key(let letter) = grid.resolve(next), letter.isLetter, letter != key else { return false }
        point = next
        key = letter
        time = now
        return true
    }
}

enum GridHit: Equatable {
    case key(Character), shift, delete, ignored
}

// Coordinates use key pitches. Derive each boundary from the actual padding
// in points so even extreme preferences leave the visible keycaps intact.
struct TapGrid {
    static let digits = ["1234567890","-/:;()$&@\"",".,?!'"]
    static let moreSymbols = ["[]{}#%^*+=","_\\|~<>€£¥•",".,?!'"]

    // The five punctuation keys occupy the same space as Z through M.
    // Use the same pitch for rendering, touch boundaries and previews.
    struct Row {
        let pitch, inset: Double
        init(index:Int, count:Int) {
            let span = index == 2 ? 7.0 : Double(count)
            pitch = span / Double(count)
            inset = (10-span)/2
        }
        func center(_ column:Int) -> Double { inset + (Double(column)+0.5)*pitch }
    }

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
        let layout = Row(index:row,count:count)
        let offset = layout.inset*width
        let step = layout.pitch*width
        let start = offset + Double(column)*step + columnShift
        let boundary = row == 2 ? controlBoundary : offset + Self.horizontal
        let left = column == 0 ? boundary : start
        let right = column == count-1 ? 10*width-boundary : start+step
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
        let layout = Row(index:y,count:letters.count)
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
        let index = min(letters.count-1,max(0,Int((point.x-layout.inset-shift)/layout.pitch)))
        return .key(letters[index])
    }

    // Local coordinates on the bottom-left layout key. Moving off the
    // keyboard or onto a control cancels instead of clamping to a digit.
    func slideKey(at location:CGPoint) -> Character? {
        let x = location.x - Self.outerInset
        guard location.x >= 0, x <= 10*width + Self.outerInset,
              location.y >= -3*height, location.y < 0,
              case .key(let key) = resolve(Point(x/width,3+location.y/height)) else { return nil }
        return key
    }

    // A non-default cutoff is an explicit choice. Protect the whole gap
    // so a shifted boundary can never leave a second strip on the far side.
    func allowsAdaptation(_ point:Point, for letter:Character) -> Bool {
        guard areas.adaptiveKeys, let center = Layout.centers[letter],
              abs(point.x-center.x) <= 0.5, abs(point.y-center.y) <= 0.5 else { return false }
        if areas.leftShare != 50 && abs(point.x-center.x) >= min(0.405,0.5-Self.horizontal/width) { return false }
        if areas.upperShare != 50 && abs(point.y-center.y) >= min(0.405,0.5-Self.vertical/height) { return false }
        if center.y < 2, min(point.x,10-point.x)*width < (center.y < 1 ? 0 : width/2)+Self.horizontal { return false }
        return center.y != 2.5 || (point.x >= 1.5 && point.x <= 8.5)
    }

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

// Keep the onset and a bounded list of times relative to touch-down.
// Only filtered interior samples belong here. The first and last times
// are zero and the duration. No contact history survives the next touch.
struct SwipeMotion {
    private var onset: Double?
    private(set) var times = [Double]()
    mutating func observe(start:Point, point:Point, at time:Double) {
        if times.count < 40 { times.append(time) }
        guard onset == nil else { return }
        if start.distance(point) >= 0.16 { onset = time }
    }
    func movingTime(until end:Double) -> Double { max(0,end-(onset ?? end)) }
}

// Evaluate only ambiguous short contacts at lift. This model learns the
// difference between a release slip and a deliberate sweep independently
// of word ranking. All distances are in keyboard units.
enum SwipeIntent {
    static func features(_ path:[Point], duration:Double, moving:Double) -> [Double] {
        let a = path[0], b = path[path.count-1]
        let chord = a.distance(b)
        var reach = 0.0, length = 0.0, peak = 0.0, width = 0.0
        var last = a
        for p in path.dropFirst() {
            reach = max(reach,a.distance(p))
            let step = p.distance(last)
            peak = max(peak,step)
            length += step
            width = max(width,abs((p.x-a.x)*(b.y-a.y)-(p.y-a.y)*(b.x-a.x)))
            last = p
        }
        let scale = max(0.2,reach)
        let n = path.count-1
        let tail = path[n-1].distance(b)
        return [min(0.4,duration),min(0.3,moving),min(1,moving/max(0.01,duration)),
                reach,chord,peak/scale,tail/scale,
                min(2.5,length/scale),width/max(0.25,chord),
                a.distance(path[n/3])/scale,a.distance(path[n/2])/scale,
                b.distance(path[n-n/3])/scale,b.distance(path[n/2])/scale]
    }

    static func score(_ path:[Point], duration:Double, moving:Double) -> Double {
        evaluate(features(path,duration:duration,moving:moving),bias:bias,weights:weights)
    }

    static func fastScore(_ path:[Point], duration:Double, moving:Double) -> Double {
        evaluate(fastFeatures(path,duration:duration,moving:moving),bias:fastBias,weights:fastWeights)
    }

    private static func evaluate(_ x:[Double], bias:Double, weights:[[Double]]) -> Double {
        var value = bias
        for row in weights {
            var sum = row[x.count]
            for i in x.indices { sum += x[i]*row[i] }
            value += max(0,sum)*row[x.count+1]
        }
        return value
    }

    // Project the motion onto its own start-to-end axis. A fast intentional
    // swipe typically slows as it reaches the target. A tap that slips
    // on release often reaches peak speed in the last sample.
    static func fastFeatures(_ path:[Point], duration:Double, moving:Double) -> [Double] {
        let n = path.count-1, a = path[0], b = path[n]
        let dx = b.x-a.x, dy = b.y-a.y
        let chord = max(0.35,a.distance(b))
        let scale = 1/(chord*chord)
        func progress(_ i:Int) -> Double {
            let p = path[i]
            return ((p.x-a.x)*dx+(p.y-a.y)*dy)*scale
        }
        var peak = 0.0, peakIndex = 0, travel = 0.0, width = 0.0
        for i in 1...n {
            let step = path[i].distance(path[i-1])
            if step > peak { peak = step; peakIndex = i }
            travel += step
            let p = path[i]
            width = max(width,abs(dx*(p.y-a.y)-dy*(p.x-a.x))/chord)
        }
        let tail = path[n-1].distance(b)
        let mid = n/2
        return [duration, moving, moving/duration, Double(n),
                min(4,chord),min(2,travel/chord),min(1,width),
                peak/chord,Double(peakIndex)/Double(n),tail/max(0.01,peak),tail/chord,
                progress(1),progress(mid)-Double(mid)/Double(n),
                1-progress(n-2),1-progress(n-1)]
    }

    // Reconstruct progress at fixed fractions of contact time. Distance
    // alone cannot tell when a finger moved if UIKit omitted idle events.
    static func phases(_ path:[Point], times:[Double], duration:Double) -> [Double]? {
        let n = path.count-1
        guard n >= 3, times.count == n-1, (0.04...0.27).contains(duration) else { return nil }
        let a = path[0], b = path[n], chord = a.distance(b)
        guard chord >= 0.42 else { return nil }
        let dx = (b.x-a.x)/chord, dy = (b.y-a.y)/chord
        var time = 0.0, along = 0.0, travel = 0.0, width = 0.0
        var peak = 0.0, peakTime = 0.0, last = 0.0, meanTime = 0.0
        var next = 1
        var values = [Double]()
        values.reserveCapacity(15)
        for i in 1...n {
            let t = i == n ? 1 : times[i-1]/duration
            guard t > time && t <= 1 else { return nil }
            let p = path[i]
            let x = (p.x-a.x)/chord, y = (p.y-a.y)/chord
            let progress = x*dx+y*dy
            let step = p.distance(path[i-1])/chord
            let midpoint = (t+time)*0.5
            travel += step
            width = max(width,abs(x*dy-y*dx))
            meanTime += step*midpoint
            last = step/max(0.025,t-time)
            if last > peak { peak = last; peakTime = midpoint }
            while next < 8 && Double(next)*0.125 <= t {
                let f = (Double(next)*0.125-time)/(t-time)
                values.append(along+f*(progress-along))
                next += 1
            }
            time = t
            along = progress
        }
        values += [min(2,travel),min(0.5,width),meanTime/travel,
                   min(6,peak),peakTime,last/peak,min(5,last),min(1.8,chord)]
        return values
    }

    // Compare the path with its chord in time, including stationary gaps.
    // Normalize by reach so almost-closed turns retain their geometry.
    static func trajectory(_ path:[Point], times:[Double], duration:Double, moving:Double) -> [Double]? {
        let n = path.count-1
        guard n >= 4, times.count == n-1, (0.04...0.36).contains(duration), moving > 0 else { return nil }
        let a = path[0], b = path[n]
        var reach = 0.0
        for point in path { reach = max(reach,point.distance(a)) }
        guard reach > 0.36 else { return nil }
        let chord = a.distance(b)
        let dx = b.x-a.x, dy = b.y-a.y
        var samples = [a], time = 0.0, next = 1
        samples.reserveCapacity(9)
        for i in 1...n {
            let t = i == n ? 1 : times[i-1]/duration
            guard t > time, t <= 1 else { return nil }
            let u = path[i-1], v = path[i]
            while next < 8, Double(next)/8 <= t {
                let f = (Double(next)/8-time)/(t-time)
                samples.append(Point(u.x+f*(v.x-u.x),u.y+f*(v.y-u.y)))
                next += 1
            }
            time = t
        }
        samples.append(b)
        var x = [duration, moving/duration, min(2,reach), chord/reach]
        var travel = 0.0, area = 0.0, peak = 0.0, mean = 0.0
        for i in 1...8 {
            let p = samples[i]
            let step = p.distance(samples[i-1])/reach
            let across = abs((p.x-a.x)*dy-(p.y-a.y)*dx)/(reach*reach)
            travel += step
            mean += (Double(i)-0.5)*step/8
            peak = max(peak,step)
            area += across
            if i == 2 || i == 4 || i == 6 || i == 7 {
                x += [p.distance(a)/reach,p.distance(b)/reach,step]
            } else if i == 8 { x.append(step) }
        }
        guard travel > 0 else { return nil }
        x += [travel,mean/travel,peak,area/8]
        return x
    }

    static func trajectoryScore(_ x:[Double]) -> Double {
        evaluate(x,bias:trajectoryBias,weights:trajectoryWeights)
    }

    private static let trajectoryBias = -0.15763941
    private static let trajectoryWeights: [[Double]] = [
        [0.00037724707,0.00011488594,-4.4065796e-05,-0.00010063032,0.00016927541,-0.00028552485,0.00034031538,0.00018002208,-9.9947269e-05,0.00040192884,2.8244702e-05,9.1263679e-05,-0.00027391022,-9.597346e-05,0.000244217,-0.00014242911,0.000244217,0.00011557755,1.1393707e-05,0.00012282088,-0.00037106358,-0.00015278782,-3.3820492e-05],
        [-1.3850527,-0.63973816,0.59586892,-1.1584593,-2.6205492,-1.1591999,1.9543618,0.86231698,0.54878559,0.013720971,1.7725481,-2.8012045,0.0092159778,0.82480435,-3.2003128,-0.67965998,-3.2003128,-0.39357947,1.1697338,-0.78751625,2.3025159,2.5208435,1.6113011],
        [1.0250471,1.4691748,-0.16348318,0.48733425,2.1955462,-0.35471865,-0.95898683,-0.5168586,-1.4422418,1.1877924,-2.5566492,2.1979004,-2.0742139,-1.3924437,2.3779139,0.34370823,2.3779139,-0.28866199,-0.86367193,-4.057333,-1.8700227,4.1192981,-1.815779],
        [-0.62817946,0.50118301,0.092406373,-0.15882323,-0.47159247,1.4664725,0.13672882,0.32217304,1.2413357,-0.086410408,0.24156304,-0.74970778,1.1787331,0.32777988,-1.3183395,0.325369,-1.3183395,-0.095622331,0.10472325,-0.54855721,1.593145,-2.078885,0.65087875],
        [0.00019303586,4.6490267e-05,2.5128829e-05,-1.827083e-05,7.2967847e-06,-8.2340332e-05,5.9754692e-05,4.5648004e-05,-4.6890191e-05,0.00020092168,-2.3008691e-05,-9.9202758e-06,-0.00019779477,-3.3841167e-05,-2.1199808e-06,1.8477539e-05,-2.1199808e-06,6.110187e-07,-5.4022522e-05,9.3819342e-06,-0.00017027787,8.7824553e-05,2.3796588e-05],
        [0.18544152,0.070758633,0.011619778,-0.041216978,0.027782702,-0.046529113,0.017561746,0.032260233,-0.011212372,-0.030037692,0.0033607707,-0.025041355,0.0051573008,-0.029083006,-0.0050638138,-0.13316679,-0.0050638138,-0.013452282,-0.070156736,-0.051373289,-0.038569552,0.11313206,0.0053098768],
        [1.7500469,0.8359415,-1.5883953,0.62293705,3.0519476,-2.3776323,-1.0140305,-1.6551471,-0.94872422,-5.5752894,0.15628809,1.21647,4.9887534,0.82218496,0.55293969,1.9179155,0.55293969,-0.015406985,-2.2276047,0.18751897,-3.5109187,3.2858273,-1.5953311],
        [-1.5070253,0.72641597,0.010771439,-0.12313178,-1.0984368,1.5842321,-1.1283374,0.22888593,2.3413684,-0.19080353,0.47853841,-0.6264611,2.5795383,0.6455731,-2.0020908,2.8597975,-2.0020908,-0.088330843,0.75416525,-1.0170802,2.8540714,-3.8621607,1.087005],
        [0.72504767,0.26534834,0.33857152,0.61238307,0.19452397,-0.27975526,-0.52253066,-0.32122415,-0.77424363,-1.6607578,-1.2459724,0.99303595,-3.6358274,-0.63274209,1.5913691,-0.78791069,1.5913691,-0.49695998,0.61324841,-1.7408474,0.91646008,2.2137243,-1.0335416],
        [3.3229928,1.0464318,0.99351144,-0.27956532,-0.78190657,-0.54091033,2.2487399,0.86682606,0.45212448,0.42470752,0.4043514,-1.049965,0.95106611,0.29067213,-1.4507991,0.63426569,-1.4507991,0.099924178,-0.16779996,1.1266532,1.2149648,-2.4013142,0.97065526],
        [-0.36878141,-0.85760597,0.94783465,0.48793222,-0.72976589,1.4614048,-0.9764595,-0.55779494,-0.35691804,2.2607471,-1.1364418,0.89245777,-3.7268134,-0.89341134,2.029394,-2.1976027,2.029394,-0.19685465,1.4810438,-0.79946123,-0.84186202,-0.57783996,-1.2204285],
        [-4.2098389e-05,-1.9378181e-05,1.2956362e-05,3.5112206e-06,-1.0936495e-05,2.5482331e-05,-4.2391693e-05,-2.2108528e-05,1.6658568e-05,-5.0077817e-05,-2.7786223e-06,4.0387148e-06,3.0857611e-05,2.0777167e-06,6.1672789e-06,1.6793085e-06,6.1672789e-06,3.0733841e-07,3.5893008e-05,2.3591551e-05,-4.7505894e-05,-5.115552e-05,-9.7204742e-06],
    ]

    static func phaseScore(_ x:[Double]) -> Double {
        evaluate(x,bias:phaseBias,weights:phaseWeights)
    }

    // Generated by Training/phase.py.
    private static let phaseBias = -0.58421531
    private static let phaseWeights: [[Double]] = [
        [-0.76633493,0.00013551089,0.29564452,0.37809752,-0.088281182,-1.1639313,-2.1851881,-0.68090259,-1.1920392,1.0125084,0.084674877,-2.1627639,1.6932022,0.19635949,0.541441,2.6704958,-1.3928306],
        [-7.759501e-21,-2.9036188e-21,-1.3925705e-21,-1.9155616e-21,-2.0735543e-21,-2.0091653e-21,8.0721697e-22,4.5247358e-21,9.0558271e-21,-4.1898974e-21,8.4520202e-22,-1.2014735e-21,-4.0174065e-21,-1.8700411e-22,-1.6969402e-21,1.0768657e-21,1.2212723e-21],
        [-10.644849,-0.97350604,0.17654538,0.35159189,0.24390524,-0.36455414,-1.3746717,-0.18381409,-0.62145676,1.6435957,0.1125161,-0.74779516,0.44613411,0.093967878,0.14119462,0.63107428,-0.90317789],
        [2.3929459,-3.0523245,-2.1817228,-1.4821402,-0.72643248,0.58208408,2.4741279,0.060791337,2.4310154,-1.1546691,-0.34545563,0.12083845,-0.79549032,-0.33258813,-0.012776749,1.3834795,1.4917086],
        [-0.32230883,0.55521897,0.60074494,0.490508,0.14018121,-0.73661991,-1.4162107,-0.1310566,-1.5675943,-2.7969712,0.02911844,4.1647391,0.76302141,0.096930019,-0.24726172,0.46286424,-1.2779205],
        [-3.7922315,-0.69441481,0.14289998,0.83192639,1.9284468,3.8897777,3.9313254,0.35554849,-1.0574833,2.8846718,-0.23607712,0.8901378,-0.18787539,-0.11057007,0.38022409,-8.2664256,1.8890901],
        [-1.6606402,1.1460656,0.65184695,0.70512084,0.80141234,1.2349749,1.4250649,0.31033315,1.3916893,0.042733639,0.1507224,0.35066724,-1.0245687,0.010737548,1.1903415,-4.7125531,1.0120567],
        [9.1624012,2.2905048,0.58152189,-0.17051024,-0.55424695,-0.80277246,-1.0215763,0.1926244,-2.2258739,-0.95948943,0.087929076,1.1150191,-0.71023023,-0.066623479,-1.7502371,3.5032778,-1.2249329],
    ]

    // Generated by Training/fast.py.
    private static let fastBias = -0.30662791
    private static let fastWeights: [[Double]] = [
        [-1.942538,8.2817706,0.89392302,-0.014400882,0.055866129,-2.5107764,0.76689974,0.91216828,0.44011881,-2.9134853,-1.0143555,-0.24419039,-2.8667541,-2.0974022,-1.4195943,4.1780544,1.384175],
        [-3.020944,8.4953131,1.040336,0.026581075,-0.036295602,0.95347023,-0.16807708,-0.10597239,0.47453186,-1.7628138,-0.46960432,-0.025791464,-1.1372635,-2.5684021,-1.2483291,0.21185333,1.066985],
        [11.190135,-13.96976,-2.3392692,0.14916326,0.089533426,-0.31271245,0.63243692,0.23673258,4.2038415,0.54939615,-0.30839269,0.90188694,-1.4187695,0.21882358,0.59468373,-3.7855613,-1.3436422],
        [12.61788,-7.9406571,-2.1783975,0.10507963,0.13036651,-2.2537302,1.4681634,-1.2427326,-0.082038254,1.5673385,-0.56861128,3.4084531,1.9302453,0.26562449,0.054880843,1.7051252,-1.0727934],
        [5.5741865,-12.487776,-1.7845496,0.11168376,0.23162239,-1.1922367,-0.023660054,-0.45629206,-2.0412931,1.6379268,0.056635938,-0.64029587,0.29235249,0.22888047,1.0746186,1.7860177,-1.089391],
        [4.064864,6.6961543,0.15143163,-0.053050649,-0.31481751,0.67567084,-0.28157919,-0.36802692,-0.014113829,-1.0825068,-0.38075428,-1.1997637,-1.4794639,-2.0272167,-1.2621115,1.6971947,0.91854411],
        [-11.259964,6.3647052,1.8546446,-0.36106023,-0.085005058,-0.13507576,-0.056433146,0.92502715,-0.3120416,-0.60367164,-0.5422973,-1.1327705,-0.31732204,0.78730361,-1.735255,3.5456477,1.5055691],
        [8.8948932,-12.7836,-2.1855903,0.063924936,0.10732911,1.396458,-1.0658808,0.98777202,-1.0121984,-0.1688086,0.1389291,-7.4979993,-0.79027116,0.32457815,0.93527369,-0.78415873,-0.92243422],
    ]

    // Generated by Training/activation.py.
    private static let bias = 0.25379838
    private static let weights: [[Double]] = [
        [0.27844059,2.825433,0.37270923,0.45029482,0.38709135,2.7974729,-4.0569034,-0.73851076,1.0240081,-1.2808553,-0.37928975,-0.047738943,2.8770949,-1.5341674,1.2552834],
        [7.9027237,-3.9320862,-3.8728634,0.11433563,0.25453206,-5.2437251,4.2269673,-1.036458,-0.46394616,1.2153302,-0.1147518,2.092948,-0.52095438,3.0474739,-1.5437564],
        [-10.790482,-0.92793573,4.9189042,-0.47624075,-0.68221505,-4.3556036,3.4234789,-0.65436527,-1.9099872,0.61179223,-0.1462792,1.4489377,0.48174734,0.80041291,-1.5941536],
        [-7.923663,-16.590908,-3.1116095,0.9642314,0.64841783,-0.26914889,2.6767019,0.77142053,-0.24671043,0.47479293,0.1563334,0.065308048,-0.30597165,2.2302517,-1.3924985],
        [0.78919446,10.139589,5.3447641,-2.1261136,-0.57227701,-1.1474451,1.1378909,-0.055653274,-3.6760134,0.48650677,-2.4120067,2.6683852,-1.608255,-0.26154545,-2.0022044],
        [-0.47788586,-0.32620871,-0.76018109,0.20314138,-0.30910461,-0.24710881,-2.494188,-0.59502437,1.3295275,-0.78226366,0.70187924,-3.0807573,-1.048674,4.4083669,1.1636689],
        [0.17348688,0.74427717,-0.02789862,-0.2132551,-0.058921324,0.056858402,-0.73450217,-0.014121861,2.3378226,0.49179199,0.87756354,0.72943715,0.78374936,-1.4567108,0.68860441],
        [2.6421504,3.7024473,0.3825974,1.6210463,0.29437305,-0.62378976,-3.7123207,-0.16899464,0.51070397,-0.5175608,0.94921031,-3.3848087,-0.26158378,-0.25045721,1.3118206],
    ]
}

enum SwipeSensitivity: String, Codable, CaseIterable {
    case off, low, balanced, high

    // Use key widths and rows instead of pixels. Short adjacent-key words
    // need a continuous, deliberate drag, not just a displaced lift sample.
    func accepts(_ path:[Point], duration:Double, midWord:Bool, rollover:Bool = false,
                 movingFor:Double? = nil, times:[Double] = []) -> Bool {
        guard self != .off, let start = path.first, let end = path.last else { return false }
        if self == .high {
            if rollover && duration < 0.15 { return path.contains { start.distance($0) >= 1.8 } }
            return path.contains { start.distance($0) > 0.76 }
        }
        guard path.count >= 4 else { return false }
        let low = self == .low
        // Limit the trajectory model to short, timestamped single-finger
        // contacts. Late straight slips and sustained turns have opposite
        // evidence. Leave all other decisions to the existing classifiers.
        if !low, !midWord, !rollover, let movingFor, !times.isEmpty,
           ((duration < 0.095 && movingFor < 0.5*duration) ||
            (duration >= 0.13 && movingFor >= 0.55*duration && start.distance(end) < 0.82)),
           let x = SwipeIntent.trajectory(path,times:times,duration:duration,moving:movingFor) {
            let reach = x[2], travel = x[17], meanTime = x[18], area = x[20]
            if duration < 0.095, travel < 1.35, meanTime > 0.61,
               SwipeIntent.trajectoryScore(x) < -2.5 { return false }
            if duration >= 0.13, reach >= 0.44,
               travel > 1.45, area > 0.04, SwipeIntent.trajectoryScore(x) > 2 { return true }
        }
        if !low, !midWord, !rollover, !times.isEmpty, let movingFor,
           let decision = Self.timedIntent(path,times:times,duration:duration,moving:movingFor) {
            return decision
        }
        if !low, !midWord, !rollover, let movingFor,
           (0.040...0.115).contains(duration),
           let decision = Self.fastIntent(path,start,end,duration,movingFor) {
            return decision
        }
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
        if !low, !midWord, !rollover, let movingFor,
           let decision = Self.compactIntent(path,start,end,duration,movingFor) {
            return decision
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

    // Strong evidence can override the usual minimum duration. Leave
    // ambiguous motions to the ordinary distance and clipping checks.
    private static func fastIntent(_ path:[Point],_ a:Point,_ b:Point,
                                   _ duration:Double,_ moving:Double) -> Bool? {
        let distance = a.distance(b)
        guard distance >= 0.76, moving > 0 else { return nil }
        let jump = b.distance(path[path.count-2])/distance
        let intent = SwipeIntent.fastScore(path,duration:duration,moving:moving)
        if intent < -2 {
            // Keep a normal sweep that happened to end at peak speed.
            // A late start or most of the path packed into the final
            // samples is stronger evidence of a slipping tap.
            let halfway = (path.count-1)/2
            let fraction = Double(halfway)/Double(path.count-1)
            let lag = fraction-a.distance(path[halfway])/distance
            if moving < 0.33*duration || lag > 0.34 || jump > 0.40 { return false }
        }
        guard moving >= 0.020, intent > 2.0, jump < (distance < 1.8 ? 0.18 : 0.32),
              distance >= 1.18 || adjacentSweep(a,b) else { return nil }
        return true
    }

    // A late slip can have the same endpoints and onset as a real
    // swipe but is often still accelerating at lift. Protect curves
    // and deliberate pauses. Leave borderline contacts to the usual
    // distance, early movement and compact turn checks.
    private static func timedIntent(_ path:[Point], times:[Double], duration:Double, moving:Double) -> Bool? {
        guard let x = SwipeIntent.phases(path,times:times,duration:duration) else { return nil }
        let travel = x[7], width = x[8], finalSpeed = x[12], distance = x[14]
        if moving > 0, moving < 0.055, travel < 1.3, width < 0.19, finalSpeed > 0.78 {
            // A long gap before the first sample can hide a deliberate start.
            let span = path[0].distance(path[path.count-1])
            let lateStart = span < 3 &&
                (duration <= 0.115 || distance < 1.8 || times[0] <= duration*0.375) &&
                abs(x[2])*max(1,span) < 0.04 && abs(x[3]) < 0.25
            // A slip can cross several keys before lift. For wide, fast
            // drags require the distance-weighted mean time to fall in
            // the last quarter before trusting the classifier.
            let lateTravel = duration <= 0.115 && span >= 1.8 && x[9] > 0.75
            if (lateStart || lateTravel) && SwipeIntent.phaseScore(x) < -1.5 { return false }
        }
        guard moving >= 0.018, distance >= 0.46, distance < 1.8, x[3] > 0.28, finalSpeed < 0.67,
              width < 0.26, travel < 1.7,
              distance >= 1.18 || adjacentSweep(path[0],path[path.count-1]),
              SwipeIntent.phaseScore(x) > 1.5 else { return nil }
        return true
    }

    // Defer to the normal distance and turn checks on unambiguous drags.
    private static func compactIntent(_ path:[Point],_ a:Point,_ b:Point,
                                      _ duration:Double,_ moving:Double) -> Bool? {
        let distance = a.distance(b)
        let late = moving < 0.065 && moving < 0.55*duration
        let partial = duration >= 0.095 && path.count >= 6 && moving >= 0.05 && distance < 1.2
        guard duration <= 0.32, moving >= 0.025, late || partial,
              distance < 1.8, !path.contains(where:{ a.distance($0) >= 1.8 }),
              path.contains(where:{ a.distance($0) > 0.4 }) else { return nil }
        // UIKit can omit stationary samples during a long hold and then
        // send just a few evenly spaced points as the finger comes away.
        if late, duration-moving >= 0.12, !path.contains(where:{ a.distance($0) >= 1.18 }) {
            return false
        }
        let intent = SwipeIntent.score(path,duration:duration,moving:moving)
        let jump = b.distance(path[path.count-2])
        if intent < -1.7 && (late || distance < 0.8),
           !path.contains(where:{ a.distance($0) > distance+0.16 }) {
            // The thumb can coast past a neighboring key it has already
            // reached. Compare travel along the key pair, including diagonals.
            if passedNeighbor(a,b,path[path.count-2]) { return nil }
            guard adjacentSweep(a,b) else { return false }
            if distance < 0.8 && !aimed(a,b) { return false }
            if late {
                // Slipping taps do most of their travel in the second
                // half and are often still accelerating at lift.
                let n = path.count-1, mid = n/2
                let progress = a.distance(path[mid])*Double(n)/Double(mid)
                if progress < 0.9*distance && jump*Double(n) > distance &&
                   !zip(path,path.dropFirst()).contains(where:{ $0.distance($1) > 1.3*jump }) {
                    return false
                }
            }
        }
        guard partial else { return nil }
        // An early lift is convincing when both contacts line up with
        // the same pair and the approach slowed before the final sample.
        if (0.46..<0.82).contains(distance), adjacentSweep(a,b) {
            if intent > 1.6 { return true }
            if intent > -1.7, aimed(a,b), jump < 0.13*distance { return true }
        }
        if intent > 1.6, duration >= 0.15, path.count >= 8,
           path.contains(where:{ a.distance($0) >= 0.60 }),
           hasTurn(path,a,b,distance) { return true }
        return nil
    }

    private static func passedNeighbor(_ a:Point,_ b:Point,_ prior:Point) -> Bool {
        for (start,end) in neighbors where a.distance(start) < 0.6 && b.distance(end) < 0.65 {
            let dx = end.x-start.x, dy = end.y-start.y
            let span = dx*dx + dy*dy
            if (b.x-a.x)*dx+(b.y-a.y)*dy > 1.2*span &&
               (prior.x-a.x)*dx+(prior.y-a.y)*dy > 0.94*span { return true }
        }
        return false
    }

    private static func aimed(_ a:Point,_ b:Point) -> Bool {
        neighbors.contains { a.distance($0.0) < 0.39 && b.distance($0.1) < 0.39 }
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
