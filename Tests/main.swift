import Foundation
let p = Predictor(try String(contentsOfFile:"Engine/model.tsv",encoding:.utf8))
var failed = 0
func check(_ expected: String, _ results: [String]) {
    print(expected, results)
    if results.first != expected { failed += 1 }
}
for w in ["hello","world","keyboard","thanks","coffee","tomorrow","meeting","swipe","typing","please","going","home","quick","message","friend"] {
    let noisy = Layout.path(w).enumerated().map { i,q in Point(q.x+sin(Double(i))*0.19,q.y+cos(Double(i))*0.15) }
    check(w,p.swipe(noisy))
}
for (s,w) in [("teh","the"),("hellp","hello"),("wrold","world"),("thnaks","thanks"),("keybaord","keyboard"),("tomorow","tomorrow")] {
    check(w,p.suggest(s))
}
check("morning",p.suggest("mor",after:"good"))
check("you",p.suggest("",after:"thank"))
precondition(p.swipe([]).isEmpty && p.suggest(String(repeating:"a",count:100)).isEmpty)
let start = Date()
for _ in 0..<100 { _ = p.suggest("hellp") }
print("Mean ms per suggestion:",-start.timeIntervalSinceNow*10)

var text = ""
let typing = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"))
typing.context = { text }
typing.insert = { text += $0 }
typing.erase = { if !text.isEmpty { text.removeLast() } }
typing.refresh()
let deadline = Date().addingTimeInterval(5)
while typing.options.isEmpty && Date() < deadline {
    RunLoop.main.run(until:Date().addingTimeInterval(0.01))
}
precondition(!typing.options.isEmpty)
for c in "hellp" { typing.tap(String(c)) }
precondition(text == "Hellp" && typing.options.first == "Hello")
typing.choose("Hello")
precondition(text == "Hello ")
typing.swipe(Layout.path("world"),fallback:"w")
precondition(text == "Hello world ")
typing.backspace()
precondition(text == "Hello ")
typing.swipe(Layout.path("world"),fallback:"w")
typing.tap("!")
precondition(text == "Hello world!")
typing.tap(" ")
typing.swipe(Layout.path("hello"),fallback:"h")
let alternative = typing.options[1]
typing.choose(alternative)
precondition(text == "Hello world! "+alternative+" ")
text = "Cursor moved"
typing.choose("stale")
precondition(text == "Cursor moved")
print("Editing checks passed")
text = ""
typing.refresh()
var ambiguous = Layout.path("food")
ambiguous[0] = Point(4.42,1.5)
typing.swipe(ambiguous,fallback:"f")
print(text,typing.options)
typing.swipe(Layout.path("morning"),fallback:"m")
print(text,typing.options)
if text == "Food morning " && typing.options.first == "Good morning" {
    typing.choose("Good morning")
    precondition(text == "Good morning ")
} else { failed += 1 }
precondition(p.reconsider(Layout.path("food"),alternatives:["food","good"],next:"morning") == nil)
print("Phrase checks complete. Failures:",failed)

func expect(_ condition: Bool, _ note: String) {
    if !condition { failed += 1; print("FAIL",note) }
}
typing.capitalize = false
func typeLine(_ raw: String, prefix: String = "") -> String {
    typing.endSession()
    text = prefix
    typing.refresh()
    for c in raw { typing.tap(String(c)) }
    return text
}
for literal in ["heyyy", "noooo", "yall", "SRE", "NASA", "GPU", "API", "LLMs", "XQZ", "iOS", "iPhone", "OpenAI", "ChatGPT", "SwiftUI", "GPT4o", "TEH", "ThW", "wRoLd", "tbh", "frfr", "idk", "ngl", "finna", "ain't", "y'all", "yaar", "nahi", "prolly", "tryna", "workin", "ion", "imma", "lowkey", "deadass", "we finna go", "she be working", "they been done", "he stay ready", "I ain't even tryna go", "IYKYK", "gome", "https://teh", "a@teh"] {
    expect(typeLine(literal+" ") == literal+" ","preserve "+literal+" got "+text)
}
for (input,desired) in [("teh ","the "),("i wqs goinf ","i was going "),("we finna go tomorow.","we finna go tomorrow."),("she be workign ","she be working "),("going gome ","going home "),("was gome ","was gone "),("goingbto ","going to "),("thnaks!","thanks!")] {
    let result = typeLine(input)
    expect(result == desired,input+" gave "+result)
}
_ = typeLine("wrold ")
typing.backspace()
expect(text == "wrold","undo")
typing.tap(" ")
expect(text == "wrold ","do not repeat")
_ = typeLine("teh ")
text = "other text"
typing.backspace()
expect(text == "other tex","stale undo")
typing.predictions = false
expect(typeLine("teh ") == "teh ","literal field")
typing.predictions = true
typing.canReplace = { false }
expect(typeLine("teh ") == "teh ","mid-word cursor")
typing.canReplace = { true }
typing.systemRecognizes = { _ in true }
expect(typeLine("teh ") == "teh ","system dictionary veto")
typing.systemRecognizes = { _ in false }
_ = typeLine("")
typing.toggleShift(now:1)
typing.toggleShift(now:1.2)
for c in "teh " { typing.tap(String(c)) }
expect(text == "TEH ","caps lock")
typing.toggleShift(now:2)
let expanded = Predictor(try String(contentsOfFile:"Engine/model.tsv",encoding:.utf8),directory:URL(fileURLWithPath:"Engine"))
expect(expanded.recognizes("cryptic"),"recognition dictionary loads")
expect(expanded.suggest("api").contains("API"),"optional canonical acronym")
expect(expanded.swipe(Layout.path("finna")).first == "finna","swipe slang")
expect(expanded.swipe(Layout.path("github")).first == "GitHub","swipe tech term")
let suite = "DuckingTests."+UUID().uuidString
let prefs = UserDefaults(suiteName:suite)!
func fresh() -> Typing {
    let t = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:prefs)
    t.capitalize = false
    t.context = { text }
    t.insert = { text += $0 }
    t.erase = { text.removeLast() }
    text = ""
    t.refresh()
    let until = Date().addingTimeInterval(5)
    while t.options.isEmpty && Date() < until { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
    return t
}
let learner = fresh()
let boundary = Point(3.055,0.5)
learner.tap("r",at:boundary)
expect(text == "r","initial mapping")
learner.backspace()
for _ in 0..<25 {
    for c in "tree" {
        let q = Layout.centers[c]!
        learner.tap(String(c),at:Point(q.x+0.22,q.y))
    }
    learner.tap(" ")
}
let reloaded = fresh()
reloaded.tap("r",at:boundary)
expect(text == "e","personalized boundary after restart, got "+text)
reloaded.tap("r",at:Point(3.5,0.5))
expect(text == "er","center tap stays stable")
reloaded.resetTouchLearning()
reloaded.tap("r",at:boundary)
expect(text == "err","reset")
prefs.removePersistentDomain(forName:suite)
print("Touch, context, undo, vocabulary and casing checks complete. Failures:",failed)
for original in ["fuck","fucking","Fucking","FUCKING","ducking","Ducking"] {
    expect(typeLine(original+" ") == original+" ","preserve "+original)
}
// System Dictation updates the host text without tapping Ducking's keys.
_ = typeLine("wrold ")
text += "API"
typing.refresh(external:true)
typing.backspace()
expect(text == "world AP","dictated text invalidates pending autocorrection undo")
_ = typeLine("t")
text += "eh"
typing.refresh(external:true)
typing.tap(" ")
expect(text == "teh ","do not autocorrect externally supplied text")
let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let issued = Date()
let transfer = Transfer(id:UUID(),text:"Keep my API intact.",created:issued)
try transfer.save(to:file)
expect(Transfer.read(from:file,now:issued)?.text == transfer.text,"read sent text")
expect(Transfer.read(from:file,now:issued.addingTimeInterval(-1)) == nil,"reject future item")
expect(Transfer.read(from:file,now:issued.addingTimeInterval(120)) == nil,"expire handoff")
try Data([0]).write(to:file)
expect(Transfer.read(from:file) == nil,"ignore invalid handoff")
try FileManager.default.removeItem(at:file)
print("Ducking regression failures:",failed)
exit(failed == 0 ? 0 : 1)
