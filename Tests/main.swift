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
let typing = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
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
typing.resetPreferences()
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

// An ordinary word or another language model's preferred continuation must
// never silently displace slang. Exercise the entire protected vocabulary.
typing.resetPreferences()
typing.capitalize = false
for token in Predictor.shorthand.sorted() {
    expect(typeLine("well "+token+" ") == "well "+token+" ", "keep "+token)
    expect(expanded.suggest(token,after:"even") == [token], "literal first: "+token)
}
for token in ["ig","idk","wym","ikr","hbu","rn","ngl","tbh","frfr","lowkey","tryna","finna","bruh"] {
    expect(expanded.swipe(Layout.path(token)).first == token,"swipe "+token)
}
for context in ["even","only","what","as","but","of","their","so","yeah"] {
    for token in ["ig","idk"] {
        let result = expanded.swipe(Layout.path(token),after:context)
        expect(result.first == token,"preserve swipe after "+context+" "+token+" got "+result.joined(separator:"/"))
    }
}
for s in ["ig","idk","IG","Idk","if","ilk","idk if","ngl idk","he said ig","what if","what ilk"] {
    for separator in [" ",",",".","!","?","\n"] {
        expect(typeLine(s+separator) == s+separator,"punctuation after "+s)
    }
}
// A strong rightward bias moves a raw g toward f. Similarly, a leftward
// bias can move k toward l. Raw slang must survive either profile.
for (word,dx) in [("ig",0.23),("idk",-0.23)] {
    var biased = TouchProfile()
    for _ in 0..<60 {
        let alphabet = "asdfghjklqwertyuiop"
        biased.learn(Layout.path(alphabet).map { .init(point:Point($0.x+dx,$0.y),fast:true) },word:alphabet)
    }
    prefs.set(try JSONEncoder().encode(biased),forKey:"ducking.touch.v1")
    let writer = fresh()
    for (i,c) in word.enumerated() {
        let key = Layout.centers[c]!
        let point = Point(key.x-(i == 0 ? 0 : dx*2),key.y)
        writer.tap(String(c),at:point,now:1+Double(i)*0.10)
    }
    writer.tap(" ")
    expect(text == word+" ","personalized border preserved "+word+" got "+text)
}
prefs.removePersistentDomain(forName:suite)

for (input,target) in [("onbmybway","on my way"),("youbsoon","you soon"),("iloveyou","i love you"),("letmeknow","let me know")] {
    expect(typeLine(input+" ") == target+" ","multiword "+input)
    typing.backspace()
    expect(text == input,"multiword undo "+input)
    expect(typeLine(input+" ") == input+" ","remember refused split "+input)
}
for (input,target) in [("i lobe you","i love you"),("i eamt ti gi hone","i want to go home"),("ill be there in 5","I'll be there in 5"),("cant wait","can't wait")] {
    expect(typeLine(input+" ") == input+" ","no silent rewrite "+input)
    expect(typing.displayedOptions.contains(target),"offer "+target)
    typing.choose(target)
    expect(text == target+" ","accept "+target)
    typing.backspace()
    expect(text == input+" ","undo "+target)
    _ = typeLine(input+" ")
    expect(!typing.displayedOptions.contains(target),"phrase rejection "+target)
}
_ = typeLine("i lobe you ")
typing.resetPreferences()
_ = typeLine("i lobe you ")
text = "another document"
typing.choose("i love you")
expect(text == "another document","refuse stale phrase edit")
_ = typeLine("they were going ")
expect(!typing.displayedOptions.contains("we're going"),"do not offer an incorrect contraction")
_ = typeLine("they ")
text += "i lobe "
typing.refresh(external:true)
for key in "you " { typing.tap(String(key)) }
expect(!typing.displayedOptions.contains("i love you"),"external text not in phrase window")

_ = typeLine("ill be there!")
expect(typing.displayedOptions.contains("I'll be there"),"end punctuation offers phrase correction")
typing.choose("I'll be there")
expect(text == "I'll be there!","phrase preserves punctuation")
typing.backspace()
expect(text == "ill be there!","restore exact phrase punctuation")
let original = fresh()
for key in "wrold " { original.tap(String(key)) }
expect(text == "world ","initial autocorrect")
original.backspace()
let next = fresh()
for key in "wrold " { next.tap(String(key)) }
expect(text == "wrold ","remember rejected correction after relaunch")
next.resetPreferences()
let reset = fresh()
for key in "wrold " { reset.tap(String(key)) }
expect(text == "world ","reset persisted correction memory")
text = ""
reset.refresh(external:true)
reset.swipe(Layout.path("imma"),fallback:"i")
let alt = text == "ima " ? "imma" : "ima"
expect(reset.options.contains(alt),"swipe offers identical path alternate")
reset.choose(alt)
let samePath = fresh()
samePath.swipe(Layout.path("imma"),fallback:"i")
expect(text == alt+" ","retain preferred spelling for identical gestures")
let opposite = alt == "ima" ? "imma" : "ima"
samePath.choose(opposite)
let changedMind = fresh()
changedMind.swipe(Layout.path("imma"),fallback:"i")
expect(text == opposite+" ","new swipe preference takes priority")
prefs.removePersistentDomain(forName:suite)
print("P0 checks, including",Predictor.shorthand.count,"texting terms. Failures:",failed)
exit(failed == 0 ? 0 : 1)
