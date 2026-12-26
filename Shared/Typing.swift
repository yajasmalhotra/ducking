import Foundation
import Combine
#if os(iOS)
import UIKit
#endif

// Some forms mark every single-character box as a fresh OTP field.
// Recognize the immediate focus hop after a manual key without storing
// the key, reading a text context or attempting to fill the other boxes.
struct CodeBoxSequence {
    private enum Phase { case initial, awaitingUpdate, sameDocument, newField }
    private var first:UUID?
    private var phase:Phase = .initial
    private var deadline:TimeInterval?
    var isContinuation:Bool { phase != .initial }

    mutating func typedOne(in document:UUID, now:TimeInterval) {
        deadline = now + 0.35
        // Close the offer immediately. WebKit can switch elements
        // without sending a second update for the new empty box.
        if phase == .initial {
            first = document
            phase = .awaitingUpdate
        }
    }

    mutating func deleting() {
        deadline = nil
        if phase != .newField { self = .init() }
    }

    // A website may briefly report the first digit before script
    // advances to an empty box in the same document.
    mutating func updated(hasText:Bool, now:TimeInterval) {
        guard phase != .newField else { return }
        if hasText {
            phase = .initial
            if let deadline, now > deadline { self = .init() }
        } else if let deadline, now <= deadline {
            phase = .sameDocument
        } else if phase == .awaitingUpdate {
            // No automatic hop observed. A late Clear must restore the offer.
            self = .init()
        }
    }

    // Called once per change of document, not on selection notifications.
    mutating func entered(_ document:UUID, hasText:Bool = false, now:TimeInterval) {
        // A box can get a new identifier when the user taps back into it.
        // After an observed hop, a filled box is still part of the edit.
        if phase == .newField && hasText && first != document {
            deadline = nil
            return
        }
        guard let deadline, now <= deadline, first != document else {
            self = .init()
            return
        }
        phase = .newField
        self.deadline = nil
    }
}

// UIKit supplies both spellings and substitutions, without origin labels.
// Keep these out of the swipe dictionary, frequency index and shared defaults.
struct SystemVocabulary: Sendable {
    private var spellings = Set<String>()
    private var outputs = [String:String]()
    private var names = [(key:String, display:String)]()

    private static func folded(_ spelling:String) -> String {
        spelling.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US"))
            .replacingOccurrences(of:"’",with:"'")
    }

    init(_ entries: [(String,String)] = []) {
        var ambiguous = Set<String>()
        for (input, output) in entries {
            guard !output.isEmpty, output.utf8.count <= 1024 else { continue }
            let key = input.isEmpty ? output : input
            if input.isEmpty || input.lowercased() == output.lowercased() {
                let spelling = output.lowercased()
                if spellings.insert(spelling).inserted, AppleEntry.validSpelling(output),
                   output.count > 3 {
                    names.append((Self.folded(output),output))
                }
            }
            guard key.utf8.count <= 64, !key.contains(where: \.isWhitespace) else { continue }
            guard key != output, !output.contains(where: \.isNewline) else { continue }
            if let other = outputs[key], other != output { ambiguous.insert(key) }
            outputs[key] = output
        }
        for key in ambiguous { outputs.removeValue(forKey:key) }
        names.sort { $0.key < $1.key }
    }

    // Only expose a spelling once the typed prefix distinguishes it.
    // Two adjacent entries suffice to detect ambiguity in a sorted range.
    func completion(_ prefix:String) -> String? {
        guard !names.isEmpty, prefix.count >= 3 else { return nil }
        let key = Self.folded(prefix)
        var lo = 0, hi = names.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if names[mid].key < key { lo = mid+1 } else { hi = mid }
        }
        guard lo < names.count, names[lo].key.hasPrefix(key),
              lo+1 == names.count || !names[lo+1].key.hasPrefix(key),
              names[lo].display.lowercased() != prefix.lowercased() else { return nil }
        return names[lo].display
    }

    func protects(_ word:String) -> Bool { spellings.contains(word.lowercased()) }
    func expansion(_ word:String, autoCapitalized:Bool) -> String? {
        if let exact = outputs[word] { return exact }
        guard autoCapitalized, let first = word.first else { return nil }
        return outputs[first.lowercased() + word.dropFirst()]
    }
}

enum SelectionFormat:String,CaseIterable {
    case clean = "Clean spacing"
    case join = "Join lines"
    case bullets = "Bullet list"
    case numbers = "Numbered list"
    case plain = "Remove markers"

    func apply(_ text:String) -> String {
        var remaining = text[...]
        var output = ""
        var number = 0
        var continuing = false
        while !remaining.isEmpty {
            // A Swift Character keeps CRLF together, even with mixed line endings.
            let end = remaining.firstIndex(where:\.isNewline) ?? remaining.endIndex
            let line = remaining[..<end]
            remaining = remaining[end...]
            let newline = remaining.popFirst()
            guard let first = line.firstIndex(where:{ !$0.isWhitespace }),
                  let last = line.lastIndex(where:{ !$0.isWhitespace }) else {
                output += line
                if let newline { output.append(newline) }
                continue
            }
            let body = line[first...last]
            if !continuing { output += line[..<first] }
            switch self {
            case .clean:
                output += body.split(whereSeparator:\.isWhitespace).joined(separator:" ")
            case .join:
                output += body
                let next = remaining.drop(while:{ $0.isWhitespace && !$0.isNewline }).first
                continuing = newline != "\u{2029}" && next?.isNewline == false
                if continuing {
                    output.append(" ")
                    continue
                }
            case .bullets, .numbers, .plain:
                if self == .bullets { output += "• " }
                if self == .numbers {
                    number += 1
                    output += "\(number). "
                }
                output += Self.removingMarker(body)
            }
            output += line[line.index(after:last)...]
            if let newline { output.append(newline) }
        }
        return output
    }

    private static func removingMarker(_ body:Substring) -> Substring {
        // Require a separate marker token. Leave signs, decimals, years and
        // unfamiliar prefixes in the text rather than guessing their meaning.
        guard let gap = body.firstIndex(where:\.isWhitespace) else { return body }
        let marker = body[..<gap]
        switch marker {
        case "•", "-", "*", "+": break
        default:
            guard marker.last == "." || marker.last == ")",
                  (2...4).contains(marker.utf8.count),
                  marker.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }) else { return body }
        }
        return body[gap...].drop(while:\.isWhitespace)
    }
}

enum WritingSelection {
    static func finishSentence(_ source:String) -> String {
        let clean = SelectionFormat.clean.apply(source).trimmingCharacters(in:.whitespacesAndNewlines)
        var result = clean
        let opening = clean.prefix(while:\.isLetter)
        if let first = opening.first, first.isLowercase, opening.allSatisfy(\.isLowercase),
           !Predictor.shorthand.contains(String(opening)) {
            result = first.uppercased() + clean.dropFirst()
        }
        if let last = result.last, last.isLetter || last.isNumber {
            result = SentenceReview.questionPunctuation(result,dictionary:[]) ?? (result + ".")
        }
        return result
    }

    // The extension has a 96-character window. At the cutoff only a
    // boundary inside that window can prove the first word is complete.
    static func lastSentence(in text:String) -> String? {
        guard text.utf8.count <= 2048, text.count <= 96,
              let end = text.lastIndex(where:{ !$0.isWhitespace }),
              !text[end...].contains(where:\.isNewline),
              privateText.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) == nil else { return nil }
        var start = text.startIndex
        for i in text[..<end].indices.reversed() where text[i].isWhitespace {
            if !text[i].isNewline {
                // A period only ends a sentence before whitespace. Avoid
                // cutting at decimal points, initials and common titles.
                let left = text[..<i].reversed().drop(while:{ "\"'”’)]".contains($0) })
                guard let mark = left.first, ".!?".contains(mark) else { continue }
                if mark == "." {
                    let word = String(left.dropFirst().prefix(while:\.isLetter).reversed()).lowercased()
                    if word.count == 1 || ["mr","mrs","ms","dr","prof","sr","jr"].contains(word) { continue }
                }
            }
            start = text.index(after:i)
            break
        }
        guard start != text.startIndex || text.count < 96,
              let first = text[start...].firstIndex(where:{ !$0.isWhitespace }),
              (3...90).contains(text[first...end].count),
              text[first...end].contains(where:\.isLetter) else { return nil }
        return String(text[first...])
    }

    // An inferred source needs stricter boundaries than a deliberate
    // selection. A code or credential can follow its label on a new line.
    private static let privateText = try! NSRegularExpression(
        pattern:#"@|://|[a-z0-9-]\.[a-z]{2,}\b|\b(?:password|passcode|otp|pin|cvv|cvc|api[ _-]?key|verification code|security code|sign[ -]?in code|one[ -]?time code)\b|\bcode\b[\s\S]*\d|\d[\s\S]*\bcode\b|\d{3}[ -]?\d{3}|\p{Bidi_Control}"#,
        options:.caseInsensitive)

    static func sentenceReplacement(_ answer:String, for source:String) -> String? {
        guard answer.utf8.count <= 8192 else { return nil }
        let value = replacement(answer,for:source)
        // The first scalar must not join the preceding separator when
        // inserted. Keep the result on one line and fully visible to Undo.
        guard value.utf8.count <= 2048, value.count <= 96, !value.contains(where:\.isNewline),
              value.unicodeScalars.contains(where:{ !$0.properties.isDefaultIgnorableCodePoint && !$0.properties.isWhitespace }),
              !value.unicodeScalars.contains(where:{
                  $0.properties.isBidiControl || ($0.properties.generalCategory == .control && $0 != "\t")
              }), (" "+value).count == value.count+1 else { return nil }
        return value
    }

    // Swift equality treats different Unicode encodings as equivalent.
    // Replacing text requires the exact bytes that appeared in the preview.
    static func matches(_ source:String?, current:String?, onDevice:Bool) -> Bool {
        guard let source else { return !onDevice && current == nil }
        guard let current else { return false }
        return current.utf8.elementsEqual(source.utf8)
    }

    // The model trims its output. Keep selected separators with the edit
    // so replacing a phrase cannot join it to the following word.
    static func replacement(_ answer:String, for source:String?) -> String {
        guard let source, let first = source.firstIndex(where:{ !$0.isWhitespace }),
              let last = source.lastIndex(where:{ !$0.isWhitespace }) else { return answer }
        let body = answer.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !body.isEmpty else { return "" }
        return String(source[..<first]) + body + String(source[source.index(after:last)...])
    }
}

// UIKit exposes a change number, not the time of the copy. Store only
// that number and a fixed first-seen deadline across keyboard launches.
struct PasteWindow:Codable,Equatable {
    let change:Int
    private(set) var deadline:Date

    init(change:Int,now:Date) {
        self.change = change
        deadline = now.addingTimeInterval(60)
    }
    func available(_ current:Int,now:Date) -> Bool {
        let remaining = deadline.timeIntervalSince(now)
        return change == current && remaining > 0 && remaining <= 60
    }
    mutating func dismiss() { deadline = .distantPast }
}

struct RecentPaste:Equatable {
    enum Kind { case text, link, urlOnly, image }
    let id = UUID()
    let kind:Kind
}

final class Typing: ObservableObject {
    @Published var recentPaste:RecentPaste?
    var finishPaste:(RecentPaste,String?) -> Void = { _,_ in }
    enum LetterCase:String, CaseIterable {
        case upper = "UPPERCASE", lower = "lowercase", words = "Capitalize Words", sentence = "Sentence case"
        func apply(_ text:String) -> String {
            switch self {
            case .upper: return text.uppercased()
            case .lower: return text.lowercased()
            case .words,.sentence:
                var start = true
                var result = ""
                for c in text.lowercased() {
                    if c.isLetter {
                        result += start ? c.uppercased() : String(c)
                        start = false
                    } else {
                        result.append(c)
                        if self == .words {
                            if c != "'" && c != "’" && !c.isNumber { start = true }
                        } else if c.isNewline || ".!?。！？".contains(c) {
                            start = true
                        }
                    }
                }
                return result
            }
        }
    }
    struct SelectionEdit {
        enum Tool { case changeCase, format }
        let id = UUID()
        let tool:Tool
        let source:String
    }
    var localSelection:()->String? = { nil }
    var selectionContext:()->(before:String,after:String)? = { nil }
    struct SelectionSpelling {
        let id = UUID()
        let words:[String]
        fileprivate let source:String, before:String, after:String
        fileprivate func matches(_ text:String, _ context:(before:String,after:String)) -> Bool {
            source.utf8.elementsEqual(text.utf8) && before.utf8.elementsEqual(context.before.utf8)
                && after.utf8.elementsEqual(context.after.utf8)
        }
    }
    @Published private(set) var selectionSpelling:SelectionSpelling?
    private func selectedWord(_ text:String) -> String? {
        guard field == .normal, predictions, permitsTextTools, text.utf8.count <= 24 else { return nil }
        let word = text.trimmingCharacters(in:CharacterSet(charactersIn:" "))
        guard (2...16).contains(word.utf8.count), word.allSatisfy({ $0.isASCII && $0.isLetter }),
              !Predictor.protectedCase(word), !protectsSpelling(word), !draft.contains(word),
              personal[Self.normalized(word)] == nil, expansion(word) == nil else { return nil }
        return word
    }

    private func spellingOffer(for text:String) -> SelectionSpelling? {
        guard let model, let word = selectedWord(text), let bounds = selectionContext() else { return nil }
        if let offer = selectionSpelling, offer.matches(text,bounds) { return offer }
        // The host may select one component of a handle, URL or a longer
        // word. A period followed by another letter can be a domain.
        let right = bounds.after
        guard text.first == " " || Self.startsWord(bounds.before[...]) else { return nil }
        if text.last != " ", let next = right.first {
            guard Self.endsWord(next), next != "." || right.dropFirst().first?.isLetter != true
            else { return nil }
        }
        let left = Self.repairContext(bounds.before,word:word).last ?? ""
        let words = model.selectedSpellings(word,after:left,accepts:systemRecognizes)
        guard !words.isEmpty else { return nil }
        return SelectionSpelling(words:words,source:text,before:bounds.before,after:right)
    }

    @discardableResult func replaceSelection(with word:String,id:UUID) -> Bool {
        guard let offer = selectionSpelling, offer.id == id, offer.words.contains(word),
              selectedWord(offer.source) != nil, let bounds = selectionContext(),
              let text = localSelection(), offer.matches(text,bounds) else { return false }
        let replacement = WritingSelection.replacement(word,for:text)
        insertVerbatim(replacement)
        // Arm Delete only after the host echoes the exact replacement.
        // No tap, rejection or vocabulary learning from selected host text.
        if let snapshot, snapshot.utf8.elementsEqual((bounds.before+replacement).suffix(96).utf8),
           afterCursor().utf8.elementsEqual(bounds.after.utf8) {
            undo = (text,replacement,"",word)
            selectionUndoSuffix = bounds.after
        }
        return true
    }
    @Published private(set) var selectionEdit:SelectionEdit?
    @Published private(set) var showsSelectionActions = false
    var hasSelection:Bool { permitsTextTools && localSelection()?.isEmpty == false }
    func previewCase() -> Bool { previewSelection(.changeCase) }
    func previewFormat() -> Bool { previewSelection(.format) }
    private func previewSelection(_ tool:SelectionEdit.Tool) -> Bool {
        cancelSelectionEdit()
        guard permitsTextTools, let source = localSelection(), !source.isEmpty,
              source.utf8.count <= 8192 else { return false }
        selectionEdit = SelectionEdit(tool:tool,source:source)
        return true
    }
    func cancelSelectionEdit() {
        if selectionEdit != nil { selectionEdit = nil }
    }
    func changeCase(_ style:LetterCase, id:UUID) -> Bool {
        commitSelection(.changeCase,id:id,transform:style.apply)
    }
    func applyFormat(_ format:SelectionFormat, id:UUID) -> Bool {
        commitSelection(.format,id:id,transform:format.apply)
    }
    private func commitSelection(_ tool:SelectionEdit.Tool,id:UUID,transform:(String)->String) -> Bool {
        guard let edit = selectionEdit, edit.tool == tool, edit.id == id else { return false }
        cancelSelectionEdit()
        guard permitsTextTools, WritingSelection.matches(edit.source,current:localSelection(),onDevice:true) else { return false }
        let result = transform(edit.source)
        if result != edit.source { insertVerbatim(result) }
        return true
    }
    @Published var options = [String]()
    @Published private(set) var agentSession:UUID?
    var sentenceDocumentIsCurrent:()->Bool = { true }
    private var sentencePreview:(before:String, source:String)?
    private var permitsSentence:Bool {
        field == .normal && predictions && !protectedInput && inputLayout != .webSearch
    }
    var canWriteSentence:Bool {
        permitsSentence && snapshot.flatMap(WritingSelection.lastSentence) != nil
    }
    func writingSentence(session:UUID) -> String? {
        guard session == agentSession, permitsSentence, let snapshot,
              sentenceDocumentIsCurrent(), localSelection()?.isEmpty != false,
              afterCursor().isEmpty, canReplace(), let before = context(),
              before.utf8.elementsEqual(snapshot.utf8) else { return nil }
        if let preview = sentencePreview {
            return before.utf8.elementsEqual(preview.before.utf8) ? preview.source : nil
        }
        guard let source = WritingSelection.lastSentence(in:before) else { return nil }
        sentencePreview = (before,source)
        return source
    }
    @discardableResult func replaceSentence(_ answer:String, session:UUID, replacing expected:String) -> Bool {
        guard let preview = sentencePreview, preview.source.utf8.elementsEqual(expected.utf8),
              let result = WritingSelection.sentenceReplacement(answer,for:expected), result != expected,
              writingSentence(session:session) != nil else { return false }
        let edited = preview.before.dropLast(expected.count) + result
        // Proxy updates may lag. Submit one bounded edit, never retry a
        // delete, and grant Undo only for a byte-identical host echo.
        endSession()
        for _ in expected { erase() }
        insert(result)
        refresh()
        // A shorter edit in a clipped window may reveal earlier text.
        // Compare every visible character we can verify, never just the answer.
        let visible = edited.suffix(96)
        if let snapshot, snapshot.suffix(visible.count).utf8.elementsEqual(visible.utf8),
           snapshot.count == visible.count || (preview.before.count == 96 && snapshot.count == 96),
           afterCursor().isEmpty, sentenceDocumentIsCurrent() {
            undo = (expected,result,"",result)
            sentenceUndo = true
        }
        return true
    }
    var permitsTextTools:Bool { !protectedInput && !field.numeric && field != .numbersAndPunctuation }
    var readSelection:()->String? = { nil }
    func agentSelection(session:UUID, onDevice:Bool = false) -> String? {
        guard agentSession == session, permitsTextTools,
              let text = (onDevice ? localSelection : readSelection)(), !text.isEmpty else { return nil }
        return text
    }
    func openAgent() {
        guard permitsTextTools else { return }
        sentencePreview = nil
        agentSession = UUID()
    }
    func closeAgent() {
        sentencePreview = nil
        if agentSession != nil { agentSession = nil }
    }
    func insertAnswer(_ answer:String, session:UUID, replacing expected:String? = nil, onDevice:Bool = false) {
        guard agentSession == session, permitsTextTools else { return }
        let current = agentSelection(session:session,onDevice:onDevice)
        guard WritingSelection.matches(expected,current:current,onDevice:onDevice) else { return }
        insertVerbatim(WritingSelection.replacement(answer,for:expected))
    }
    @Published var shift = true
    @Published var symbols = false {
        didSet {
            // A page change ends the current bar's interaction. Invalidate
            // pending Paste callbacks even for a quick ABC → 123 → ABC trip.
            if oldValue != symbols, field == .numbersAndPunctuation, codeSession != nil {
                codeSession = UUID()
            }
        }
    }
    @Published var alternate = false
    @Published private(set) var preferences = Preferences()
    @Published var field: Field = .normal {
        willSet {
            if newValue != field { endSession() }
        }
    }
    @Published var returnAction:ReturnAction = .return
    @Published var inputLayout:InputLayout = .standard {
        didSet { if oldValue != inputLayout { addressSession &+= 1 } }
    }
    private(set) var addressSession:UInt = 0
    var webKeys:Bool { field == .normal && inputLayout == .webSearch && !protectedInput }
    @Published private(set) var returnDisabled = false
    var requiresText = false
    var hostHasText: () -> Bool = { true }
    var startsNamePart: () -> Bool = { false }
    @Published private(set) var review: String?
    @Published private(set) var reviewing = false
    @Published private(set) var reviewError = false
    private var request: Task<Void,Never>?
    private var personal = [String:String]()
    private var completions = [String:String]()
    private var lastSpace = -Double.infinity
    var move: (Int) -> Void = { _ in }
    var context: () -> String? = { nil }
    var afterCursor: () -> String = { "" }
    var insert: (String) -> Void = { _ in }
    var erase: () -> Void = {}
    // One event per key action, never per character sent to the proxy.
    var playClick: () -> Void = {}
    func inputClick() { if preferences.keyboardSounds { playClick() } }
    var cursorFeedback: (CGFloat) -> Void = { _ in }
    var deleteFeedback: () -> Void = {}
    private struct DeletePress {
        let firstRemainder: Int
        var repeats = 0
        var dragSteps = 0
    }
    private var deletePress: DeletePress?
    private(set) var capitalization:Capitalization = .sentences
    // Existing editor fixtures and in-app keyboards toggle sentence case.
    var capitalize:Bool {
        get { capitalization != .none }
        set { capitalization = newValue ? .sentences : .none }
    }
    // Keep the security policy separate from the requested key layout.
    // A login can be an email address or a number, even in the same form.
    enum AutoFillPurpose { case none, login, emailLogin, payment, phone, code }
    @Published private(set) var autoFillPurpose:AutoFillPurpose = .none
    var protectedInput:Bool { field == .credential || autoFillPurpose != .none }
    var oneTimeCode:Bool { autoFillPurpose == .code }
    var acceptsCodeLetters:Bool {
        // A punctuation field supports letters even when it opens on 123.
        // True number and decimal pads remain restricted to digits.
        oneTimeCode && (field == .credential || field == .numbersAndPunctuation)
    }
    var emailKeys:Bool { field == .email || autoFillPurpose == .emailLogin }
    @Published private(set) var codeSession:UUID?
    var emptyCodeField:()->Bool = { false }
    // A session covers one continuous period with an empty, marked field.
    // The prefix can be empty even when there is text after the caret.
    private func refreshCodeSession() {
        if oneTimeCode && (field == .credential || field.numeric || field == .numbersAndPunctuation) && emptyCodeField() {
            if codeSession == nil { codeSession = UUID() }
        } else if codeSession != nil { codeSession = nil }
    }
    func insertCode(session:UUID,read:()->String?) {
        // Check focus before consuming a one-use Keychain item or Paste result.
        guard codeSession == session, oneTimeCode, emptyCodeField(),
              let raw = read(), let code = VerificationCode(raw),
              acceptsCodeLetters || !code.requiresLetters else { return }
        codeSession = nil
        insert(code.value)
        if requiresText { returnDisabled = !hostHasText() }
    }

    func configureField(_ next:Field, capitalization requested:Capitalization,
                        autoFill purpose:AutoFillPurpose, predictions enabled:Bool, starting:Bool = false) {
        let code = purpose == .code
        let mode:Capitalization
        if next == .name {
            mode = requested == .sentences ? .words : requested
        } else if next.literal {
            mode = code && requested == .allCharacters ? .allCharacters : .none
        } else {
            mode = requested
        }
        // A host can change traits without changing the document or its text.
        let changed = next != field || purpose != autoFillPurpose || mode != capitalization
        if changed {
            if field != next { field = next } else { endSession() }
            if autoFillPurpose != purpose { autoFillPurpose = purpose }
            capitalization = mode
        }
        // Start on 123 only at a field boundary. Reapplying it on every
        // selection update would undo an explicit switch to ABC or #+=.
        if changed || starting {
            if alternate { alternate = false }
            let startOnSymbols = next == .numbersAndPunctuation
            if symbols != startOnSymbols { symbols = startOnSymbols }
        }
        // Some hosts mark name fields only by requesting word capitals.
        predictions = enabled && purpose == .none && !next.literal && !mode.shiftsAfterWord
    }
    var predictions = true
    private var model: Predictor?
    private var snapshot: String?
    private var lastPredictions = true
    var midWord: Bool { !committed && !typed.isEmpty }
    @Published var systemVocabulary = SystemVocabulary() {
        didSet {
            updateSystemCompletion()
            if let offer = selectionSpelling, selectedWord(offer.source) == nil { selectionSpelling = nil }
        }
    }
    private var importedVocabulary = SystemVocabulary()
    private func protectsSpelling(_ word:String) -> Bool {
        importedVocabulary.protects(word) || (preferences.useAppleSuggestions && systemVocabulary.protects(word))
    }
    private func expansion(_ word:String) -> String? {
        if preferences.useAppleSuggestions,
           let live = systemVocabulary.expansion(word,autoCapitalized:automaticInitial) { return live }
        return importedVocabulary.expansion(word,autoCapitalized:automaticInitial)
    }
    private var tappedRun = "" {
        didSet { updateSystemCompletion() }
    }
    // Compute once per edit, not once per button and layout pass.
    private var completedSpelling: String?
    private func updateSystemCompletion() {
        completedSpelling = nil
        guard tappedRun.count >= 3, predictions, field == .normal,
              tappedRun.first?.isLetter == true,
              !tappedRun.dropFirst().contains(where: \.isUppercase),
              !Predictor.shorthand.contains(tappedRun.lowercased()) else { return }
        completedSpelling = importedVocabulary.completion(tappedRun) ??
            (preferences.useAppleSuggestions ? systemVocabulary.completion(tappedRun) : nil)
    }
    private var automaticInitial = false

    struct SystemOffer: Equatable {
        let trigger, output: String
    }
    var systemOffer: SystemOffer? {
        guard !tappedRun.isEmpty, predictions, field == .normal, !committed, !skipCorrection,
              let output = expansion(tappedRun),
              output != tappedRun, personal[Self.normalized(tappedRun)] == nil,
              snapshot?.hasSuffix(tappedRun) == true else { return nil }
        return SystemOffer(trigger:tappedRun,output:output)
    }
    var systemCompletion: SystemOffer? {
        guard let text = completedSpelling, predictions, field == .normal, !committed, !skipCorrection,
              !capsLock, snapshot?.hasSuffix(tappedRun) == true, phrase == nil,
              personal[Self.normalized(tappedRun)] == nil, completions[Self.normalized(tappedRun)] == nil,
              text != tappedRun else { return nil }
        return SystemOffer(trigger:tappedRun,output:text)
    }
    // The button captures both sides. A later field or lexicon update
    // must never redirect a tap to a different replacement.
    func chooseSystem(_ offer:SystemOffer, keepLiteral:Bool) {
        let completion = systemOffer == nil && offer == systemCompletion
        guard completion || offer == systemOffer,
              let text = context(), text == snapshot, canReplace() else { return }
        let replacement = (keepLiteral ? offer.trigger : offer.output)
        let addition = replacement.last?.isWhitespace == true ? "" : " "
        lastSpace = -.infinity
        resetWord()
        if keepLiteral {
            insert(addition)
        } else {
            for _ in offer.trigger { erase() }
            insert(replacement + addition)
        }
        refresh()
        if !keepLiteral {
            undo = (offer.trigger,replacement+addition,"","")
            if completion, learnsSwipes, useHabits, snapshot?.hasSuffix(replacement+addition) == true,
               model?.recognizes(replacement) == false {
                draft.confirm(replacement)
            }
        }
    }
    var literal: String? {
        (systemOffer ?? systemCompletion)?.trigger ?? spellingLiteral
    }
    private var spellingLiteral:String? {
        guard !committed, !replacing.isEmpty, predictions, !options.isEmpty else { return nil }
        return replacing
    }
    // A whole-phrase offer is an explicit append, never a candidate for
    // correction, repair memory, or adaptive tap targets.
    private var phraseCompletion:InlineAction?
    private var visibleCompletion:InlineAction? {
        guard let completion = eligiblePhrase, systemOffer == nil, systemCompletion == nil else { return nil }
        return completion
    }
    private var eligiblePhrase:InlineAction? {
        guard let phraseCompletion, phrase == nil, spellingLiteral == typed, options.first == typed else { return nil }
        return phraseCompletion
    }
    // Resolve the system vocabulary once for the whole strip, including
    // both layouts in ViewThatFits. Never cache a row across edits.
    struct SuggestionRow {
        let words:[String]
        let literal, highlighted:String?
        let offer:SystemOffer?
    }
    var suggestionRow:SuggestionRow {
        if let systemRow { return systemRow }
        let literal = spellingLiteral
        guard let completion = eligiblePhrase else {
            return SuggestionRow(words:orderedSpellings(literal),literal:literal,
                                 highlighted:preferredSpelling(literal),offer:nil)
        }
        var result = [typed,completion.label]
        if let alternative = options.dropFirst().first(where:{ $0.hasPrefix(typed) && $0 != typed }),
           typed.count + completion.label.count + alternative.count <= 24 {
            result.append(alternative)
        }
        return SuggestionRow(words:result,literal:literal,highlighted:completion.label,offer:nil)
    }
    private var systemRow:SuggestionRow? {
        let offer:SystemOffer, primary:String?
        if let expansion = systemOffer { offer = expansion; primary = nil }
        else if let match = systemCompletion { offer = match; primary = primaryAlongside(match) }
        else { return nil }
        let words = primary.map { [offer.trigger,$0,offer.output] } ?? [offer.trigger,offer.output]
        return SuggestionRow(words:words,literal:offer.trigger,highlighted:primary ?? offer.output,offer:offer)
    }
    var displayedOptions:[String] { suggestionRow.words }
    var highlightedOption:String? { suggestionRow.highlighted }
    private var spellingOptions:[String] { systemRow?.words ?? orderedSpellings(spellingLiteral) }
    private func orderedSpellings(_ literal:String?) -> [String] {
        guard let literal else {
            // Keep ranking order intact for corrections and gesture learning.
            guard options.count > 1 else { return options }
            var displayed = options
            displayed.swapAt(0,1)
            return displayed
        }
        var result = [literal]
        result.reserveCapacity(3)
        for option in options where option != literal {
            result.append(option)
            if result.count == 3 { break }
        }
        return result
    }
    private func primaryAlongside(_ match:SystemOffer) -> String? {
        guard replacing == match.trigger, let best = options.first, best != match.trigger,
              best.lowercased() != match.output.lowercased() else { return nil }
        return best
    }
    private var highlightedSpelling: String? {
        if let offer = systemOffer { return offer.output }
        if let match = systemCompletion { return primaryAlongside(match) ?? match.output }
        return preferredSpelling(spellingLiteral)
    }
    private func preferredSpelling(_ literal:String?) -> String? {
        guard let first = options.first else { return nil }
        // Keep the quoted input available even when it is itself a word.
        // Highlight a matching continuation, never an unrelated rewrite.
        guard first == literal else { return first }
        guard let next = options.dropFirst().first, next.count > first.count,
              next.lowercased().hasPrefix(first.lowercased()) else { return nil }
        return next
    }
    private var replacing = ""
    private var lastPath = [Point]()
    // Ephemeral candidates only, never persisted or shared with another field.
    private var recentSwipes = [[String]]()
    // Unlike the swipe-only feedback window, Review can cross a tapped
    // word. Never use these rows for learning or store them in preferences.
    private var reviewRows = [[String]]()
    private var committed = false
    private var justSwiped = false
    // iOS keeps the caret against the swipe until another word starts.
    // Desktop clients may still request an immediate separator.
    var deferSwipeSpace = false
    private func startFollowingWord() {
        guard deferredSpace, context() == snapshot, canReplace() else { return }
        insert(" ")
        replacing += " "
        snapshot = context()
    }

    @Published var capsLock = false
    private var shiftTime = -Double.infinity
    private var previousTime = -Double.infinity
    private var profile = TouchProfile()
    private let defaults: UserDefaults?
    private let storageKey = "ducking.touch.v1"
    private var profileWrites = LearningWrites()
    private var taps = [TouchProfile.Tap]()
    private var typed = ""
    private var literalKeys = ""
    private var duplicateChoice: (word:String, automatic:Bool)?
    // Keep only the verified remainder of a typed prefix after Delete.
    // This is for displaying existing draft names, never learning or editing.
    private var editedDraftPrefix = ""
    private var digitSuffix = ""
    private var habits: TypingHabits
    private var tappedPrefix = [String]()
    private var ending:TypingHabits.Ending?
    enum VocabularyState { case pending, preparing, ready }
    private(set) var vocabulary:VocabularyState
    private var useHabits: Bool { predictions && !field.literal && preferences.learnFromTyping }
    private var memory: EditMemory
    private var recent = [String]()
    private var undo: (original:String, replacement:String, from:String, edit:String)? {
        didSet { priorSwipeMemory = nil; selectionUndoSuffix = nil; sentenceUndo = false }
    }
    private var sentenceUndo = false
    private var selectionUndoSuffix:String?
    private var priorSwipeMemory: EditMemory?
    // Delete can be the start of erasing the whole word. Keep a rejection
    // provisional until the restored spelling survives the edit.
    private var restoredSpelling: (original:String, correction:String)?
    private var confirmation: (word:String,taps:[TouchProfile.Tap])?
    private struct SwipeLesson {
        let path: [Point]
        let prefix: [String]
        let rejected, accepted: String
    }
    private typealias PhraseEdit = (label:String, original:String, separator:String, lesson:SwipeLesson?)
    private var phrase: PhraseEdit?
    private struct PreviousSwipe {
        let path:[Point]
        let word:String
        let alternatives:[String]
        let prefix:[String]
        var left:String { prefix.last ?? "" }
        let authored:[String]?
    }
    private var nearbyTap: Predictor.TapReading?
    private var swipeBeforeTaps: PreviousSwipe?
    private var strokeWinner: String?
    private var swipeMemoryKey: String?
    private var swipePrefix: [String]?
    private struct SwipeRetry {
        let path:[Point]
        let rejected:String
        let key:String
        let words:[String]?
        let prefix:String
        var remaining:String
    }
    private var swipeRetry: SwipeRetry?
    private var draft = Predictor.DraftSwipes()
    private var hasDraftChoice = false
    private var learnsSwipes: Bool { predictions && !field.literal && preferences.learnSwipes }
    private var skipCorrection = false
    var canReplace: () -> Bool = { true }
    var systemRecognizes: (String) -> Bool = { _ in false }
    #if os(iOS)
    @MainActor func useSystemSpelling() {
        let checker = UITextChecker()
        systemRecognizes = { word in
            UITextChecker.hasLearnedWord(word) || checker.rangeOfMisspelledWord(in:word,range:NSRange(location:0,length:word.utf16.count),
                startingAt:0,wrap:false,language:"en_US").location == NSNotFound
        }
    }
    #endif

    convenience init(url: URL?, defaults: UserDefaults? = .standard) {
        self.init(defaults:defaults) {
            guard let url, let data = try? String(contentsOf:url,encoding:.utf8) else { return nil }
            return Predictor(data,directory:url.deletingLastPathComponent())
        }
    }

    init(defaults: UserDefaults? = .standard, loadModel:@escaping () -> Predictor?) {
        self.defaults = defaults
        let initial = TypingHabits(defaults)
        habits = initial
        vocabulary = initial.needsCandidates ? .pending : .ready
        memory = EditMemory(defaults)
        if let data = defaults?.data(forKey:storageKey),
           let stored = try? JSONDecoder().decode(TouchProfile.self,from:data) { profile = stored }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            guard let predictor = loadModel() else { return }
            DispatchQueue.main.async { [weak self] in
                self?.model = predictor
                self?.installSwipeNames()
                self?.prepareEndings()
                self?.refresh()
            }
        }
    }
    private static func normalized(_ word:String) -> String {
        let lower = word.lowercased()
        // U+2019 starts with 0xE2. Skip Foundation replacement on ordinary ASCII.
        return lower.utf8.contains(0xe2) ? lower.replacingOccurrences(of:"’",with:"'") : lower
    }
    func apply(_ settings:Preferences) {
        beginSession(settings)
        refresh()
    }

    // The extension reads the new document only after its field type,
    // capitalization and prediction permissions have been established.
    func beginSession(_ settings:Preferences) {
        if let id = settings.calibrationID, defaults?.string(forKey:storageKey+".seed") != id.uuidString {
            LearningWrites.drain()
            profile = settings.calibration ?? TouchProfile()
            if let data = try? JSONEncoder().encode(profile) {
                defaults?.set(data,forKey:storageKey)
                defaults?.set(id.uuidString,forKey:storageKey+".seed")
            }
        }
        let importsChanged = preferences.imported != settings.imported
        let dictionaryChanged = importsChanged || preferences.words != settings.words
        let learningChanged = preferences.learnFromTyping != settings.learnFromTyping
        preferences = settings
        if importsChanged {
            importedVocabulary = SystemVocabulary(settings.imported.map { ($0.shortcut,$0.text) })
        }
        if dictionaryChanged {
            rebuildDictionary()
            installSwipeNames()
        }
        if dictionaryChanged || learningChanged { prepareEndings() }
        endSession()
    }

    private func rebuildDictionary() {
        personal.removeAll()
        completions.removeAll()
        for word in preferences.words.reversed() {
            let token = Self.normalized(word)
            personal[token] = word
            var prefix = ""
            for letter in token {
                prefix.append(letter)
                completions[prefix] = word
            }
        }
    }
    private func installSwipeNames() {
        guard let model else { return }
        // Importing Will, May or Summer must not recase ordinary prose.
        var words = preferences.words
        for name in preferences.importedSwipeNames where model.canPromoteName(name) {
            let key = Self.normalized(name)
            guard personal[key] == nil else { continue }
            personal[key] = name
            words.append(name)
        }
        model.setPersonal(words)
    }
    private func prepareEndings() {
        guard preferences.learnFromTyping, let model else { return }
        habits.include(Set(personal.keys))
        guard vocabulary == .pending else { return }
        vocabulary = .preparing
        // The base dictionary is immutable after loading. Scoring it must
        // never block keyboard appearance or the first tap.
        let profile = habits
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let words = profile.frequentWords(in:model.habitVocabulary())
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // Recheck counts in case learning was reset during the scan.
                self.habits.finishIndex(words)
                self.vocabulary = .ready
            }
        }
    }
    func resetTypingHabits() {
        habits.clear()
        tappedPrefix = []
        vocabulary = .ready
        let hadDraft = !draft.isEmpty
        draft.clearTyped()
        if ending != nil || hadDraft {
            ending = nil
            refresh()
        }
    }
    func resetPreferences() {
        restoredSpelling = nil
        memory.clear()
        endSession()
        refresh()
    }
    func resetTouchLearning() {
        confirmation = nil
        LearningWrites.drain()
        profile = TouchProfile()
        defaults?.removeObject(forKey:storageKey)
        taps = []
    }
    func toggleShift(now: Double = ProcessInfo.processInfo.systemUptime) {
        if capsLock { capsLock = false; shift = false; shiftTime = -.infinity }
        else if now-shiftTime < 0.34 { capsLock = true; shift = true; shiftTime = -.infinity }
        else { shift.toggle(); shiftTime = now }
    }
    private func learn(_ word: String) {
        guard predictions, !taps.isEmpty, taps.count == word.count, typed.count == word.count,
              !Predictor.protectedCase(typed), !skipCorrection else { return }
        record(taps,word:word)
    }
    private func record(_ taps:[TouchProfile.Tap],word:String) {
        profile.learn(taps,word:word)
        guard let defaults else { return }
        // Only the aggregate offsets leave the typing thread. Supersede
        // queued writes during bursts, never a reset or calibration.
        profileWrites.submit { [profile,storageKey] in
            if let data = try? JSONEncoder().encode(profile) {
                defaults.set(data,forKey:storageKey)
            }
        }
    }
    func endSession() {
        profileWrites.finish()
        habits.finishWrites()
        cancelSelectionEdit()
        if showsSelectionActions { showsSelectionActions = false }
        if selectionSpelling != nil { selectionSpelling = nil }
        addressSession &+= 1
        if codeSession != nil { codeSession = nil }
        closeAgent()
        endDelete()
        draft = .init()
        cancelReview()
        recentSwipes.removeAll()
        reviewRows.removeAll()
        lastSpace = -.infinity
        capsLock = false
        shiftTime = -.infinity
        previousTime = -.infinity
        snapshot = nil
        if !inlineActions.isEmpty { inlineActions = [] }
        options = []
        resetWord()
        lastPath = []
        committed = false
        justSwiped = false
        replacing = ""
    }
    private func resetWord() {
        if let restoredSpelling {
            reject(restoredSpelling.original, correction:restoredSpelling.correction)
            self.restoredSpelling = nil
        }
        phraseCompletion = nil
        duplicateChoice = nil
        tappedRun = ""
        automaticInitial = false
        ending = nil
        tappedPrefix = []
        typed = ""
        literalKeys = ""
        editedDraftPrefix = ""
        digitSuffix = ""
        taps = []
        undo = nil
        skipCorrection = false
        confirmation = nil
        phrase = nil
        recent = []
        strokeWinner = nil
        swipeMemoryKey = nil
        swipePrefix = nil
        nearbyTap = nil
        swipeBeforeTaps = nil
        swipeRetry = nil
        hasDraftChoice = false
    }
    // A quote or bracket may open a word at a normal text boundary.
    // Do not treat punctuation inside an identifier as a new token.
    private static func startsWord(_ prefix:Substring) -> Bool {
        guard let last = prefix.last else { return true }
        if last.isWhitespace || last == "(" { return true }
        return "[\"“".contains(last) && prefix.dropLast().last?.isWhitespace != false
    }
    // A tapped delimiter and the character already to the right of the
    // cursor must agree on where a replacement can end. Emoji-capable
    // text such as digits, #, * and plain symbols can be part of a token.
    static func endsWord(_ key:Character) -> Bool {
        if key.isWhitespace || ".,!?:;)]\"”…—".contains(key) { return true }
        let scalars = key.unicodeScalars
        guard let first = scalars.first, !first.isASCII, first.properties.isEmoji,
              !first.properties.isEmojiModifier else { return false }
        let variant = scalars.dropFirst().first
        return variant != "\u{FE0E}" && (first.properties.isEmojiPresentation || variant == "\u{FE0F}")
    }
    private func tokens(_ text: String) -> (String,String) {
        let suffix = text.reversed().prefix { $0.isLetter || $0 == "'" }
        let previous = text.reversed().dropFirst(suffix.count)
            .drop { !$0.isLetter && $0 != "'" }.prefix { $0.isLetter || $0 == "'" }
        return (String(previous.reversed()),String(suffix.reversed()))
    }
    // Only the preceding word entered with this keyboard can scope a
    // short spelling preference. Do not use text supplied by the host.
    private var shortChoiceKey:String? {
        guard useHabits, !skipCorrection, typed.utf8.count == 2, typed == literalKeys,
              let prior = tappedPrefix.last, snapshot?.hasSuffix(prior+" "+typed) == true else { return nil }
        return "two:"+prior+":"+typed
    }
    private func format(_ word: String, upper: Bool) -> String {
        if capsLock || capitalization == .allCharacters { return word.uppercased() }
        if let saved = personal[Self.normalized(word)] { return saved }
        if Predictor.protectedCase(word) && word.contains(where:{ $0.isUppercase }) { return word }
        if upper || word == "i" || word.hasPrefix("i'") {
            return word.prefix(1).uppercased() + word.dropFirst()
        }
        return word
    }
    func refresh(external: Bool = false) {
        refresh(protectedInput ? nil : context(),external:external)
    }
    private func refresh(_ current:String?, external:Bool = false) {
        // Only a hidden prefix can indicate a selection. Don't read the
        // document proxy during ordinary typing or SwiftUI body updates.
        let selection = current == nil && permitsTextTools ? localSelection() : nil
        let selected = selection?.isEmpty == false
        if showsSelectionActions != selected { showsSelectionActions = selected }
        if selected || selectionSpelling != nil {
            let next = selection.flatMap(spellingOffer)
            if selectionSpelling?.id != next?.id { selectionSpelling = next }
        }
        if field == .email || field == .url || current?.last == "=" || !inlineActions.isEmpty ||
            (!preferences.snippets.isEmpty && current?.suffix(17).contains("/") == true) {
            let actions = availableActions(current)
            if inlineActions != actions { inlineActions = actions }
        }
        if oneTimeCode { refreshCodeSession() }
        let disabled = requiresText && !hostHasText()
        if returnDisabled != disabled { returnDisabled = disabled }
        if protectedInput {
            // Credential text never becomes a prediction snapshot or tap run.
            // The host supplies emptiness and Return-key state separately.
            if external { endDelete() }
            if !shiftTime.isFinite {
                let upper = capsLock || capitalization == .allCharacters ||
                    (field == .name && capitalization == .words && startsNamePart())
                if shift != upper { shift = upper }
            }
            return
        }
        if external && current != nil && snapshot == current && predictions == lastPredictions { return }
        duplicateChoice = nil
        if external || !learnsSwipes || current?.isEmpty != false { draft = .init() }
        lastPredictions = predictions
        cancelReview()
        recentSwipes.removeAll()
        reviewRows.removeAll()
        if external { endDelete(); resetWord(); lastSpace = -.infinity }
        phrase = nil
        phraseCompletion = nil
        snapshot = current
        committed = false
        justSwiped = false
        lastPath.removeAll()
        // A selection hides the editable prefix. Only a real empty string
        // means the caret is at the beginning of an empty paragraph.
        guard let text = current else {
            if !shiftTime.isFinite { shift = capsLock || capitalization.shifts(after:nil) }
            replacing = ""
            options = []
            return
        }
        if external { shiftTime = -.infinity }
        let nextShift = capsLock || capitalization.shifts(after:text)
        if shift != nextShift { shift = nextShift }
        let partial = String(text.reversed().prefix { $0.isLetter || $0 == "'" }.reversed())
        replacing = partial
        guard predictions else { options = []; return }
        // Keep the same sentence-local cues before and after the first
        // letter, including when a swipe supplied the preceding word.
        let prefix = Self.swipeContext(text,dropping:partial.count)
        let cue = prefix.last ?? ""
        if !personal.isEmpty {
            let token = String(text.reversed().prefix { $0.isLetter || $0.isNumber || "'’".contains($0) }.reversed())
            let key = Self.normalized(token)
            if !key.isEmpty, let match = personal[key] ?? completions[key] {
                replacing = token
                options = [capsLock ? match.uppercased() : match]
                if partial == token && personal[key] == nil && !Predictor.protectedCase(partial) {
                    let alternatives = model?.suggest(partial,after:cue,phrasePrefix:prefix) ?? []
                    options += alternatives.filter { $0.lowercased() != match.lowercased() }.prefix(2).map {
                        format($0,upper:partial.first?.isUppercase ?? shift)
                    }
                }
                return
            }
        }
        if learnsSwipes, !draft.isEmpty, !capsLock, typed == literalKeys,
           editedDraftPrefix + typed == partial, let name = draft.completion(partial) {
            let choice = format(name,upper:partial.first?.isUppercase == true)
            let other = model?.suggest(partial,after:cue,phrasePrefix:prefix) ?? []
            options = [choice]+Array(other.filter { $0.lowercased() != name.lowercased() }.prefix(2))
            return
        }
        // Don't highlight a competing correction for an exact supplied
        // name just because it is missing from Ducking's base vocabulary.
        if Predictor.protectedCase(partial) ||
           (partial == typed && !typed.isEmpty && protectsSpelling(typed) && model?.recognizes(typed) != true) {
            options = [partial]
            return
        }
        let contacts = typed == partial && typed == literalKeys && !skipCorrection ? (taps,profile) : nil
        // Automatic Shift is presentation, not an explicit spelling choice.
        // Keep manual capitals and the actual document text intact.
        let query = automaticOpening(partial) ? partial.lowercased() : partial
        options = model?.suggest(query,after:cue,phrasePrefix:prefix,contacts:contacts).map {
            format($0,upper:partial.first?.isUppercase ?? shift)
        } ?? []
        if typed != literalKeys, typed == partial, field == .normal, !capsLock, !skipCorrection,
           preferences.tapAreas.adaptiveKeys, !protectsSpelling(typed),
           (typed == typed.lowercased() || automaticInitial), !protectsSpelling(literalKeys),
           !draft.contains(typed), !draft.contains(literalKeys),
           let choice = model?.remappedDuplicate(typed.lowercased(),physical:literalKeys.lowercased(),taps:taps),
           !protectsSpelling(choice.word) {
            let word = format(choice.word,upper:automaticInitial)
            let automatic = choice.automatic && !memory.contains(typed,word)
            duplicateChoice = (word,automatic)
            // Keep an existing reading in the middle when a second slip
            // could account for the duplicate. Both remain selectable.
            let first = options.first { $0 != partial }
            let others = options.filter { $0 != word && $0 != partial }
            if automatic {
                options = [word] + others.prefix(1)
            } else if let first, first != word {
                options = [partial,first,word]
            } else {
                options = [partial,word] + others.prefix(1)
            }
        }
        if typed == partial, let key = shortChoiceKey, let model,
           let i = options.firstIndex(where:{ model.twoKeyAlternative(typed,$0) }) {
            if memory.contains(key,options[i]) {
                options.remove(at:i)
            } else if i > 0, memory.contains("accepted:"+key,options[i]) {
                options.insert(options.remove(at:i),at:0)
            }
        }
        // Repeated explicit picks can promote a contraction, but never
        // turn an ambiguous word into an automatic replacement. Respect
        // contextual vetoes and give Undo priority over an earlier choice.
        if typed == partial, typed == literalKeys, !typed.isEmpty,
           let form = model?.contractionOption(typed), let i = options.firstIndex(of:form) {
            if memory.contains(typed,form) {
                options.remove(at:i)
                if options.first != typed { options.insert(typed,at:0) }
            } else if useHabits, i > 0, memory.contains("accepted:"+typed,form) {
                options.remove(at:i)
                options.insert(form,at:0)
            }
        }
        if typed == partial, let pick = preferredRepair(), let i = options.firstIndex(of:pick), i > 0 {
            options.insert(options.remove(at:i),at:0)
        }
        // A new word can have no dictionary neighbors at all. Still
        // provide the quoted button so the user can confirm its spelling.
        if options.isEmpty, canConfirmSpelling(partial,in:text) { options = [partial] }
        if partial.isEmpty, !capsLock, let completion = model?.continuation(after:text) {
            options = [completion]+Array(options.prefix(2))
        }
        if !partial.isEmpty, partial == typed, options.first == typed,
           typed == tappedRun, typed == literalKeys, !skipCorrection, !capsLock, field == .normal,
           !protectsSpelling(typed), !draft.contains(typed), let model {
            phraseCompletion = completePhrase(in:text,model:model)
        }
        guard let ending, useHabits, !capsLock, let model,
              typed == partial, literalKeys == typed, !tappedPrefix.isEmpty,
              text.hasSuffix(tappedPrefix.joined(separator:" ")+" "+typed),
              personal[ending.word] != nil || model.recognizes(ending.word) else { return }
        let start = Self.normalized(partial)
        guard ending.word.hasPrefix(start), ending.word != start,
              start.isEmpty || !Predictor.shorthand.contains(start) else { return }
        let word = format(model.spelling(ending.word),upper:partial.first?.isUppercase ?? shift)
        var preferred = [word]
        if partial.isEmpty, let next = ending.second, personal[next] != nil || model.recognizes(next) {
            preferred.append(word+" "+format(model.spelling(next),upper:false))
        }
        let alternatives = options.filter { option in
            !preferred.contains { Self.normalized($0) == Self.normalized(option) }
        }
        options = Array((preferred+alternatives).prefix(3))
    }
    private func completePhrase(in text:String,model:Predictor) -> InlineAction? {
        // Only match a complete opening, bounded by a sentence break. Don't
        // advertise an append in the middle of an existing sentence.
        let tail = text.suffix(22).reversed().prefix { !".!?\n".contains($0) }
        guard tail.count <= 21 else { return nil }
        let start = String(tail.reversed().drop(while:{ $0.isWhitespace }))
        guard start.utf8.count >= 4, start.hasSuffix(typed),
              let suffix = model.phraseTail(after:start.lowercased(),word:typed.lowercased()),
              afterCursor().isEmpty else { return nil }
        return InlineAction(label:start+suffix,suffix:suffix+" ")
    }

    // Multiword edits must be confined to the contiguous input we just
    // produced. A selection change, deletion or external edit clears the span.
    private func suggestPhrase(_ history:[String], separator:String, split:String? = nil) {
        guard let snapshot, let model, !history.isEmpty, predictions, canReplace() else { return }
        let window = Array(history.suffix(6))
        let suffix = window.joined(separator:" ")+separator
        guard snapshot.hasSuffix(suffix) else { recent=[]; return }
        recent = separator == " " ? window : []
        let preceding = window.count > 1 ? Self.repairContext(String(snapshot.dropLast(suffix.count).suffix(96)),word:window[0]).last : nil
        var candidate = model.phraseSuggestion(window,preceding:preceding ?? "")
        // Revisit an unresolved typo with right context as a tap-only offer.
        if candidate == nil, window.count >= 2, field == .normal {
            let raw = window[window.count-2], right = window[window.count-1]
            let left = window.dropLast(2).last ?? preceding ?? ""
            if raw.count >= 5, !model.recognizes(raw), model.recognizes(right),
               !protectsSpelling(raw), !systemRecognizes(raw), !draft.contains(raw),
               let fix = model.correction(raw,after:left,taps:[],profile:profile,
                                          memory:useHabits ? memory:nil,next:right),
               !memory.contains(raw,fix) {
                candidate = (raw+" "+right,fix+" "+right)
            }
        }
        if let split, let raw = window.last { candidate = (raw,split) }
        guard let candidate,
              !candidate.original.split(separator:" ").contains(where:{ personal[Self.normalized(String($0))] != nil }),
              !memory.contains(candidate.original,candidate.replacement) else { return }
        phrase = (candidate.replacement,candidate.original,separator,nil)
        options = candidate.replacement.count > 12 ? [candidate.replacement] : [candidate.replacement]+Array(options.prefix(2))
    }
    private func automaticOpening(_ word:String, minimum:Int = 6) -> Bool {
        automaticInitial && field == .normal && !capsLock && !skipCorrection &&
        (minimum...14).contains(word.utf8.count) && taps.count == word.utf8.count &&
        word == typed && typed == tappedRun && typed == literalKeys &&
        word.first?.isUppercase == true && word.dropFirst().allSatisfy { $0.isLowercase && $0.isASCII }
    }
    private var canLearnRepair:Bool { useHabits && tappedSpelling }
    private var tappedSpelling:Bool {
        field == .normal && !capsLock && !skipCorrection &&
        (5...14).contains(typed.utf8.count) && typed == literalKeys && typed == tappedRun &&
        taps.count == typed.utf8.count && (typed == typed.lowercased() || automaticOpening(typed,minimum:5)) &&
        literal == typed && systemOffer == nil && systemCompletion == nil &&
        personal[Self.normalized(typed)] == nil && !protectsSpelling(typed) && !draft.contains(typed)
    }
    private func eligibleRepair(_ word:String) -> Bool {
        personal[Self.normalized(word)] == nil && !protectsSpelling(word) &&
        model?.learnableRepair(typed.lowercased(),word.lowercased()) == true
    }
    private func preferredRepair() -> String? {
        guard memory.hasRepairs, canLearnRepair,
              let pick = memory.preferredRepair(typed,among:Array(spellingOptions.dropFirst())),
              eligibleRepair(pick), !memory.contains(typed,pick) else { return nil }
        return pick
    }
    private func proposal(_ word:String, previous:String) -> String? {
        guard !protectsSpelling(word), systemOffer == nil,
              let model, personal[Self.normalized(word)] == nil, !(learnsSwipes && draft.contains(word)), !skipCorrection, !Predictor.protectedCase(word) else { return nil }
        if word == typed, let preferred = preferredRepair() { return preferred.lowercased() }
        // Keep the original grid spelling as a fallback if a boundary
        // decision produced an unknown word. The usual vetoes and Undo apply.
        if word == typed, word != literalKeys, word.count == literalKeys.count, word.count >= 3,
           !model.recognizes(word), model.recognizes(literalKeys),
           !Predictor.protectedCase(literalKeys) { return literalKeys }
        if let repair = model.apostropheRepair(word) { return repair }
        if let split = model.splitRun(word) { return split }
        let opening = automaticOpening(word)
        let tapped = field == .normal && !capsLock && (6...14).contains(word.utf8.count) &&
            word == typed && typed == literalKeys && typed == tappedRun &&
            taps.count == word.utf8.count && (opening || word == word.lowercased())
        return model.correction(word,after:opening ? "" : previous,taps:taps,profile:profile,
                                memory:useHabits ? memory:nil, tapPreview:tapped ? highlightedSpelling : nil)
    }
    // Require iOS to reject the typed spelling and accept the visible
    // alternative. Avoid asking UIKit to rank guesses on the typing path.
    private func dictionaryRepair(_ model:Predictor, previous:String) -> String? {
        if let choice = duplicateChoice, choice.automatic,
           highlightedSpelling == choice.word, literal == typed, field == .normal,
           !capsLock, !skipCorrection, systemOffer == nil, systemCompletion == nil,
           !protectsSpelling(typed), !protectsSpelling(literalKeys), !protectsSpelling(choice.word),
           !memory.contains(typed,choice.word), systemRecognizes(choice.word.lowercased()),
           !systemRecognizes(typed), !systemRecognizes(literalKeys),
           !systemRecognizes(typed.capitalized), !systemRecognizes(literalKeys.capitalized) {
            return choice.word.lowercased()
        }
        guard field == .normal, !capsLock, !skipCorrection, (5...14).contains(typed.utf8.count),
              typed == literalKeys, typed == tappedRun, taps.count == typed.utf8.count,
              typed == typed.lowercased() || automaticOpening(typed,minimum:5),
              systemOffer == nil, systemCompletion == nil, literal == typed,
              let visible = options.first(where:{ $0 != typed }) else { return nil }
        let raw = typed.lowercased(), option = visible.lowercased()
        guard !model.preservesNeighbor(raw,against:option,after:previous),
              model.spellingCandidate(raw,preview:option) ||
              (highlightedSpelling == visible && model.keySlipCandidate(
                  raw,preview:option,taps:taps,profile:profile,acceptsTitle:{
                      typed == raw && systemRecognizes(raw.capitalized)
                  })) ||
              (highlightedSpelling == visible && model.highlightedSlip(raw,preview:option,previous:previous)
                  && !systemRecognizes(raw.capitalized)),
              !protectsSpelling(typed), !protectsSpelling(visible),
              personal[Self.normalized(typed)] == nil, personal[Self.normalized(visible)] == nil,
              !draft.contains(typed), !memory.contains(typed,visible),
              !systemRecognizes(typed), systemRecognizes(option) else { return nil }
        return option
    }

    // Reuse the completions already on screen. No dictionary scan or model
    // inference runs at touch-down. A repeated phrase is a stronger cue.
    private func likelyLetter() -> (Character?,Double) {
        guard !skipCorrection, typed == literalKeys, !committed, !tappedRun.isEmpty,
              typed == tappedRun, !Predictor.protectedCase(typed) else { return (nil,0) }
        let prefix = typed.lowercased()
        if useHabits, let ending, ending.word.hasPrefix(prefix),
           let next = ending.word.dropFirst(prefix.count).first { return (next,0.085) }
        guard prefix.utf8.count >= 2 else { return (nil,0) }
        var next:Character?, votes = 0, familiar = false
        for option in options.prefix(3) {
            let word = option.lowercased()
            guard word.hasPrefix(prefix), let c = word.dropFirst(prefix.count).first,
                  Layout.centers[c] != nil else { continue }
            if let next, next != c { return (nil,0) }
            next = c
            votes += 1
            if personal[word] != nil || (useHabits && habits.frequent(word)) { familiar = true }
        }
        if familiar { return (next,0.070) }
        if votes >= 2 || (votes == 1 && prefix.utf8.count >= 4) { return (next,0.045) }
        return (nil,0)
    }

    func tapTarget(_ raw:Character, at point:Point, now:Double, grid:TapGrid? = nil) -> Character {
        guard preferences.tapAreas.adaptiveKeys, predictions, field == .normal, !symbols, !capsLock,
              let base = Layout.centers[raw], max(abs(point.x-base.x),abs(point.y-base.y)) >= 0.405,
              grid?.allowsAdaptation(point,for:raw) != false else { return raw }
        let literal = literalKeys.lowercased()+String(raw)
        if literal.count > 1 && (Predictor.shorthand.contains(literal) || personal[literal] != nil ||
                                protectsSpelling(literal)) { return raw }
        let (next,boost) = likelyLetter()
        let sample = TouchProfile.Tap(point:point,fast:now-previousTime < 0.17,origin:taps.last?.point)
        let result = profile.key(raw,tap:sample,likely:next,boost:boost)
        if result != raw, literal.count > 1, model?.recognizes(literal) == true { return raw }
        return result
    }

    func tap(_ raw: String, at point: Point? = nil, fixedTarget: Bool = false, target: Character? = nil, now: Double = ProcessInfo.processInfo.systemUptime) {
        inputClick()
        endDelete()
        if protectedInput {
            shiftTime = -.infinity
            insert(shift && !symbols ? raw.uppercased() : raw)
            if symbols && field != .numbersAndPunctuation && (raw == " " || raw == "\n") { symbols = false }
            refresh()
            return
        }
        if swipeRetry?.remaining.isEmpty == false { swipeRetry = nil }
        let automaticShift = shift && !capsLock && !shiftTime.isFinite
        shiftTime = -.infinity
        if raw == " ", preferences.doubleSpace, !field.literal, now >= lastSpace, now-lastSpace < 0.34,
           let text = context(), text == snapshot, text.last == " ", let end = text.dropLast().last,
           end.isLetter || end.isNumber || ")]’”".contains(end), canReplace() {
            lastSpace = -.infinity
            erase()
            insert(". ")
            resetWord()
            refresh()
            undo = (" ",". ","","")
            return
        }
        lastSpace = raw == " " ? now : -.infinity
        // The space or punctuation to the right belongs to the host.
        // Add an internal separator only if the user starts another word.
        if raw.first?.isLetter == true || raw.first?.isNumber == true { startFollowingWord() }
        let aligned = context() == snapshot
        if restoredSpelling != nil, aligned, let first = raw.first,
           first.isLetter || first.isNumber || first == "'" || first == "’" {
            restoredSpelling = nil
        }
        var continued = aligned && predictions && !field.literal ? reviewRows : []
        if !aligned {
            draft = .init()
            resetWord()
        } else if committed, raw.count == 1, raw.first?.isLetter == true, let text = snapshot {
            swipeBeforeTaps = previousSwipe(in:text)
        }
        if let confirmation, predictions { record(confirmation.taps,word:confirmation.word) }
        confirmation = nil
        undo = nil
        let sample = point.map { TouchProfile.Tap(point:$0,fast:now-previousTime < 0.17,origin:taps.last?.point) }
        var key = raw
        if aligned, !fixedTarget, predictions, field == .normal, !symbols, !capsLock,
           let point, let c = raw.first, raw.count == 1 {
            key = String(target ?? tapTarget(c,at:point,now:now))
        }
        previousTime = now
        // A border tap should not turn "ig" into "if" before the spelling
        // model even sees it. Only repair this session's own verified suffix.
        if raw.count == 1, raw.first?.isLetter == true, literalKeys.count < 32 {
            literalKeys += shift && !symbols ? raw.uppercased() : raw
            if predictions && (personal[literalKeys.lowercased()] != nil || (literalKeys.count > 1 && Predictor.shorthand.contains(literalKeys.lowercased()))) {
                key = raw
                let prefix = String(literalKeys.dropLast())
                if typed != prefix, typed.count == prefix.count, let text = context(),
                   text == snapshot, text.hasSuffix(typed), canReplace(), tokens(text).1 == typed {
                    for _ in typed { erase() }
                    insert(prefix)
                    typed = prefix
                }
            }
        }
        let value = shift && !symbols ? key.uppercased() : key
        // Only a complete token actually tapped in this field can reveal a
        // shortcut. Track nonletter triggers such as @@ across symbol keys.
        var run = ""
        // A remapped key ends shortcut tracking. Preserve the source
        // of the initial capital until this word ends.
        var initial = aligned && !typed.isEmpty && automaticInitial
        if predictions, field == .normal, !skipCorrection, let before = snapshot,
           aligned, key == raw, value.count == 1, value.first?.isWhitespace == false {
            if Self.startsWord(before[...]) {
                run = value
                initial = automaticShift && value != raw
            } else if !tappedRun.isEmpty, tappedRun.utf8.count + value.utf8.count <= 64,
                      before.hasSuffix(tappedRun) {
                run = tappedRun + value
                initial = automaticInitial
            }
        }
        if !continued.isEmpty {
            if [" ",".","!","?",",",";",":"].contains(value), !typed.isEmpty,
               !skipCorrection, snapshot?.hasSuffix(" "+typed) == true {
                continued.append([typed])
            } else if !(value.count == 1 && value.first?.isLetter == true) &&
                      !(committed && [".",",","!","?",":",";"].contains(value)) {
                continued = []
            }
        }
        var history = [String]()
        var completedTaps = [String]()
        var newSpelling:(String,SwipeRetry)?
        var observed:String?
        var splitOffer: String?
        var completedSwipe:PreviousSwipe?
        var priorTap, nextTap:Predictor.TapReading?
        if value.count == 1 && value.first?.isLetter == true {
            if typed.count < 32 {
                typed += value
                if let sample { taps.append(sample) }
            } else { skipCorrection = true }
        } else if raw.count == 1 && raw.first?.isNumber == true && !recent.isEmpty && typed.isEmpty && digitSuffix.count < 4 {
            // Carry an existing contraction suggestion over a short number.
            // Numbers never contribute candidate words or touch labels.
            digitSuffix += raw
        } else {
            if [" ",".",",","!","?",";",":"].contains(key), !digitSuffix.isEmpty, typed.isEmpty, !recent.isEmpty {
                history = recent+[digitSuffix]
            }
            if key.count == 1, let delimiter = key.first, Self.endsWord(delimiter),
               predictions, !skipCorrection, !typed.isEmpty, let model,
               aligned, let before = snapshot, canReplace() {
                let (previous,partial) = tokens(before)
                let prefix = before.dropLast(partial.count)
                let clean = Self.startsWord(prefix)
                let restoringApostrophe = model.apostropheRepair(typed) != nil
                // Record only a verified token we tapped ourselves. Never
                // pull earlier words from the host into the training window.
                if useHabits, !restoringApostrophe, clean, partial == typed, typed == literalKeys,
                   typed.count <= 24, typed.allSatisfy({ $0.isASCII && $0.isLetter }),
                   model.recognizes(typed) || personal[Self.normalized(typed)] != nil {
                    completedTaps = tappedPrefix+[typed]
                }
                if key == " ", clean, partial == typed, let retry = draftRetry(for:typed) { newSpelling = (typed,retry) }
                if key == " ", field == .normal, typed == tappedRun, typed.count >= 6,
                   !protectsSpelling(typed), canConfirmSpelling(typed,in:before) {
                    observed = typed
                }
                if clean && partial == typed && !Predictor.protectedCase(typed) {
                    if key != "\n" { history = recent+[typed] }
                    let proposed = proposal(typed,previous:previous)
                    let confirmed = proposed == nil ? dictionaryRepair(model,previous:previous) : nil
                    let recognized = confirmed == nil && ((!restoringApostrophe && model.recognizes(typed)) ||
                        personal[Self.normalized(typed)] != nil)
                    if recognized {
                        if key != "\n", typed == literalKeys, !field.literal {
                            completedSwipe = swipeBeforeTaps
                            priorTap = nearbyTap
                            if key == " " && !capsLock {
                                nextTap = model.neighboringTaps(typed,left:recent.last ?? "",taps:taps,profile:profile)
                            }
                        }
                        // An ambiguous boundary hit is a poor calibration label.
                        if nextTap == nil { learn(typed) }
                        learnRetypedSwipe(typed)
                    }
                    if let next = proposed ?? confirmed,
                       !memory.contains(typed,next), context() == before {
                        let corrected = format(next,upper:typed.first?.isUppercase == true)
                        if recognized || (confirmed == nil && systemRecognizes(typed)) {
                            if next.contains(" ") { splitOffer = corrected }
                        } else {
                            let original = typed
                            let samples = taps
                            if key != "\n" { history = recent + corrected.split(separator:" ").map(String.init) }
                            for _ in original { erase() }
                            insert(corrected+value)
                            if key == " " || key == "\n" { symbols = false }
                            resetWord()
                            refresh()
                            undo = (original,corrected+value,original,corrected)
                            if samples.count == corrected.count && !corrected.contains(" ") {
                                confirmation = (corrected,samples)
                            }
                            suggestPhrase(history,separator:value)
                            return
                        }
                    }
                }
            }
            resetWord()
        }
        if committed && snapshot?.last == " " && [".",",","?","!",";",":","\n"].contains(key) &&
            context() == snapshot { erase() }
        tappedRun = run
        automaticInitial = initial
        insert(value)
        if symbols && field != .numbersAndPunctuation && (key == " " || key == "\n") { symbols = false }
        // Confirm learning and refresh the bar from the same post-insert
        // document. Destructive corrections still recheck before erasing.
        let current = context()
        if let (token,retry) = newSpelling, current?.hasSuffix(retry.prefix+token+" ") == true {
            draft.teach(token,rejected:retry.rejected,trail:retry.path)
        }
        if let observed, let current, current.hasSuffix(observed+" ") {
            draft.observe(observed,before:current.dropLast(observed.count+1))
        }
        if !completedTaps.isEmpty, let current,
           current.hasSuffix(completedTaps.joined(separator:" ")+value) {
            if value == " " {
                tappedPrefix = Array(completedTaps.suffix(2))
                ending = habits.ending(after:tappedPrefix)
            }
            habits.record(completedTaps)
        }
        refresh(current)
        if !continued.isEmpty, snapshot?.hasSuffix(value) == true {
            reviewRows = Array(continued.suffix(6))
        }
        if !history.isEmpty { suggestPhrase(history,separator:value,split:splitOffer) }
        if let nextTap, snapshot?.hasSuffix(nextTap.original+" ") == true { nearbyTap = nextTap }
        if let priorTap, let word = history.last {
            suggestTapRepair(priorTap,word:word,separator:value)
        } else if let reading = nearbyTap, typed == literalKeys, !skipCorrection, typed.utf8.count >= 4 {
            suggestTapRepair(reading,word:typed,separator:"")
        }
        if let completedSwipe, let word = history.last {
            suggestAfterTaps(completedSwipe,word:word,separator:value)
        } else if let prior = swipeBeforeTaps, typed == literalKeys, !skipCorrection,
                  (3...24).contains(typed.utf8.count) {
            suggestAfterTaps(prior,word:typed,separator:"")
        }
        if value == " " { suggestLaterSwipe(swiped:false) }
    }
    func moveCursor(_ delta:Int, trackpad:Bool = false) {
        guard delta != 0 else { return }
        let impact = trackpad ? preferences.cursorImpact : nil
        var ticks = 0
        if impact != nil {
            // Count Swift Characters, including multi-scalar emoji. Never
            // request surrounding credential text for haptic feedback.
            if protectedInput { ticks = hostHasText() ? abs(delta) : 0 }
            else if delta < 0 { ticks = (snapshot ?? context())?.suffix(-delta).count ?? 0 }
            else { ticks = afterCursor().prefix(delta).count }
        }
        endSession()
        move(delta)
        if let impact { for _ in 0..<ticks { cursorFeedback(impact) } }
        refresh()
    }
    // Touch-down already gets the normal UIKit key impact. Every later
    // step gets one impact, even when it needs several proxy calls.
    func beginDelete() {
        endDelete()
        if let remaining = initialDelete() {
            deletePress = DeletePress(firstRemainder:remaining)
        }
    }

    func endDelete() { deletePress = nil }

    // Returns the delay until the next step. Never catch up missed ticks.
    func repeatDelete() -> Int? {
        guard var press = deletePress, press.dragSteps == 0,
              let before = context(), (protectedInput || before == snapshot), !before.isEmpty else { endDelete(); return nil }
        let step = Editing.deleteRepeat(press.repeats,literal:field.literal)
        let count = Editing.repeatCount(before,words:step.words)
        press.repeats += 1
        deletePress = press
        guard removeSuffix(count,from:before,continuing:true,feedback:true) else { endDelete(); return nil }
        return step.interval
    }

    func dragDelete(steps:Int) {
        while var press = deletePress, press.dragSteps < steps {
            guard let before = context(), (protectedInput || before == snapshot), !before.isEmpty else { endDelete(); return }
            // The first drag threshold includes the character already erased
            // on touch-down, even when it was a complete one-letter word.
            let count = press.dragSteps == 0 && press.repeats == 0
                ? press.firstRemainder : Editing.deletionCount(before)
            press.dragSteps += 1
            deletePress = press
            if count > 0 && !removeSuffix(count,from:before,continuing:true,feedback:true) {
                endDelete()
                return
            }
        }
    }

    func deleteWord(continuing:Bool = false) {
        guard let before = context() else { return }
        removeSuffix(Editing.deletionCount(before),from:before,continuing:continuing,feedback:true)
    }

    func backspace() {
        endDelete()
        _ = initialDelete()
    }

    // One semantic edit per press. A drag counts an entire swipe or
    // correction as its first step. Repeat ticks always erase normally.
    private func initialDelete() -> Int? {
        inputClick()
        guard let before = context(), !before.isEmpty else {
            // A selection hides the prefix. Let the host delete it atomically.
            lastSpace = -.infinity
            resetWord()
            erase()
            refresh()
            return nil
        }
        var count = 1
        if before == snapshot, !field.literal {
            // A spelling or phrase edit is reversible even if it can't
            // teach a rejection. Other Undo actions have no edit label.
            if deleteRestoresEdit, undoLast(fromDelete:true) { return 0 }
            if justSwiped, committed, !replacing.isEmpty, before.hasSuffix(replacing), canReplace() {
                count = replacing.count
            }
        }
        let remainder = max(0,Editing.deletionCount(before)-count)
        return removeSuffix(count,from:before,continuing:false,feedback:false) ? remainder : nil
    }

    @discardableResult private func removeSuffix(_ count:Int, from before:String,
                                                  continuing:Bool, feedback:Bool) -> Bool {
        guard count > 0, count <= before.count else { return false }
        if feedback {
            inputClick()
            if preferences.haptics { deleteFeedback() }
        }
        if protectedInput {
            // Consult the prefix only for the duration of this deletion.
            for _ in 0..<count { erase() }
            refresh()
            return true
        }
        lastSpace = -.infinity
        draft.discardPending()
        let removed = String(before.suffix(count))
        let expected = String(before.dropLast(count))
        let prior = continuing && before == snapshot && undo?.replacement == "" ? undo?.original ?? "" : ""

        // Keep a swipe eligible for retyping across character deletions.
        // Stop if the user goes past its beginning or moves the cursor.
        var retry = before == snapshot ? swipeRetry : nil
        if committed, before == snapshot, before.hasSuffix(replacing),
           let rejected = strokeWinner, lastPath.count == 24, learnsSwipes, canReplace() {
            retry = SwipeRetry(path:lastPath,rejected:rejected,key:swipeMemoryKey ?? rejected,words:swipePrefix,
                               prefix:String(before.dropLast(replacing.count).suffix(32)),remaining:replacing)
        }
        let retainPrefix = !draft.isEmpty && learnsSwipes && !committed && before == snapshot &&
            typed == literalKeys && count < replacing.count && replacing == editedDraftPrefix + typed
        let remainder = retainPrefix ? String(replacing.dropLast(count)) : ""
        let retainRun = !committed && predictions && field == .normal && before == snapshot &&
            count < tappedRun.count && before.hasSuffix(tappedRun)
        let run = retainRun ? String(tappedRun.dropLast(count)) : ""
        // Keep the surviving contacts only when the whole token came from
        // our taps. A host prefix, rejected edit or remapped key is ambiguous.
        let retainWord = retainRun && !skipCorrection && !capsLock &&
            typed == tappedRun && typed == literalKeys && typed == replacing &&
            !Predictor.protectedCase(typed) && (taps.isEmpty || taps.count == typed.count)
        let remainingTaps = retainWord ? Array(taps.dropLast(count)) : []
        let initial = automaticInitial
        if restoredSpelling != nil, before == snapshot { restoredSpelling = nil }
        resetWord()
        for _ in removed { erase() }
        if (retainPrefix || retainRun) && context() == expected {
            if retainWord {
                typed = run
                literalKeys = run
                taps = remainingTaps
            } else {
                editedDraftPrefix = remainder
            }
            tappedRun = run
            automaticInitial = initial
        }
        refresh()
        guard let snapshot, snapshot == expected || (!expected.isEmpty && snapshot.hasSuffix(expected)) else { return false }
        if !field.literal { undo = (removed+prior,"","","") }
        if var retry, retry.remaining.hasSuffix(removed) {
            retry.remaining.removeLast(count)
            if retry.remaining.isEmpty && !draft.isEmpty { draft.forget(retry.rejected) }
            if snapshot.hasSuffix(retry.prefix+retry.remaining) { swipeRetry = retry }
        }
        return true
    }
    var canUndo: Bool { undo != nil }
    var deleteRestoresEdit:Bool { undo?.edit.isEmpty == false }
    private func reject(_ original:String, correction:String) {
        memory.recordRepair(original,as:nil)
        memory.remember(original,correction)
    }
    @discardableResult func undoLast() -> Bool { undoLast(fromDelete:false) }
    private func undoLast(fromDelete:Bool) -> Bool {
        guard let old = undo, let current = context(), let snapshot, current == snapshot else { return false }
        if sentenceUndo {
            guard permitsSentence, sentenceDocumentIsCurrent(), localSelection()?.isEmpty != false,
                  afterCursor().isEmpty, current.utf8.elementsEqual(snapshot.utf8) else { return false }
        }
        if let suffix = selectionUndoSuffix {
            // A selection can include the space immediately before another
            // word. Only this undo may cross that already verified boundary.
            guard current.utf8.elementsEqual(snapshot.utf8), current.hasSuffix(old.replacement),
                  afterCursor().utf8.elementsEqual(suffix.utf8),
                  old.replacement.last == " " || canReplace() else { return false }
        } else if !old.replacement.isEmpty && !(current.hasSuffix(old.replacement) && canReplace()) {
            return false
        }
        lastSpace = -.infinity
        if let priorSwipeMemory { memory.restoreSwipes(from:priorSwipeMemory) }
        for _ in old.replacement { erase() }
        if !old.original.isEmpty { insert(old.original) }
        resetWord()
        if !old.from.isEmpty {
            if fromDelete, old.from == old.original,
               model?.canRetryErasedSwap(old.original,correction:old.edit) == true {
                restoredSpelling = (old.original,old.edit)
            } else {
                reject(old.from,correction:old.edit)
            }
        }
        skipCorrection = true
        refresh()
        return true
    }
    // A spelling outside the dictionary must be literal, fully retyped
    // and still present in this field. It never enters EditMemory.
    private func draftRetry(for word:String) -> SwipeRetry? {
        guard let retry = swipeRetry, retry.remaining.isEmpty, learnsSwipes,
              !skipCorrection, !capsLock, word == typed, typed == literalKeys,
              personal[Self.normalized(word)] == nil, model?.recognizes(word) == false,
              let text = context(), text == snapshot, text.hasSuffix(retry.prefix+word),
              tokens(text).1 == word, canReplace() else { return nil }
        return retry
    }
    private func canConfirmSpelling(_ word:String,in text:String) -> Bool {
        guard learnsSwipes, useHabits, !capsLock, !skipCorrection, swipeRetry == nil,
              word == typed, word == literalKeys, Predictor.DraftSwipes.eligible(word),
              personal[word.lowercased()] == nil, model?.recognizes(word) == false,
              text.hasSuffix(word), canReplace() else { return false }
        return text.dropLast(word.count).last.map { $0.isWhitespace || $0 == "(" } ?? true
    }
    private func learnRetypedSwipe(_ word:String) {
        guard let retry = swipeRetry, retry.remaining.isEmpty, learnsSwipes, canReplace(),
              let text = context(), text == snapshot, text.hasSuffix(retry.prefix+typed),
              (2...24).contains(word.count), word.allSatisfy({ $0.isLetter || $0 == "'" }),
              let model, model.recognizes(word) || personal[Self.normalized(word)] != nil else { return }
        let target = Predictor.sample(Layout.path(word.lowercased()))
        guard target.count == 24 else { return }
        // Deleting a word to start an unrelated thought is not a correction.
        let error = zip(retry.path,target).reduce(0.0) { $0+$1.0.distance($1.1) }
        guard error/24 < 1.25 else { return }
        if Self.sameGesture(retry.rejected,word) {
            memory.rememberSwipe(retry.key,as:word,prefix:retry.words)
        } else {
            memory.teachSwipe(retry.path,from:retry.rejected,to:word,prefix:retry.words)
        }
    }
    // Use the same boundary for the one- and two-word language models.
    // A previous sentence must not bias the first stroke of the next one.
    // Read at most two words, counting the active partial against the
    // same 96-character document window. Punctuation ends the phrase.
    static func swipeContext(_ text:String, dropping:Int = 0) -> [String] {
        guard (0..<96).contains(dropping),
              var end = text.index(text.endIndex,offsetBy:-dropping,limitedBy:text.startIndex) else { return [] }
        var start = end
        var words = [String]()
        for _ in dropping..<96 {
            guard start > text.startIndex else { break }
            let prior = text.index(before:start)
            let c = text[prior]
            if c == " " {
                if start < end {
                    words.append(normalized(String(text[start..<end])))
                    if words.count == 2 { return words.reversed() }
                }
                end = prior
            } else if !c.isLetter && c != "'" && c != "’" { break }
            start = prior
        }
        if start < end { words.append(normalized(String(text[start..<end]))) }
        return words.reversed()
    }

    // A second comma can end a parenthetical after a plural subject.
    // Keep "they, like us, were" distinct from "hey, we're". The marker
    // belongs only to the repair comparison, never the learning history.
    private static func repairContext(_ text:String, word:String) -> [String] {
        if word.lowercased() == "were" {
            let clause = text.reversed().drop(while:{ $0 == " " })
            if clause.first == ",",
               clause.dropFirst().prefix(while:{ !".!?\n".contains($0) }).contains(",") { return [","] }
        }
        return swipeContext(text)
    }

    // Associate feedback only with words Ducking entered in this session.
    // Host text can inform a prediction without becoming a training example.
    private func authoredPrefix(_ text:String,context:[String]) -> [String]? {
        guard learnsSwipes, text == snapshot else { return nil }
        guard !context.isEmpty else { return [] }
        let recent = committed ? recentSwipes.suffix(2).compactMap { $0.first } : tappedPrefix
        guard !recent.isEmpty, text.hasSuffix(recent.joined(separator:" ")+" ") else { return nil }
        let normalized = recent.map(Self.normalized)
        guard context.suffix(normalized.count).elementsEqual(normalized) else { return nil }
        return normalized
    }
    // Preserve only the previous swipe's alternatives during the next
    // tapped word. The caller must still verify the editable suffix.
    private func previousSwipe(in text:String) -> PreviousSwipe? {
        guard predictions, !field.literal, committed, !hasDraftChoice, snapshot == text, lastPath.count == 24,
              let old = recentSwipes.last?.first, replacing == old+" ", text.hasSuffix(replacing),
              personal[Self.normalized(old)] == nil, options.count > 1,
              swipeMemoryKey == nil || swipeMemoryKey?.lowercased() == old.lowercased(), canReplace() else { return nil }
        // The top suggestion can be a repair of an earlier phrase.
        // Use the word actually inserted, never that label.
        return PreviousSwipe(path:lastPath,word:old,alternatives:Array(options.dropFirst()),
                             prefix:Self.repairContext(String(text.suffix(96).dropLast(replacing.count)),word:old),
                             authored:swipePrefix)
    }
    private func repair(_ prior:PreviousSwipe, next:String, separator:String, tapped:Bool = false) -> PhraseEdit? {
        guard let better = model?.reconsider(prior.path,alternatives:[prior.word]+prior.alternatives,
                                             next:next,previous:prior.left,
                                             input:tapped ? (separator.isEmpty ? .typing : .completed) : .swipe,
                                             before:prior.prefix.dropLast().last ?? "") else { return nil }
        let original = prior.word+" "+next, replacement = better+" "+next
        var lesson: SwipeLesson?
        if learnsSwipes, let prefix = prior.authored, !Self.sameGesture(prior.word,better) {
            lesson = SwipeLesson(path:prior.path,prefix:prefix,rejected:prior.word,accepted:better)
        }
        return (replacement,original,separator,lesson)
    }
    private func suggestAfterTaps(_ prior:PreviousSwipe, word:String, separator:String) {
        guard phrase == nil, predictions, !field.literal, !capsLock,
              !Predictor.protectedCase(word), personal[Self.normalized(word)] == nil,
              !Predictor.shorthand.contains(Self.normalized(word)),
              let snapshot, snapshot.hasSuffix(prior.word+" "+word+separator),
              model?.recognizes(word) == true,
              let edit = repair(prior,next:word,separator:separator,tapped:true),
              !memory.contains(edit.original,edit.label), canReplace() else { return }
        phrase = edit
        options = [edit.label]+Array(options.prefix(2))
    }

    private func suggestTapRepair(_ reading:Predictor.TapReading, word:String,
                                  separator:String, swiped:Bool = false) {
        guard phrase == nil, predictions, !field.literal, !capsLock,
              let snapshot, canReplace() else { return }
        let original = reading.original+" "+word
        guard snapshot.hasSuffix(original+separator),
              let better = model?.reconsiderTap(reading,next:word,partial:separator.isEmpty) else { return }
        let label = better+" "+word
        guard !memory.contains(original,label) else { return }
        phrase = (label,original,separator,nil)
        options = [label]+Array(swiped ? options.dropFirst().prefix(2) : options.prefix(2))
    }

    // Look one word ahead only at an insertion boundary. Keep punctuation,
    // identifiers and the next sentence out of the language model.
    private static func nextWord(left:String, right:String) -> String? {
        guard !right.isEmpty, left.last?.isLetter != true || right.first == " " else { return nil }
        let suffix = right.drop(while:{ $0 == " " })
        let word = suffix.prefix(while:{ $0.isLetter })
        guard (2...22).contains(word.count), word.allSatisfy({ $0.isASCII && $0.isLowercase }),
              word.count < suffix.count || right.count < 32 else { return nil }
        if let end = suffix.dropFirst(word.count).first {
            guard end.isWhitespace || ".,!?;:)".contains(end) else { return nil }
            if end == ".", suffix.dropFirst(word.count+1).first?.isLetter == true { return nil }
        }
        return String(word)
    }

    private var deferredSpace: Bool { committed && !replacing.isEmpty && replacing.last != " " }

    func swipe(_ points: [Point], fallback: String) {
        guard !protectedInput else { return }
        if deferSwipeSpace { startFollowingWord() }
        lastSpace = -.infinity
        let current = context()
        let text = current ?? ""
        let right = current != nil && predictions && field == .normal ? afterCursor() : ""
        let separated = right.first.map { $0.isWhitespace || ".,!?:;)]}”".contains($0) } ?? false
        cancelReview()
        if text != snapshot || !learnsSwipes { draft = .init() }
        if text != snapshot || !predictions || field.literal { reviewRows.removeAll() }
        if !reviewRows.isEmpty, !typed.isEmpty {
            if !skipCorrection && text.hasSuffix(" "+typed) { reviewRows.append([typed]) }
            else { reviewRows.removeAll() }
        }
        if text != snapshot || !predictions || !committed { recentSwipes.removeAll() }
        var close = 1
        let prefix = predictions && !field.literal ? Self.swipeContext(text) : []
        let authored = authoredPrefix(text,context:prefix)
        let prior = separated ? nil : previousSwipe(in:text)
        let tapped = !separated && text == snapshot && typed.isEmpty ? nearbyTap : nil
        resetWord()
        let prev = prefix.last ?? ""
        let adjusted = predictions ? profile.normalizeSwipe(points) : points
        guard let model else { tap(fallback); return }
        let matches = model.swipe(adjusted,after:prev,memory:learnsSwipes ? memory : nil,
                                  preferCommon:preferences.preferCommon,
                                  habits:useHabits ? habits : nil,phrasePrefix:prefix,
                                  closeMatches:{ close = $0 })
        lastPath = Predictor.sample(adjusted)
        var candidates = matches.map { format($0,upper:shift) }
        var preferredSpelling = false
        if learnsSwipes {
            if let key = matches.first {
                if let preferred = memory.preferredSwipe(key,among:matches,prefix:prefix) {
                    candidates.swapAt(0,preferred)
                    preferredSpelling = true
                }
                swipeMemoryKey = key
            }
            if !draft.isEmpty, !capsLock, canReplace(),
               !candidates.contains(where:{ personal[Self.normalized($0)] != nil }) {
                candidates = draft.rank(candidates,points:adjusted,trail:lastPath,model:model).map { format($0,upper:shift) }
                hasDraftChoice = candidates.contains(where:draft.contains)
            }
            swipePrefix = authored
            strokeWinner = candidates.first
        }
        // Use the same on-device comparison that normally waits for the
        // next word. An existing suffix can inform this insertion, never
        // become a gesture label or teach an unconditional spelling.
        if !right.isEmpty, !capsLock, !hasDraftChoice, !preferredSpelling,
           let original = matches.first, candidates.count > 1,
           let next = Self.nextWord(left:text,right:right),
           !useHabits || !habits.frequent(original.lowercased()),
           !learnsSwipes || memory.matchingSwipes(lastPath,prefix:prefix).isEmpty,
           let choice = model.insertionChoice(lastPath,alternatives:matches,
                                              prefix:Self.repairContext(text,word:original),next:next),
           !memory.contains(original+" "+next,choice+" "+next) {
            let word = format(choice,upper:shift)
            candidates.removeAll { $0 == word }
            candidates.insert(word,at:0)
            candidates = Array(candidates.prefix(3))
            swipeMemoryKey = nil
            strokeWinner = nil
            swipePrefix = nil
        }
        guard let first = candidates.first else { tap(fallback); return }
        let separator = deferSwipeSpace || separated ? "" : " "
        if let prior, !hasDraftChoice {
            if let edit = repair(prior,next:candidates[0],separator:separator) {
                if !memory.contains(edit.original,edit.label) { phrase = edit }
            } else if learnsSwipes, useHabits,
               let prefix = prior.authored, prefix.last == prior.left {
                memory.confirmSwipe(prior.path,winner:prior.word,alternatives:prior.alternatives,prefix:prefix) {
                    model.confirms(prior.word,over:$0,previous:prior.left,next:candidates[0])
                }
            }
        }
        if text.last?.isLetter == true { insert(" ") }
        commit(first,space:!separator.isEmpty)
        justSwiped = true
        if hasDraftChoice || separated {
            reviewRows.removeAll()
            recentSwipes.removeAll()
            options = candidates
            return
        }
        if predictions && !field.literal {
            let winner = Self.normalized(candidates[0])
            let protect = personal[winner] != nil || Predictor.shorthand.contains(winner) ||
                candidates[0].dropFirst().contains(where:{ $0.isUppercase }) || winner != matches[0].lowercased()
            let row = Array(candidates.prefix(protect ? 1 : max(1,close)))
            recentSwipes.append(row)
            let review = protect ? row : model.reviewChoices(candidates,close:close)
            if !reviewRows.isEmpty || review.count > 1 {
                reviewRows.append(review)
                if reviewRows.count > 6 { reviewRows.removeFirst(reviewRows.count-6) }
            }
            if recentSwipes.count > 6 { recentSwipes.removeFirst() }
        }
        options = candidates
        if let phrase { options[0] = phrase.label }
        if let tapped { suggestTapRepair(tapped,word:candidates[0],separator:separator,swiped:true) }
        suggestLaterSwipe(swiped:true)
    }
    // Repeated letters and punctuation can yield identical swipe paths.
    // A correction of an unrelated path should never redirect future swipes.
    private static func sameGesture(_ a:String,_ b:String) -> Bool {
        func shape(_ word:String) -> [Point] {
            Layout.path(word.lowercased()).reduce(into:[Point]()) { path, point in
                if path.last != point { path.append(point) }
            }
        }
        return shape(a) == shape(b)
    }
    private func commit(_ word: String, space:Bool = true) {
        replacing = word+(space ? " " : "")
        insert(replacing)
        snapshot = context()
        committed = true
        // With deferred spacing the next letter still starts a new word.
        shift = capsLock || capitalization.shiftsAfterWord
    }
    var emojiSuggestion: EmojiSuggestion? {
        guard preferences.emojiSuggestions, predictions, field == .normal,
              let snapshot else { return nil }
        return EmojiSuggestion(snapshot,committed:committed)
    }
    // Only an explicit snippet choice replaces its verified slash trigger.
    // Actions never submit the field or teach the spelling model.
    struct InlineAction:Equatable {
        let label, suffix:String
        var trigger = ""
    }
    @Published private(set) var inlineActions = [InlineAction]()
    private func availableActions(_ current:String?) -> [InlineAction] {
        guard let text = current else { return [] }
        switch field {
        case .email, .url:
            let choices = Self.addressActions(text,email:field == .email)
            return choices.isEmpty || !afterCursor().isEmpty ? [] : choices
        case .normal:
            guard predictions, !protectedInput else { return [] }
            if text.last == "=", let answer = Self.calculation(text), afterCursor().isEmpty {
                return [InlineAction(label:answer,suffix:answer)]
            }
            guard !preferences.snippets.isEmpty,
                  let slash = text.suffix(17).lastIndex(of:"/"),
                  slash == text.startIndex || text[text.index(before:slash)].isWhitespace else { return [] }
            let trigger = String(text[slash...])
            let prefix = trigger.dropFirst().lowercased()
            guard prefix.allSatisfy({ $0.isLetter || $0.isNumber }),
                  afterCursor().isEmpty, canReplace() else { return [] }
            return preferences.snippets.lazy.filter {
                prefix.isEmpty || $0.prefix(16).lowercased().hasPrefix(prefix)
            }.prefix(3).map {
                InlineAction(label:String($0.prefix(40)),suffix:$0,trigger:trigger)
            }
        default: return []
        }
    }
    func perform(_ action:InlineAction) {
        guard context() == snapshot, availableActions(snapshot).contains(action) else { return }
        if !action.trigger.isEmpty {
            guard permitsTextTools, canReplace() else { return }
            endSession()
            for _ in action.trigger { erase() }
            insert(action.suffix)
            refresh()
            undo = (action.trigger,action.suffix,"","")
        } else {
            insertVerbatim(action.suffix)
        }
    }

    // A hold may finish after focus moves. Treat each choice like a
    // literal key, including on a protected email login. Never inspect
    // login text to infer a suffix or feed it to the prediction engine.
    func addressKey(_ ending:AddressEnding?,session:UInt) {
        guard session == addressSession, emailKeys || field == .url || webKeys,
              !protectedInput || autoFillPurpose == .emailLogin else { return }
        inputClick()
        let value = ending?.label ?? "."
        if protectedInput {
            endDelete()
            shiftTime = -.infinity
            insert(value)
            refresh()
        } else {
            let hasDot = ending != nil && context()?.last == "."
            insertVerbatim(hasDot ? String(value.dropFirst()) : value)
        }
    }

    private static let domainEndings:[String] = {
        var values = [".com",".org",".net",".edu",".io",".co",".dev",".app",".ai"]
        if !values.contains(AddressEnding.local) { values.append(AddressEnding.local) }
        return values
    }()

    private static func addressActions(_ text:String,email:Bool) -> [InlineAction] {
        guard !text.contains(where: \.isWhitespace) else { return [] }
        var host = text.lowercased()[...]
        if email {
            guard let at = host.firstIndex(of:"@"), at != host.startIndex else { return [] }
            host = host[host.index(after:at)...]
        } else {
            if host.isEmpty {
                return ["https://","www."].map { InlineAction(label:$0,suffix:$0) }
            }
            for prefix in ["https://","http://","www."] where host.hasPrefix(prefix) {
                host = host.dropFirst(prefix.count)
            }
        }
        guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }),
              !host.hasPrefix("."), !host.contains("..") else { return [] }
        if email && !host.contains(".") {
            let providers = ["gmail.com","icloud.com","outlook.com","yahoo.com","hotmail.com","proton.me"]
            let matches = providers.filter { $0.hasPrefix(host) }
            if !matches.isEmpty {
                return matches.prefix(3).map { InlineAction(label:$0,suffix:String($0.dropFirst(host.count))) }
            }
        }
        guard !host.isEmpty else { return [] }
        let partial = host.lastIndex(of:".").map { String(host[$0...]) } ?? ""
        guard !domainEndings.contains(partial) || partial == ".co" else { return [] }
        return domainEndings.filter { $0 != partial && $0.hasPrefix(partial) }.prefix(3).map {
            InlineAction(label:$0,suffix:String($0.dropFirst(partial.count)))
        }
    }

    // Evaluate only a short standalone line ending in "=". Keep a running
    // product for precedence and decline any inexact decimal operation.
    private static func calculation(_ text:String) -> String? {
        let tail = text.dropLast().suffix(37)
        let start = tail.lastIndex(where:\.isNewline).map { tail.index(after:$0) } ?? tail.startIndex
        var line = tail[start...]
        guard line.count <= 36 else { return nil }
        let locale = Locale(identifier:"en_US_POSIX")
        func number() -> Decimal? {
            let end = line.firstIndex { "+-×*/÷".contains($0) } ?? line.endIndex
            let s = line[..<end].trimmingCharacters(in:.whitespaces)
            line = line[end...]
            guard !s.isEmpty, s.count <= 12, s.first != ".", s.last != ".",
                  s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
                  s.filter({ $0 == "." }).count <= 1 else { return nil }
            return Decimal(string:s,locale:locale)
        }
        guard var term = number(), !line.isEmpty else { return nil }
        var total = Decimal.zero
        while let op = line.popFirst() {
            guard var rhs = number() else { return nil }
            var next = Decimal.zero
            switch op {
            case "+","-":
                guard NSDecimalAdd(&next,&total,&term,.plain) == .noError else { return nil }
                total = next
                term = op == "-" ? -rhs : rhs
            case "×","*":
                guard NSDecimalMultiply(&next,&term,&rhs,.plain) == .noError else { return nil }
                term = next
            default:
                guard rhs != 0, NSDecimalDivide(&next,&term,&rhs,.plain) == .noError else { return nil }
                term = next
            }
        }
        var value = Decimal.zero
        guard NSDecimalAdd(&value,&total,&term,.plain) == .noError else { return nil }
        let answer = NSDecimalNumber(decimal:value).stringValue
        return answer.count <= 14 ? answer : nil
    }

    // A paste or snippet is a single literal insertion. Do not send it
    // through correction, swipe learning or the typed word history.
    func insertVerbatim(_ text:String) {
        guard permitsTextTools, !text.isEmpty else { return }
        endSession()
        insert(text)
        refresh()
    }

    func chooseEmoji(_ suggestion: EmojiSuggestion) {
        guard suggestion == emojiSuggestion, let text = context(), text == snapshot,
              text.hasSuffix(suggestion.suffix), canReplace() else { return }
        let replacement = suggestion.emoji + (committed && !deferredSpace ? " " : "")
        lastSpace = -.infinity
        resetWord()
        for _ in suggestion.suffix { erase() }
        insert(replacement)
        refresh()
        undo = (suggestion.suffix,replacement,"","")
    }
    func choose(_ word: String) {
        lastSpace = -.infinity
        if let completion = visibleCompletion, word == completion.label {
            guard predictions, field == .normal, let current = context(), current == snapshot,
                  canReplace(), afterCursor().isEmpty else { return }
            resetWord()
            insert(completion.suffix)
            refresh()
            undo = ("",completion.suffix,"",word)
            return
        }
        if let phrase, phrase.label == word {
            let suffix = phrase.original+phrase.separator
            guard predictions, !field.literal, let text = context(), text == snapshot, text.hasSuffix(suffix), canReplace() else {
                resetWord()
                refresh()
                return
            }
            for _ in suffix { erase() }
            // Like a word completion, accepting before Space appends one.
            // Undo restores the exact original, including an absent separator.
            let replacement = word+(phrase.separator.isEmpty ? " " : phrase.separator)
            insert(replacement)
            resetWord()
            refresh()
            undo = (suffix,replacement,phrase.original,word)
            if let lesson = phrase.lesson, learnsSwipes, snapshot?.hasSuffix(replacement) == true {
                priorSwipeMemory = memory
                memory.teachSwipe(lesson.path,from:lesson.rejected,to:lesson.accepted,prefix:lesson.prefix)
            }
            return
        }
        guard !word.contains(" ") || (!committed && options.contains(word)) else { return }
        let suffix = replacing
        guard let text = context(), text == snapshot, suffix.isEmpty || text.hasSuffix(suffix) else {
            refresh()
            return
        }
        // Confirming the current swipe should never erase and reinsert it.
        if committed, suffix == word+" " || suffix == word {
            if !hasDraftChoice, learnsSwipes, let swipePrefix, word == strokeWinner, canReplace() {
                memory.confirmSwipe(lastPath,winner:word,alternatives:Array(options.dropFirst()),prefix:swipePrefix) { _ in true }
            }
            if deferredSpace { options = []; return }
            resetWord()
            refresh()
            return
        }
        if !committed, suffix.isEmpty, word.contains(" "), options.contains(word) {
            guard canReplace() else { return }
            resetWord()
            let addition = word+" "
            insert(addition)
            refresh()
            undo = ("",addition,"","")
            return
        }
        if committed, hasDraftChoice, let winner = strokeWinner, options.contains(word), winner != word {
            if draft.contains(winner) { draft.forget(winner) }
            // Choosing the offered name adds a real gesture to the
            // spelling. Keep this correction in the same draft only.
            if learnsSwipes, draft.contains(word), canReplace() {
                draft.teach(word,rejected:winner,trail:lastPath)
            }
        }
        if committed, !hasDraftChoice, learnsSwipes, let key = swipeMemoryKey,
           let winner = strokeWinner, winner != word, options.contains(word), !word.contains(" ") {
            if Self.sameGesture(key,word) {
                memory.rememberSwipe(key,as:word,prefix:swipePrefix)
            } else {
                memory.teachSwipe(lastPath,from:winner,to:word,prefix:swipePrefix)
            }
        }
        let shortRepair = !committed && !skipCorrection && suffix == typed && typed == literalKeys &&
            options.contains(word) && model?.twoKeyAlternative(typed,word) == true
        let shortKey = shortRepair ? shortChoiceKey : nil
        let retry = !committed && word == suffix ? draftRetry(for:word) : nil
        let confirm = !committed && word == literal && canConfirmSpelling(word,in:text)
        let tracked = !committed && suffix == typed && canLearnRepair
        // A quoted spelling can both confirm a temporary draft word and
        // decline a correction. Remember the latter only after insertion.
        var declined:String?
        if retry == nil && suffix == typed && !committed {
            if suffix == word {
                let previous = tokens(text).0
                let proposed = proposal(typed,previous:previous)
                if let proposed {
                    if !confirm || (highlightedSpelling?.lowercased() == proposed.lowercased() && !systemRecognizes(typed)) {
                        declined = proposed
                    }
                } else {
                    declined = model.flatMap { dictionaryRepair($0,previous:previous) }
                }
            }
            if !confirm {
                learnRetypedSwipe(word)
                // A deliberate swap or missed key is not a calibration sample.
                if !shortRepair { learn(word) }
            }
        }
        if !committed && word == suffix {
            resetWord()
            insert(" ")
            snapshot = context()
            replacing = word+" "
            if let retry, snapshot?.hasSuffix(retry.prefix+replacing) == true {
                draft.teach(word,rejected:retry.rejected,trail:retry.path)
            } else if snapshot?.hasSuffix(String(text.suffix(32))+" ") == true {
                if tracked { memory.recordRepair(suffix,as:nil) }
                if let declined { memory.remember(suffix,declined) }
                if confirm { draft.confirm(word) }
            }
            committed = true
            shift = capsLock || capitalization.shiftsAfterWord
            options = []
            return
        }
        let picked = !committed && !skipCorrection && suffix == typed && options.contains(word)
        let contraction = picked && typed == literalKeys && model?.contractionOption(typed) == word
        // A correction selected from the bar can displace a valid rare
        // word. Keep Delete reversible independently of learning. Prefix
        // completions and arbitrary next-word picks remain ordinary text.
        let spellingPick = picked && tappedSpelling && spellingOptions.dropFirst().contains(word) &&
            eligibleRepair(word)
        let duplicatePick = picked && duplicateChoice?.word == word
        let vote = tracked && spellingPick && !systemRecognizes(typed)
        let teachTypo = useHabits && picked && !duplicatePick && !contraction && !vote &&
            typed.count >= 5 && typed == typed.lowercased() &&
            !word.lowercased().hasPrefix(typed) && model?.recognizes(typed) == false &&
            model?.tapCandidates(typed,previous:tokens(text).0,taps:taps,profile:profile)
                .contains(where: { $0.0 == word.lowercased() }) == true
        let swipeAlternative = justSwiped
        let addSpace = !deferredSpace
        if restoredSpelling?.original == suffix, word != suffix { restoredSpelling = nil }
        resetWord()
        for _ in suffix { erase() }
        lastPath = []
        commit(word,space:addSpace)
        if tracked, picked, snapshot?.hasSuffix(replacing) == true {
            memory.recordRepair(suffix,as:vote ? word : nil)
        }
        if contraction || shortRepair || spellingPick || duplicatePick, snapshot?.hasSuffix(replacing) == true {
            let rejection = contraction || shortRepair || vote ? (shortKey ?? suffix) : ""
            undo = (suffix,replacing,rejection,word)
            if let key = shortKey, !memory.contains(key,word) {
                let tag = memory.contains("seen:"+key,word) ? "accepted:" : "seen:"
                memory.remember(tag+key,word)
            }
        }
        if useHabits, teachTypo || contraction, snapshot?.hasSuffix(replacing) == true,
           !memory.contains(suffix,word) {
            let key = memory.contains("seen:"+suffix,word) ? "accepted:" : "seen:"
            memory.remember(key+suffix,word)
        }
        justSwiped = swipeAlternative
        options = []
    }

    var canReview: Bool {
        predictions && !field.literal && snapshot.flatMap(SentenceReview.snippet) != nil
    }
    func cancelReview() {
        request?.cancel()
        request = nil
        if reviewing { reviewing = false }
        if reviewError { reviewError = false }
        if review != nil { review = nil }
    }
    // Earlier swipes remain suggestions only. Prefer a closer repair
    // and never repeat one that already had enough evidence a word ago.
    private func suggestLaterSwipe(swiped:Bool) {
        guard phrase == nil, reviewRows.count >= 3, predictions, !field.literal, !capsLock,
              reviewRows.suffix(4).dropLast(2).contains(where:{ $0.count > 1 }),
              canReplace(), let snapshot, let model, snapshot == context() else { return }
        let separator = swiped && deferredSpace ? "" : " "
        for count in 3...min(4,reviewRows.count) {
            let tail = reviewRows.suffix(count)
            guard let row = tail.first, row.count > 1, !protectsSpelling(row[0]) else { continue }
            let words = tail.map { $0[0] }
            let original = words.joined(separator:" ")
            guard original.count <= 32, snapshot.hasSuffix(original+separator) else { continue }
            let before = String(snapshot.suffix(96).dropLast(original.count+separator.count))
            let left = Self.swipeContext(before)
            let label:String
            if count == 3 {
                guard let best = model.readings([row,[words[1]],[words[2]]],prefix:left).first,
                      best.gain > 0.75,
                      let checked = SentenceReview.checked(best.text,source:original,dictionary:Set(personal.keys))
                else { continue }
                label = checked
            } else {
                guard let value = model.lateReading(row,left:left,right:Array(words.dropFirst())),
                      !draft.contains(row[0]), !useHabits || !habits.frequent(row[0].lowercased()),
                      (model.readings([row,[words[1]],[words[2]]],prefix:left).first?.gain ?? 0) <= 0.75
                else { continue }
                // Rejected shorter forms still apply when the suffix grows.
                let edits = value.split(separator:" ")
                guard !(2..<count).contains(where:{ size in
                    memory.contains(words.prefix(size).joined(separator:" "),edits.prefix(size).joined(separator:" "))
                }) else { continue }
                label = value
            }
            guard !memory.contains(original,label) else { continue }
            phrase = (label,original,separator,nil)
            options = [label]+Array(swiped ? options.dropFirst().prefix(2) : options.prefix(2))
            return
        }
    }

    // Review only this keyboard's still-verifiable suffix. Tapped words
    // are locked context, including a last word without a trailing space.
    private func reviewInput(_ source:String) -> (rows:[[String]],prefix:String,ending:String)? {
        guard predictions, !field.literal, !reviewRows.isEmpty else { return nil }
        let ending = String(source.reversed().prefix { ".!?,;:".contains($0) }.reversed())
        let body = source.dropLast(ending.count)
        var rows = reviewRows
        if !typed.isEmpty {
            guard body.hasSuffix(" "+typed), !skipCorrection else { return nil }
            rows.append([typed])
        }
        rows = Array(rows.suffix(6))
        guard rows.count >= 2, rows.contains(where:{ $0.count > 1 }) else { return nil }
        let suffix = rows.map { $0[0] }.joined(separator:" ")
        guard body == suffix || body.hasSuffix(" "+suffix) else { return nil }
        return (rows,String(body.dropLast(suffix.count)),ending)
    }

    func alternateReadings(_ source:String) -> [(text:String,gain:Double)] {
        guard let input = reviewInput(source), let model else { return [] }
        let dictionary = Set(personal.keys)
        return model.readings(input.rows,prefix:Self.swipeContext(input.prefix)).compactMap { candidate in
            let edited = input.prefix+candidate.text+input.ending
            guard let value = SentenceReview.checked(edited,source:source,dictionary:dictionary) else { return nil }
            return (value,candidate.gain)
        }
    }
    func proofread(useSystemModel:Bool = true) {
        guard canReview, let before = snapshot, before == context(),
              canReplace(), let source = SentenceReview.snippet(before) else { return }
        cancelReview()
        let alternatives = alternateReadings(source)
        let dictionary = Set(personal.keys)
        let fallback = alternatives.first(where:{ $0.gain > 0.25 })?.text ??
            SentenceReview.questionPunctuation(source,dictionary:dictionary)
        guard useSystemModel && SentenceReview.available else {
            review = fallback ?? ""
            return
        }
        reviewing = true
        request = Task { @MainActor [weak self] in
            let answer = try? await SentenceReview.generate(source,alternatives:alternatives.map { $0.text })
            guard !Task.isCancelled, let self else { return }
            self.reviewing = false
            guard self.snapshot == before, self.context() == before, self.canReview else { return }
            if let answer, let checked = SentenceReview.checked(answer,source:source,dictionary:dictionary) {
                self.review = checked
            } else if let fallback {
                self.review = fallback
            } else if answer != nil {
                self.review = ""
            } else {
                self.reviewError = true
            }
        }
    }
    func acceptReview() {
        guard let review, !review.isEmpty, canReview, let before = snapshot, before == context(),
              canReplace(), let source = SentenceReview.snippet(before) else { cancelReview(); return }
        let ending = String(before.reversed().prefix { $0.isWhitespace }.reversed())
        let original = source + ending
        guard before.hasSuffix(original) else { cancelReview(); return }
        for _ in original { erase() }
        insert(review + ending)
        resetWord()
        lastSpace = -.infinity
        refresh()
        undo = (original,review+ending,"","")
    }
}
