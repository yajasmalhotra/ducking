import Foundation
import Combine

final class Typing: ObservableObject {
    @Published var options = [String]()
    @Published var shift = true
    @Published var symbols = false
    @Published var alternate = false
    var context: () -> String? = { nil }
    var insert: (String) -> Void = { _ in }
    var erase: () -> Void = {}
    var capitalize = true
    var predictions = true
    private var model: Predictor?
    private var snapshot: String?
    private var lastPredictions = true
    var literal: String? {
        guard !committed, !replacing.isEmpty, predictions, !options.isEmpty else { return nil }
        return replacing
    }
    var displayedOptions: [String] {
        guard let literal else { return options }
        return Array(([literal]+options.filter { $0 != literal }).prefix(3))
    }
    private var replacing = ""
    private var lastPath = [Point]()
    private var repair: (label: String, suffix: String)?
    private var committed = false

    @Published var capsLock = false
    private var shiftTime = -Double.infinity
    private var previousTime = -Double.infinity
    private var profile = TouchProfile()
    private let defaults: UserDefaults?
    private let storageKey = "ducking.touch.v1"
    private var taps = [TouchProfile.Tap]()
    private var typed = ""
    private var undo: (original:String, replacement:String)?
    private var skipCorrection = false
    var canReplace: () -> Bool = { true }
    var systemRecognizes: (String) -> Bool = { _ in false }

    init(url: URL?, defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey:storageKey),
           let stored = try? JSONDecoder().decode(TouchProfile.self,from:data) { profile = stored }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            guard let url, let data = try? String(contentsOf:url,encoding:.utf8) else { return }
            let predictor = Predictor(data,directory:url.deletingLastPathComponent())
            DispatchQueue.main.async { [weak self] in
                self?.model = predictor
                self?.refresh()
            }
        }
    }
    func resetTouchLearning() {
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
        profile.learn(taps,word:word)
        if let data = try? JSONEncoder().encode(profile) { defaults?.set(data,forKey:storageKey) }
    }
    func endSession() {
        capsLock = false
        snapshot = nil
        options = []
        resetWord()
        lastPath = []
        repair = nil
        committed = false
        replacing = ""
    }
    private func resetWord() {
        typed = ""
        taps = []
        undo = nil
        skipCorrection = false
    }
    private func tokens(_ text: String) -> (String,String) {
        let suffix = text.reversed().prefix { $0.isLetter || $0 == "'" }
        let previous = text.dropLast(suffix.count).split { !$0.isLetter && $0 != "'" }.last
        return (String(previous ?? ""),String(suffix.reversed()))
    }
    private func format(_ word: String, upper: Bool) -> String {
        if capsLock { return word.uppercased() }
        if Predictor.protectedCase(word) && word.contains(where:{ $0.isUppercase }) { return word }
        if upper || word == "i" || word.hasPrefix("i'") {
            return word.prefix(1).uppercased() + word.dropFirst()
        }
        return word
    }
    func refresh(external: Bool = false) {
        let current = context()
        if external && snapshot == current && predictions == lastPredictions { return }
        lastPredictions = predictions
        if external { resetWord() }
        snapshot = current
        committed = false
        repair = nil
        lastPath.removeAll()
        let text = current ?? ""
        let trimmed = text.trimmingCharacters(in:.whitespaces)
        shift = capsLock || capitalize && (trimmed.isEmpty || text.last == "\n" ||
            (text.last == " " && ".!?".contains(trimmed.last ?? " ")))
        let (prev,partial) = tokens(text)
        replacing = partial
        guard predictions, current != nil else { options = []; return }
        if Predictor.protectedCase(partial) { options = [partial]; return }
        options = model?.suggest(partial,after:prev).map {
            format($0,upper:partial.first?.isUppercase ?? shift)
        } ?? []
    }
    func tap(_ raw: String, at point: Point? = nil, now: Double = ProcessInfo.processInfo.systemUptime) {
        shiftTime = -.infinity
        if context() != snapshot { resetWord() }
        undo = nil
        let sample = point.map { TouchProfile.Tap(point:$0,fast:now-previousTime < 0.17) }
        previousTime = now
        var key = raw
        if predictions, !symbols, let sample, let c = raw.first, raw.count == 1, !capsLock {
            key = String(profile.key(c,tap:sample))
        }
        let value = shift && !symbols ? key.uppercased() : key
        let isLetter = value.count == 1 && value.first?.isLetter == true
        if isLetter {
            if typed.count < 32 {
                typed += value
                if let sample { taps.append(sample) }
            } else { skipCorrection = true }
        } else {
            if [" ",".",",","!","?",";",":","\n"].contains(key),
               predictions, !skipCorrection, !typed.isEmpty, let model,
               let before = context(), before == snapshot, canReplace() {
                let (previous,partial) = tokens(before)
                let prefix = before.dropLast(partial.count)
                let clean = prefix.last.map { $0.isWhitespace || "(".contains($0) } ?? true
                if clean && partial == typed {
                    if model.recognizes(typed) { learn(typed) }
                    else if let next = model.correction(typed,after:previous,taps:taps,profile:profile),
                            !systemRecognizes(typed), context() == before {
                        let corrected = format(next,upper:typed.first?.isUppercase == true)
                        let original = typed
                        for _ in original { erase() }
                        insert(corrected+value)
                        if key == " " || key == "\n" { symbols = false }
                        resetWord()
                        refresh()
                        undo = (original,corrected+value)
                        return
                    }
                }
            }
            resetWord()
        }
        if committed && context() == snapshot && snapshot?.last == " " &&
            [".",",","?","!",";",":","\n"].contains(key) { erase() }
        insert(value)
        if key == " " || key == "\n" { symbols = false }
        refresh()
    }
    func backspace() {
        if let old = undo, context() == snapshot, snapshot?.hasSuffix(old.replacement) == true, canReplace() {
            for _ in old.replacement { erase() }
            insert(old.original)
            resetWord()
            skipCorrection = true
            refresh()
            return
        }
        resetWord()
        if committed && context() == snapshot && snapshot?.hasSuffix(replacing) == true {
            for _ in replacing { erase() }
        } else { erase() }
        refresh()
    }
    func swipe(_ points: [Point], fallback: String) {
        resetWord()
        let text = context() ?? ""
        let prev = predictions ? tokens(text+" ").0 : ""
        guard let matches = model?.swipe(points,after:prev), !matches.isEmpty else {
            tap(fallback)
            return
        }
        let candidates = matches.map { format($0,upper:shift) }
        repair = nil
        if predictions, committed, snapshot == text, !lastPath.isEmpty,
           text.hasSuffix(replacing), let old = options.first,
           let better = model?.reconsider(lastPath,alternatives:options,next:candidates[0]) {
            repair = (better+" "+candidates[0],old+" "+candidates[0]+" ")
        }
        lastPath = Predictor.sample(points)
        if text.last?.isLetter == true { insert(" ") }
        commit(candidates[0])
        options = candidates
        if let repair { options[0] = repair.label }
    }
    private func commit(_ word: String) {
        replacing = word+" "
        insert(replacing)
        snapshot = context()
        committed = true
        shift = capsLock
    }
    func choose(_ word: String) {
        let suffix = repair.flatMap { $0.label == word ? $0.suffix : nil } ?? replacing
        guard let text = context(), text == snapshot, suffix.isEmpty || text.hasSuffix(suffix) else {
            refresh()
            return
        }
        if suffix == typed && !committed { learn(word) }
        if !committed && word == suffix {
            resetWord()
            insert(" ")
            snapshot = context()
            replacing = word+" "
            committed = true
            shift = capsLock
            options = []
            return
        }
        resetWord()
        for _ in suffix { erase() }
        lastPath = []
        repair = nil
        commit(word)
        options = []
    }
}
