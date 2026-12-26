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
    let value:String
    var requiresLetters:Bool { !Self.isNumeric(value) }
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
            guard Self.isNumeric(canonical) else { return nil }
        } else {
            canonical = raw
        }
        guard Self.accepts(canonical) else { return nil }
        id = UUID()
        value = canonical
        issued = now
    }

    private static func isNumeric(_ raw:String) -> Bool {
        raw.utf8.allSatisfy { (48...57).contains($0) }
    }
    private static func accepts(_ raw:String) -> Bool {
        guard (4...8).contains(raw.utf8.count) else { return false }
        if isNumeric(raw) { return true }
        // A mixed code must be one contiguous ASCII token. Don't fold
        // case, combine groups, or accept a word consisting only of letters.
        return raw.utf8.count >= 6 && raw.utf8.contains { (48...57).contains($0) } &&
            raw.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
    }
    func valid(at now:Date) -> Bool {
        (0..<Self.lifetime).contains(now.timeIntervalSince(issued)) && Self.accepts(value)
    }
    // Views and their sleeping expiry tasks need only a masked preview.
    // Copy the suffix into its own String so it doesn't retain the source.
    struct Preview:Identifiable,Equatable,Sendable {
        let id:UUID
        let ending:String
        let requiresLetters:Bool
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
        Preview(id:id,ending:String(value.suffix(2)),requiresLetters:requiresLetters,
                interval:issued...issued.addingTimeInterval(Self.lifetime))
    }
    var masked:String { preview.masked }
}

// Share, Paste and the review action can supply one short labeled selection.
// The original Offer Verification Code shortcut still takes a bare token.
struct SharedCodeSelection:Sendable {
    let code:VerificationCode
    let fromLine:Bool

    // A message automation can supply arbitrary text. A standalone number
    // (such as a delivery ID) is never sufficient evidence on this path.
    static func labeledCode(in excerpt:String) -> VerificationCode? {
        guard let selection = Self(text:excerpt), selection.fromLine else { return nil }
        return selection.code
    }

    #if DUCKING_CODE_ACTION || DUCKING_TEST_FIXTURES
    init?(_ data:Data) {
        // ShareLink can vend plain text as a securely archived NSString.
        guard data.count <= 1024 else { return nil }
        let text:String
        if data.starts(with:"bplist00".utf8) {
            guard let value = try? NSKeyedUnarchiver.unarchivedObject(ofClass:NSString.self,from:data) else { return nil }
            text = value as String
        } else {
            guard let value = String(data:data,encoding:.utf8) else { return nil }
            text = value
        }
        self.init(text:text)
    }
    #endif

    init?(text:String) {
        if let direct = VerificationCode(text) {
            code = direct
            fromLine = false
            return
        }
        guard text.utf8.count <= 240 else { return nil }
        // Mail and Messages can supply typographic spaces and punctuation.
        // Never remove separators, join digits across lines or fold case.
        let line = text.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:"\u{00a0}",with:" ")
            .replacingOccurrences(of:"\u{202f}",with:" ")
            .replacingOccurrences(of:"\u{2009}",with:" ")
            .replacingOccurrences(of:"\u{2011}",with:"-")
            .replacingOccurrences(of:"’",with:"'")
        // Restrict case-insensitive matching to ASCII after the known typography
        // substitutions. Each alternative captures just its own code.
        guard line.utf8.allSatisfy({ $0 < 128 }),
              let match = Self.labeled.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)),
              let capture = (1..<match.numberOfRanges).lazy.map({ match.range(at:$0) })
                  .first(where:{ $0.location != NSNotFound }),
              let range = Range(capture,in:line),
              let parsed = VerificationCode(String(line[range])) else { return nil }
        code = parsed
        fromLine = true
    }

    // Match the complete selection in a known word order. An explicit sign-in
    // label is required. Links, extra codes, prose and domain-bound SMS
    // payloads don't fit. Keep original case and zeros in the capture.
    private static let labeled:NSRegularExpression = {
        let label = #"(?:(?:verification|security|sign[ -]?in|log[ -]?in|authentication|one[ -]time) (?:code|passcode)|one[ -]time password|otp)"#
        // A service can precede the label or follow "for". Never mistake
        // a payment card's security or verification digits for a login.
        let name = #"[A-Za-z][A-Za-z'-]{0,29}"#
        let sender = "(?:" + name + " ){0,3}"
        let serviceName = name + "(?: " + name + "){0,2}"
        let service = "(?: for " + serviceName + ")?"
        let heading = sender + label + service
        // Sender and service names are free-form. Check the whole excerpt,
        // including the line after a wrapped code, for conflicting labels.
        let conflict = #"(?![\s\S]*\b(?:(?:credit|debit|gift)?cards?|cvv2?|cvc2?|previous|expired|invalid|revoked|cancelled|canceled)\b)"#
        let oldLabel = #"(?![\s\S]*\bold "# + label + #"\b)"#
        // A card issuer can also send an explicit sign-in code.
        let cardSecurity = #"(?!(?=[\s\S]*\b(?:master ?card|visa|amex|american express)\b)[\s\S]*\b(?:security|verification) code\b)"#
        let token = #"([0-9]{3}[ -][0-9]{3}|[A-Za-z0-9]{4,8})"#
        // Permit one blank line before a standalone code or known notice.
        // Never join lines inside a token, service name or warning.
        let wrapped = #"[ \t]*(?:\r?\n[ \t]*){1,2}"#
        let forward = heading + #"(?: is:? +|: *|(?: is)?:?"# + wrapped + ")" + token
        let reverse = token + " is " + heading
        let purpose = "(?:(?:sign|log) in(?: to " + serviceName + ")?|verify your (?:email(?: address)?|phone number|identity))"
        let instruction = "(?:use|enter) " + token + " (?:as your " + label + service + "|to " + purpose + ")"
        let prompt = "(?:use|enter) (?:the following|this) code to " + purpose +
            "(?:: *|:?" + wrapped + ")" + token
        // At most one of each fixed notice, in either order. Never admit
        // arbitrary text or a second candidate after the captured token.
        let separator = #"(?:[.!] +|[.!]?"# + wrapped + ")"
        let expiry = separator + #"(?:(?:it |this code )?expires in|(?:(?:it|this code) is )?valid for) [1-9][0-9]? minutes?"#
        let secrecy = #"(?:do not|don't|never) share (?:it|this code|this otp)(?: with anyone)?"#
        let unsolicited = #"if you (?:did not|didn't) request (?:this|this code),? (?:you can )?(?:safely )?ignore this (?:email|message)"#
        let warning = separator + "(?:" + secrecy + "|" + unsolicited + ")"
        let notice = "(?:" + expiry + "(?:" + warning + ")?|" + warning + "(?:" + expiry + ")?)?[.!]?"
        let body = "(?:" + forward + "|" + reverse + "|" + instruction + "|" + prompt + ")"
        return try! NSRegularExpression(pattern:#"\A"# + conflict + oldLabel + cardSecurity + body + notice + #"\z"#,
                                        options:.caseInsensitive)
    }()
}

// A Shortcuts automation supplies the selected message text, not an inbox.
// Keep this separate from the stricter, user-selected Share and Paste paths.
enum IncomingVerification {
    static func code(in text:String) -> VerificationCode? {
        guard text.utf8.count <= 4096 else { return nil }
        let message = text.replacingOccurrences(of:"\r\n",with:"\n")
        guard message.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              conflict.firstMatch(in:message,range:NSRange(message.startIndex...,in:message)) == nil else { return nil }
        let lines = message.components(separatedBy:"\n")
        guard lines.count <= 64 else { return nil }
        if let code = labeledCode(in:lines[...]) { return code }

        // Some mail previews repeat the code in the subject and the body.
        // Both must independently qualify. Compare canonical tokens, never
        // numeric values or suffixes. Don't recursively split a thread.
        if lines.count > 1, let subject = SharedCodeSelection.labeledCode(in:lines[0]),
           let body = labeledCode(in:lines.dropFirst()), subject.value == body.value { return body }

        // A service name followed by "code" is ambiguous across senders.
        // Require a second sentence about sign-in or secrecy and match the
        // entire short message, never a substring or a bare number.
        guard message.utf8.count <= 240,
              let match = serviceCode.firstMatch(in:message,range:NSRange(message.startIndex...,in:message)),
              let capture = [1,2].lazy.map({ match.range(at:$0) }).first(where:{ $0.location != NSNotFound }),
              let range = Range(capture,in:message) else { return nil }
        return VerificationCode(String(message[range]))
    }

    private static func labeledCode(in lines:ArraySlice<String>) -> VerificationCode? {
        func hasDigit(_ line:String) -> Bool { line.utf8.contains { (48...57).contains($0) } }
        guard let first = lines.firstIndex(where:hasDigit),
              let last = lines.lastIndex(where:hasDigit) else { return nil }

        // Every digit in this part must belong to one recognized selection,
        // including any expiry notice. Allow a heading and one blank line.
        for start in stride(from:first,through:max(lines.startIndex,first-2),by:-1) {
            let excerpt = lines[start...last].joined(separator:"\n")
            guard excerpt.utf8.count <= 240 else { break }
            let normalized = mailExpiry.stringByReplacingMatches(in:excerpt,
                range:NSRange(excerpt.startIndex...,in:excerpt),withTemplate:"$1Valid for ")
            if let code = SharedCodeSelection.labeledCode(in:normalized) { return code }
        }
        return nil
    }

    // Only rewrite the introductory words of an expiry sentence. Keep all
    // digits and let the existing grammar validate the duration and suffix.
    private static let mailExpiry = try! NSRegularExpression(
        pattern:#"([.!] +|\n[ \t]*)(?:it|this code) (?:will expire in|is valid for the next) (?=[0-9])"#,
        options:.caseInsensitive)

    private static let serviceCode:NSRegularExpression = {
        let service = #"(?:[a-z][a-z'-]{0,29} ){0,2}code"#
        let token = #"([0-9]{3}[ \u00a0\u2009\u202f\u2011-]?[0-9]{3})"#
        let forward = "(?:your )?" + service + #"(?: is:? +|: *)"# + token
        let reverse = token + " is your " + service
        let warning = #"(?:do not|don['’]t|never) share (?:it|this code)(?: with anyone)?"#
        let signIn = #"(?:use|enter) (?:it|this code) to (?:sign|log) in"#
        let separator = #"(?:[.!] +|[.!]?[ \t]*\n[ \t]*)"#
        let body = "(?:" + forward + "|" + reverse + ")" + separator + "(?:" + warning + "|" + signIn + ")"
        return try! NSRegularExpression(pattern:#"\A\s*(?!.*\b(?:old|visa|amex|american express)\b)"# + body + #"[.!]?\s*\z"#,
                                        options:.caseInsensitive)
    }()

    // Limit digits to ASCII, including in the surrounding prose. Refuse
    // hidden direction changes, quote markers, URLs and domain-bound SMS.
    private static let allowed = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 \n\t.,:;'!?-()&" +
        "’–—\u{00a0}\u{202f}\u{2009}\u{2011}")
    private static let conflict:NSRegularExpression = {
        let address = #"[a-z0-9-]\.[a-z0-9-]|\b(?:mailto|tel|sms|https?):"#
        let thread = #"\b(?:re|fw|fwd|wrote)[ \t]*:|\b(?:forwarded|original message)\b"#
        let payment = #"\b(?:(?:credit|debit|gift|master)?cards?|cvv2?|cvc2?|payment|purchase|transaction)\b"#
        let commerce = #"\b(?:promo(?:tion(?:al)?)?|discount|coupon|voucher|redeem|referral|tracking|shipment|delivery|pickup|parcel|postal|zip|order|gift|reward|prize)\b"#
        let stale = #"\b(?:previous|expired|invalid|revoked|cancelled|canceled|obsolete|no longer valid|not valid|old\s+(?:verification|security|otp|code|passcode|authentication|(?:sign|log)[\s\u2011-]?in|one[\s\u2011-]?time))\b"#
        return try! NSRegularExpression(pattern:[address,thread,payment,commerce,stale].joined(separator:"|"),
                                        options:.caseInsensitive)
    }()
}

#if os(iOS)
import Security
import notify
import SwiftUI

// SwiftUI's timer expands to the proposed width and has no useful ideal
// width of its own. Measure one minute in the caller's Dynamic Type font.
struct CodeCountdown:View {
    let interval:ClosedRange<Date>
    var body:some View {
        Text(verbatim:"0:00").hidden().accessibilityHidden(true)
            .padding(.horizontal,2)
            .overlay {
                Text(timerInterval:interval,countsDown:true,showsHours:false)
                    .multilineTextAlignment(.trailing).minimumScaleFactor(0.85)
                    .accessibilityIdentifier("ducking.codeTime")
            }
            .lineLimit(1).monospacedDigit().fixedSize()
    }
}

extension VerificationCode.Preview {
    var insertionHint:LocalizedStringResource {
        requiresLetters
            ? "Return to the app and tap the empty code field. If it accepts letters, tap the matching code above Ducking."
            : "Return to the app that requested the code. Tap the empty code field, then tap the matching code above Ducking."
    }
}

#if !DUCKING_CODE_ACTION
// The app's practice fields use this semantic type instead of oneTimeCode.
// A new UUID isolates each lesson. Notifications carry no text.
struct PracticeField:Equatable {
    static let example = VerificationCode("031 459")!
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

    // User-requested animation only. The keyboard plays the swipe lesson
    // and the companion app plays the fixed six-box example.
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
        case invalid, unavailable, changed
        var errorDescription:String? {
            switch self {
            case .invalid: "Select 4–8 digits or 6–8 letters and digits together. Keep any leading zeros."
            case .unavailable: "Unlock your iPhone and try again."
            case .changed: "The pending code changed. Check the current offer and try again."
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

    // One account enforces a single pending offer across the Share Sheet
    // and Shortcuts. The random token changes with the value in the same
    // update, so an old tap or expiry can only discard its own offer.
    private static let query:[String:Any] = {
        var q:[String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrAccessGroup as String:"group.com.yajasmalhotra.ducking",
            kSecAttrService as String:"com.yajasmalhotra.ducking.shortcut-code"
        ]
        // Retire only the previous version's ephemeral UUID accounts.
        SecItemDelete(q as CFDictionary)
        q[kSecAttrService as String] = "com.yajasmalhotra.ducking.verification-code"
        q[kSecAttrAccount as String] = "pending"
        return q
    }()
    @discardableResult static func discard(_ id:UUID) -> Bool {
        var q = query
        q[kSecAttrGeneric as String] = Data(id.uuidString.utf8)
        guard SecItemDelete(q as CFDictionary) == errSecSuccess else { return false }
        notify_post(changed)
        return true
    }
    enum Destination {
        case latest
        case reviewed(UUID?)
    }
    @discardableResult static func offer(_ input:String, destination:Destination = .latest) throws -> UUID {
        guard let code = VerificationCode(input) else { throw Failure.invalid }
        let attributes:[String:Any] = [
            kSecAttrGeneric as String:Data(code.id.uuidString.utf8),
            kSecValueData as String:try JSONEncoder().encode(code)
        ]
        var item = query.merging(attributes) { _,new in new }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        // Another Share or Shortcut can arrive while a confirmation is
        // open. Match the reviewed slot in the write itself, even when
        // the new code has the same masked ending.
        if case .reviewed(let previous) = destination {
            let status:OSStatus
            if let previous {
                var match = query
                match[kSecAttrGeneric as String] = Data(previous.uuidString.utf8)
                status = SecItemUpdate(match as CFDictionary,attributes as CFDictionary)
            } else {
                status = SecItemAdd(item as CFDictionary,nil)
            }
            if status == errSecItemNotFound || status == errSecDuplicateItem { throw Failure.changed }
            guard status == errSecSuccess else { throw Failure.unavailable }
            notify_post(changed)
            return code.id
        }
        for _ in 0..<3 {
            var status = SecItemAdd(item as CFDictionary,nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
                if status == errSecItemNotFound { continue } // Redeemed during replacement.
            }
            guard status == errSecSuccess else { throw Failure.unavailable }
            notify_post(changed)
            return code.id
        }
        throw Failure.unavailable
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
    // Only the live, compatible keyboard bar displays the complete value.
    // Guide, Share Sheet and expiry tasks keep the shorter preview.
    static func keyboardOffer() -> VerificationCode? { current() }
    static func discardIfMatching(_ id:UUID, value:String) {
        // Paste is independent of the offer. An equal suffix is insufficient.
        guard let code = current(), code.id == id, code.value == value else { return }
        discard(id)
    }
    static func redeem(_ id:UUID,allowLetters:Bool) -> String? {
        guard let code = current(), code.id == id, allowLetters || !code.requiresLetters,
              discard(id), code.valid(at:Date()) else { return nil }
        return code.value
    }
}
#endif
