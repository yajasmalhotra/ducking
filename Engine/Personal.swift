import Foundation

struct Preferences: Codable {
    var words: [String] = []
    var haptics = true
    var previews = true
    var doubleSpace = true
    var calibration: TouchProfile?
    var calibrationID: UUID?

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

    func save(to location:URL? = url) throws {
        let data = try JSONEncoder().encode(self)
        #if os(macOS)
        if location == nil {
            UserDefaults.standard.set(data,forKey:"ducking.settings")
            return
        }
        #endif
        guard var location else { throw CocoaError(.fileNoSuchFile) }
        try data.write(to:location,options:[.atomic,.completeFileProtection])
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
    case normal, email, url, number, decimal
    var numeric: Bool { self == .number || self == .decimal }
    var literal: Bool { self != .normal }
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
