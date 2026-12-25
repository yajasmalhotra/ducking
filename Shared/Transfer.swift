import Foundation

#if !DUCKING_CODE_ACTION
struct Transfer: Codable {
    let id: UUID
    let text: String
    let created: Date
    static let lifetime: TimeInterval = 120
    static var location: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:"group.com.yajasmalhotra.ducking")?
            .appendingPathComponent("dictation.json")
        #else
        nil
        #endif
    }
    static func read(from file: URL? = location, now: Date = Date()) -> Self? {
        guard let file, let data = try? Data(contentsOf:file),
              let item = try? JSONDecoder().decode(Self.self,from:data),
              (0..<lifetime).contains(now.timeIntervalSince(item.created)) else { return nil }
        return item
    }
    func save(to file: URL? = location) throws {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        var fileURL = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try JSONEncoder().encode(self).write(to:file,options:Preferences.fileOptions)
        try? fileURL.setResourceValues(values)
    }
    static func clear() {
        if let file = location { try? FileManager.default.removeItem(at:file) }
    }
}
#endif

// Paste, the Share Sheet and Shortcuts supply a single value selected by the user. Do not parse
// messages, links, or domain-bound SMS payloads. Preserve leading zeroes.
struct VerificationCode:Codable, Equatable, Sendable {
    let id:UUID
    let digits:String
    let issued:Date
    static let lifetime:TimeInterval = 60

    init?(_ input:String,now:Date = Date()) {
        guard input.utf8.count <= 32 else { return nil }
        let raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        // Some senders format a six-digit code in two groups. Only accept
        // one separator at the midpoint. Never concatenate two complete
        // codes, strip arbitrary punctuation or scan surrounding text.
        let canonical:String
        if raw.count == 7, " -\u{00A0}\u{2009}\u{202F}\u{2011}".contains(raw[raw.index(raw.startIndex,offsetBy:3)]) {
            canonical = String(raw.prefix(3) + raw.suffix(3))
        } else {
            canonical = raw
        }
        guard Self.accepts(canonical) else { return nil }
        id = UUID()
        digits = canonical
        issued = now
    }

    // SwiftUI ShareLink can vend public.plain-text as an archived NSString.
    // Limit the envelope and permitted root class before decoding. Both
    // paths apply the same strict validation as Paste and Shortcuts.
    static func sharedText(_ data:Data) -> VerificationCode? {
        if data.count <= 32, let input = String(data:data,encoding:.utf8) {
            return VerificationCode(input)
        }
        guard data.count <= 1024, data.starts(with:"bplist00".utf8),
              let text = try? NSKeyedUnarchiver.unarchivedObject(ofClass:NSString.self,from:data)
        else { return nil }
        return VerificationCode(text as String)
    }

    private static func accepts(_ raw:String) -> Bool {
        (4...8).contains(raw.utf8.count) && raw.utf8.allSatisfy { (48...57).contains($0) }
    }
    func valid(at now:Date) -> Bool {
        (0..<Self.lifetime).contains(now.timeIntervalSince(issued)) && Self.accepts(digits)
    }
    // Views and their sleeping expiry tasks need only a masked preview.
    // Copy the suffix into its own String so it doesn't retain the source.
    struct Preview:Identifiable,Equatable,Sendable {
        let id:UUID
        let ending:String
        let interval:ClosedRange<Date>
        var masked:String { "••" + ending }

        func waitForExpiry() async {
            while !Task.isCancelled {
                let now = Date()
                guard interval.contains(now), now < interval.upperBound else { return }
                do { try await Task.sleep(for:.seconds(interval.upperBound.timeIntervalSince(now)),tolerance:.zero) }
                catch { return }
            }
        }
    }
    var preview:Preview {
        Preview(id:id,ending:String(digits.suffix(2)),interval:issued...issued.addingTimeInterval(Self.lifetime))
    }
    var masked:String { preview.masked }
}

#if os(iOS)
import Security
import notify

#if !DUCKING_CODE_ACTION
// Only the containing app's guided Practice field supplies this semantic
// type. A new UUID isolates each lesson. The notifications carry no
// payload and are never triggered by a key press or a draft change.
struct PracticeField:Equatable {
    private static let prefix = "com.yajasmalhotra.ducking.practice."
    let identifier:String

    init() { identifier = Self.prefix + UUID().uuidString }
    init?(_ raw:String?) {
        guard let raw, raw.hasPrefix(Self.prefix),
              raw.utf8.count == Self.prefix.utf8.count + 36,
              let id = UUID(uuidString:String(raw.dropFirst(Self.prefix.count))) else { return nil }
        identifier = Self.prefix + id.uuidString
    }

    private func name(_ visible:Bool) -> String {
        identifier + (visible ? ".shown" : ".hidden")
    }
    func report(visible:Bool) { notify_post(name(visible)) }

    // A user-requested animation, never a text insertion. The extension
    // listens only while this specific Practice field has focus.
    func replay() { notify_post(identifier + ".replay") }

    final class Observation {
        private var tokens = [Int32]()
        init(replay field:PracticeField,action:@escaping @MainActor () -> Void) {
            var token:Int32 = 0
            let status = notify_register_dispatch(field.identifier + ".replay",&token,.main) { _ in
                MainActor.assumeIsolated { action() }
            }
            if status == NOTIFY_STATUS_OK { tokens.append(token) }
        }
        init(_ field:PracticeField,onChange:@escaping @MainActor (Bool) -> Void) {
            for visible in [true,false] {
                var token:Int32 = 0
                let status = notify_register_dispatch(field.name(visible),&token,.main) { _ in
                    MainActor.assumeIsolated { onChange(visible) }
                }
                if status == NOTIFY_STATUS_OK { tokens.append(token) }
            }
        }
        deinit {
            for token in tokens { notify_cancel(token) }
        }
    }
}
#endif

enum CodeHandoff {
    enum Failure:LocalizedError {
        case invalid, unavailable
        var errorDescription:String? {
            switch self {
            case .invalid: "Select just one 4–8 digit code. Keep any leading zeros."
            case .unavailable: "Unlock your iPhone and try again."
            }
        }
    }
    // Cross-process invalidation only. A notification neither carries the
    // value nor authorizes an insertion. Re-read the protected item on wake.
    private static let changed = "com.yajasmalhotra.ducking.handoff.changed"
    static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy:.bufferingNewest(1)) { continuation in
            var token:Int32 = 0
            let status = notify_register_dispatch(changed,&token,.main) { _ in continuation.yield(()) }
            if status == NOTIFY_STATUS_OK {
                continuation.onTermination = { [token] _ in _ = notify_cancel(token) }
            } else { continuation.finish() }
        }
    }

    // A new account ID for every offer lets a late tap delete only the
    // specific item that was displayed. A second reader cannot redeem it.
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrAccessGroup as String:"group.com.yajasmalhotra.ducking",
         kSecAttrService as String:"com.yajasmalhotra.ducking.shortcut-code"]
    }
    @discardableResult static func discard(_ id:UUID) -> Bool {
        var q = query
        q[kSecAttrAccount as String] = id.uuidString
        guard SecItemDelete(q as CFDictionary) == errSecSuccess else { return false }
        notify_post(changed)
        return true
    }
    static func offer(_ input:String) throws {
        guard let code = VerificationCode(input) else { throw Failure.invalid }
        var item = query
        item[kSecAttrAccount as String] = code.id.uuidString
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = try JSONEncoder().encode(code)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound,
              SecItemAdd(item as CFDictionary,nil) == errSecSuccess else { throw Failure.unavailable }
        notify_post(changed)
    }
    private static func current() -> VerificationCode? {
        var q = query
        q[kSecReturnData as String] = true
        // Password items support returning data for a single match only.
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess,
              let data = result as? Data,
              let code = try? JSONDecoder().decode(VerificationCode.self,from:data) else { return nil }
        guard code.valid(at:Date()) else { discard(code.id); return nil }
        return code
    }
    static func preview() -> VerificationCode.Preview? { current()?.preview }
    static func discardIfMatching(_ id:UUID, digits:String) {
        // Paste is independent of the offer. An equal suffix is insufficient.
        guard let code = current(), code.id == id, code.digits == digits else { return }
        discard(id)
    }
    static func redeem(_ id:UUID) -> String? {
        guard let code = current(), code.id == id, discard(id), code.valid(at:Date()) else { return nil }
        return code.digits
    }
}
#endif
