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
// Reproduce the first-run lesson, with no pause or loop at a double letter.
for drift in [-0.18,0,0.18] {
    let stroke = Layout.path("helo").enumerated().map { i,key in
        Point(key.x + (i.isMultiple(of:2) ? drift : -drift),key.y + drift/2)
    }
    check("hello",p.swipe(stroke))
}
for (s,w) in [("teh","the"),("hellp","hello"),("wrold","world"),("thnaks","thanks"),("keybaord","keyboard"),("tomorow","tomorrow")] {
    check(w,p.suggest(s))
}
check("morning",p.suggest("mor",after:"good"))
check("you",p.suggest("",after:"thank"))
precondition(p.swipe([]).isEmpty && p.suggest(String(repeating:"a",count:100)).isEmpty)
// The swipe matcher reuses its interpolation buffers across different
// path lengths, zero-length segments and stationary samples.
do {
    let a = Point(0,0), b = Point(7,0), c = Point(7,16)
    let expected = (0...23).map { i in Point(Double(min(i,7)),Double(max(0,i-7))) }
    precondition(Predictor.sample([]).isEmpty)
    precondition(Predictor.sample([a]) == Array(repeating:a,count:24))
    precondition(Predictor.sample([b,b,b]) == Array(repeating:b,count:24))
    precondition(Predictor.sample([a,a,b,b,c]) == expected)
    let dense = expected.flatMap { Array(repeating:$0,count:128) }
    precondition(Predictor.sample(dense) == expected)
    // Exercise growth beyond the initial 24 waypoints.
    let long = "electroencephalographically"
    p.setPersonal([long])
    precondition(p.swipe(Layout.path(long)).contains(long))
    p.setPersonal([])
}
// Compare both cutoffs with full alignment, including repeats and swaps.
do {
    var samples = [[Character]()]
    for length in 1...5 {
        samples += samples.filter { $0.count == length-1 }.flatMap { letters in
            Array("abc").map { letters + [$0] }
        }
    }
    for a in samples {
        for b in samples {
            let d = Predictor.distance(a,b)
            for limit in 1...2 {
                precondition(Predictor.tapDistance(a,b,limit:limit) == min(d,limit+1))
            }
        }
    }
}
let start = Date()
for _ in 0..<100 { _ = p.suggest("hellp") }
print("Mean ms per suggestion:",-start.timeIntervalSinceNow*10)

// Do not pump the main loop until the first word is already on screen.
// A background load must respect intervening taps and current context.
do {
    let early = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
    var host = ""
    early.context = { host }
    early.insert = { host += $0 }
    early.erase = { host.removeLast() }
    early.apply(Preferences())
    for c in "hellp" { early.tap(String(c),at:Layout.centers[c]) }
    precondition(host == "Hellp")
    let deadline = Date().addingTimeInterval(5)
    while early.highlightedOption != "Hello" && Date() < deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.01))
    }
    precondition(host == "Hellp" && early.highlightedOption == "Hello")
    early.choose("Hello")
    precondition(host == "Hello ")
}

// A missing terminal newline is valid in both model and phrase rows.
do {
    let mini = Predictor("hello\t12\nworld\t5\nhello\tworld\t3")
    precondition(mini.known == ["hello","world"] && mini.pairs["hello"]?["world"] == log1p(3.0))
}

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
precondition(typing.displayedOptions[1] == typing.options.first && typing.highlightedOption == typing.options.first)
typing.beginDelete()
precondition(text == "Hello ")
typing.dragDelete(steps:1)
typing.endDelete()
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
typing.swipe(Layout.path("everyone"),fallback:"e")
typing.proofread(useSystemModel:false)
if typing.review != "Good morning everyone" { print("FAIL re-read completed swipes",typing.review as Any); failed += 1 }
typing.acceptReview()
if text != "Good morning everyone " || !typing.undoLast() || text != "Food morning everyone " {
    print("FAIL accept and undo swipe sentence",text); failed += 1
}
text = ""
typing.refresh()
typing.swipe(ambiguous,fallback:"f")
typing.swipe(Layout.path("morning"),fallback:"m")
if text == "Food morning " && typing.options.first == "Good morning" {
    typing.choose("Good morning")
    precondition(text == "Good morning ")
} else { failed += 1 }
precondition(p.reconsider(Layout.path("food"),alternatives:["food","good"],next:"morning") == nil)
print("Phrase checks complete. Failures:",failed)

func expect(_ condition: Bool, _ note: String) {
    if !condition { failed += 1; print("FAIL",note) }
}
// Undershot A-T-E corner. The same gesture is also plausible for A-R-E.
let clippedTurn = [Point(1.32,1.38),Point(2.06,1.08),Point(3.46,0.52),
                   Point(3.71,0.43),Point(3.54,0.36),Point(2.71,0.44),Point(1.71,0.54)]
func swipePair(_ before:String, _ next:String) {
    text = before+" "
    typing.refresh(external:true)
    typing.swipe(clippedTurn,fallback:"a")
    typing.swipe(Layout.path(next),fallback:"x")
}
swipePair("we","dinner")
expect(text == "we are dinner " && typing.options.first == "ate dinner","offer a contextual swipe repair")
typing.canReplace = { false }
typing.choose("ate dinner")
expect(text == "we are dinner ","do not edit a selection")
typing.canReplace = { true }
swipePair("we","dinner")
text = "elsewhere"
typing.choose("ate dinner")
expect(text == "elsewhere","stale repair cannot replace unrelated text")
swipePair("we","ready")
expect(text == "we are ready " && !typing.options.contains("ate ready"),"protect are ready")
swipePair("i","dinner")
expect(text == "i ate dinner ","subject informs the first lift")
swipePair("we","dinner")
typing.choose("ate dinner")
expect(text == "we ate dinner ","accept a two-swipe repair")
expect(typing.undoLast() && text == "we are dinner ","undo restores both original swipes")
swipePair("we","dinner")
expect(!typing.options.contains("ate dinner"),"respect a declined two-swipe repair")
typing.refresh(external:true)
typing.choose("ate dinner")
expect(text == "we are dinner ","expired phrase is not a literal insertion")
text = ""
typing.refresh(external:true)
// The iOS proxy returns nil while a word is selected, including at
// the start of the document. An empty prefix means an actual caret.
do {
    let editor = Typing(url:nil,defaults:nil)
    var prefix:String? = ""
    editor.context = { prefix }
    editor.insert = { prefix = (prefix ?? "") + $0 }
    for before in ["", "some ", "Done. "] {
        prefix = before
        editor.refresh()
        expect(editor.shift == (before != "some "),"caret capitalization")
        prefix = nil
        editor.refresh(external:true)
        expect(!editor.shift && editor.options.isEmpty,"word selection stays lowercase")
        editor.tap("a")
        expect(prefix == "a","lowercase replacement")
    }
    prefix = nil
    editor.refresh(external:true)
    editor.toggleShift(now:1)
    editor.refresh(external:true)
    editor.tap("a")
    expect(prefix == "A" && !editor.shift,"manual shift works on a selection")
    editor.toggleShift(now:2)
    editor.toggleShift(now:2.1)
    prefix = nil
    editor.refresh(external:true)
    expect(editor.capsLock && editor.shift,"selection preserves caps lock")
    editor.endSession()
    editor.refresh(external:true)
    expect(!editor.shift,"new session with a selection")
    prefix = "Next. "
    editor.refresh(external:true)
    expect(editor.shift,"restores sentence capitalization after deselection")
}
do {
    let editor = Typing(defaults:nil,loadModel:{ nil })
    var before = "", after = ""
    editor.context = { before }
    editor.afterCursor = { after }
    editor.insert = { before += $0 }
    editor.hostHasText = { !before.isEmpty || !after.isEmpty }
    editor.requiresText = true
    editor.refresh()
    expect(editor.returnDisabled,"host requested an inactive action on empty input")
    after = "suffix"
    editor.refresh(external:true)
    expect(!editor.returnDisabled,"host can submit with caret at start")
    after = ""
    editor.requiresText = false
    editor.refresh()
    expect(!editor.returnDisabled,"ordinary return remains enabled")
    expect(ReturnAction.search.symbol == "magnifyingglass" && ReturnAction.send.symbol == "arrow.up" &&
           ReturnAction.next.symbol == "chevron.right" && !ReturnAction.next.prominent &&
           ReturnAction.done.symbol == "checkmark","submission icons")
    func actions(_ field:Field,_ text:String) -> [String] {
        editor.field = field
        before = text
        editor.refresh()
        return editor.inlineActions.map(\.label)
    }
    expect(actions(.email,"sam@g") == ["gmail.com"],"filter email domain")
    if let completion = editor.inlineActions.first {
        editor.perform(completion)
        expect(before == "sam@gmail.com" && editor.inlineActions.isEmpty,"only append missing letters")
        editor.perform(completion)
        expect(before == "sam@gmail.com","ignore stale email suggestion")
    }
    expect(actions(.email,"sam@example.").first == ".com","custom email suffixes")
    expect(actions(.url,"https://www.duck.c").first == ".com","filter URL suffixes")
    if let completion = editor.inlineActions.first {
        after = "om"
        editor.perform(completion)
        expect(before == "https://www.duck.c","do not overwrite text after cursor")
        after = ""
        editor.perform(completion)
        expect(before == "https://www.duck.com","do not duplicate period or partial suffix")
    }
    expect(actions(.url,"https://example.com/docs").isEmpty && actions(.email,"user@@").isEmpty,
           "no completions for paths or invalid addresses")
    expect(AddressEnding.country("CA") == ".ca" && AddressEnding.country("GB") == ".uk" &&
           AddressEnding.country("us") == ".us" && AddressEnding.country("419") == ".io" &&
           AddressEnding.country(nil) == ".io", "regional domain and fallback")
    expect(AddressEnding.allCases.map(\.label) == [".net",".org",".com",AddressEnding.local,".edu"],
           "stationary domain hold selects the middle .com")
    _ = actions(.url,"https://teh.")
    editor.addressKey(.com,session:editor.addressSession)
    expect(before == "https://teh.com","domain key avoids duplicate dot")
    _ = actions(.email,"a@sample")
    editor.addressKey(.regional,session:editor.addressSession)
    expect(before == "a@sample"+AddressEnding.local,"local ending inserted once")
    let stale = editor.addressSession
    editor.endSession()
    editor.addressKey(.org,session:stale)
    expect(before == "a@sample"+AddressEnding.local,"stale domain hold cannot follow focus")
    _ = actions(.normal,"teh")
    editor.inputLayout = .webSearch
    let web = editor.addressSession
    editor.inputLayout = .standard
    editor.addressKey(.com,session:web)
    editor.addressKey(.com,session:editor.addressSession)
    expect(before == "teh","no address insertion in ordinary text")
    expect(actions(.normal,"12.50 * 4 =") == ["50"],"exact decimal result")
    if let answer = editor.inlineActions.first {
        editor.perform(answer)
        expect(before == "12.50 * 4 =50","insert only on confirmation")
    }
    expect(actions(.normal,"3*4+2=") == ["14"] && actions(.normal,"20-6÷2×3=") == ["11"],"operator precedence")
    expect(actions(.normal,"Total\n2.50 + 0.2 * 3=") == ["3.1"],"decimal chain on last line")
    for malformed in ["x + 4=", "12/0=", "3*4++2=", "4*5/0=", "1/3*3=", "42=", "4/3=", "1.2.3+4="] {
        expect(actions(.normal,malformed).isEmpty,"no partial calculation for "+malformed)
    }
    for field in [Field.credential,.number,.decimal,.numbersAndPunctuation] {
        expect(actions(field,"sam@").isEmpty && actions(field,"1+2=").isEmpty,"no sensitive field actions")
    }
    var settings = Preferences()
    settings.saveSnippet("Thanks for the update!")
    settings.saveSnippet("Talk soon")
    editor.apply(settings)
    editor.erase = { if !before.isEmpty { before.removeLast() } }
    expect(actions(.normal,"Hey /t").count == 2,"snippet prefix")
    editor.tap("h")
    expect(editor.inlineActions.map(\.label) == ["Thanks for the update!"],"filter slash shortcut while typing")
    if let snippet = editor.inlineActions.first {
        editor.perform(snippet)
        expect(before == "Hey Thanks for the update!","replace just the slash shortcut")
        expect(editor.undoLast() && before.lowercased() == "hey /th","restore shortcut")
        before = "changed"
        editor.perform(snippet)
        expect(before == "changed","stale snippet cannot edit a different draft")
    }
    expect(actions(.normal,"https://t").isEmpty && actions(.normal,"path/t").isEmpty &&
           actions(.credential,"/t").isEmpty,"no snippet suggestions on paths or protected fields")
    after = "tail"
    expect(actions(.normal,"/t").isEmpty,"no snippet expansion inside text")
    after = ""
    editor.predictions = false
    expect(actions(.normal,"/t").isEmpty,"respect disabled predictions")
    editor.endSession()
    expect(editor.inlineActions.isEmpty,"forget actions across fields")
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = ""
    editor.context = { host }
    editor.insert = { host += $0 }
    editor.openAgent()
    let original = editor.agentSession!
    editor.endSession()
    editor.openAgent()
    editor.insertAnswer("stale",session:original)
    expect(host.isEmpty,"block answers from previous document")
    let fresh = editor.agentSession!
    editor.insertAnswer("Track 9",session:fresh)
    editor.insertAnswer("duplicate",session:fresh)
    expect(host == "Track 9" && editor.agentSession == nil,"one explicit verbatim insertion")
    var selected:String? = "A short selection"
    var reads = 0
    editor.readSelection = { reads += 1; return selected }
    editor.openAgent()
    let writing = editor.agentSession!
    expect(editor.agentSelection(session:fresh) == nil && reads == 0,"closed panel cannot read another selection")
    let source = editor.agentSelection(session:writing)
    expect(source == selected,"only current Ask can review the selection")
    selected = "A new selection"
    editor.insertAnswer("wrong",session:writing,replacing:source)
    editor.insertAnswer("wrong",session:writing)
    expect(host == "Track 9","do not overwrite a changed selection or insert a plain answer into it")
    selected = "cafe\u{301}"
    editor.insertAnswer("wrong",session:writing,replacing:"café")
    expect(host == "Track 9" && editor.agentSession == writing,"provider edit requires a byte-identical selection")
    editor.insertAnswer("Shorter",session:writing,replacing:selected)
    expect(host == "Track 9Shorter" && editor.agentSession == nil,"commit once after selection review")
    reads = 0
    var local = "café"
    editor.localSelection = { local }
    editor.openAgent()
    let privateEdit = editor.agentSession!
    let privateSource = editor.agentSelection(session:privateEdit,onDevice:true)
    expect(privateSource == local && reads == 0,"local writing reads only the current selection")
    local = "cafe\u{301}"
    editor.insertAnswer("changed",session:privateEdit,replacing:privateSource,onDevice:true)
    editor.insertAnswer("missing",session:privateEdit,onDevice:true)
    editor.insertAnswer("old",session:writing,replacing:local,onDevice:true)
    expect(host == "Track 9Shorter" && reads == 0,"byte changes and stale or missing selections block local edits")
    editor.insertAnswer("Coffee",session:privateEdit,replacing:local,onDevice:true)
    editor.insertAnswer("duplicate",session:privateEdit,replacing:local,onDevice:true)
    expect(host == "Track 9ShorterCoffee" && reads == 0 && editor.agentSession == nil,"local edit commits once without provider access")
    for field in [Field.credential,.number,.decimal,.numbersAndPunctuation] {
        editor.configureField(field,capitalization:.none,autoFill:.none,predictions:false)
        editor.openAgent()
        expect(editor.agentSession == nil,"agent disabled in sensitive fields")
    }
    editor.configureField(.normal,capitalization:.none,autoFill:.code,predictions:false)
    editor.openAgent()
    expect(editor.agentSession == nil,"agent disabled for verification codes")
    expect(editor.agentSelection(session:writing) == nil && reads == 0,"no reading a protected field")
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var selected:String?
    var inserted = ""
    editor.localSelection = { selected }
    editor.readSelection = { selected }
    editor.insert = { inserted = $0 }
    for local in [false,true] {
        for (source,expected) in [("meet me ","join me "),("\t meet me\r\n","\t join me\r\n"),
                                  ("\nmeet me\u{a0}","\njoin me\u{a0}"),("meet me","join me")] {
            selected = source
            editor.openAgent()
            let preview = WritingSelection.replacement("join me",for:source)
            expect(preview.utf8.elementsEqual(expected.utf8),"selection preview preserves the original separators")
            editor.insertAnswer("  join me\n",session:editor.agentSession!,replacing:source,onDevice:local)
            expect(inserted.utf8.elementsEqual(preview.utf8),"selection edit inserts the preview without doubled spacing")
            inserted = ""
        }
    }
    expect(WritingSelection.replacement("same",for:" same ") == " same ","unchanged local rewrite keeps its boundaries")
    selected = nil
    editor.openAgent()
    editor.insertAnswer(" raw\n",session:editor.agentSession!)
    expect(inserted == " raw\n","plain answer insertion remains verbatim")
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = "", after = ""
    var selection:String?
    var reads = 0, erases = 0
    var current = true, replaceable = true
    for (source,finished) in [
        ("how   are you","How are you?"), ("hey how are you","Hey, how are you?"),
        ("Meet  at  3.45 ","Meet at 3.45."), ("iPhone test","iPhone test."),
        ("idk what to do","idk what to do."), ("Are you sure?!","Are you sure?!"),
        ("NASA news","NASA news."), ("Good morning 😊","Good morning 😊")
    ] {
        expect(WritingSelection.finishSentence(source) == finished,"finish locally: "+source)
    }
    editor.context = { reads += 1; return String(host.suffix(96)) }
    editor.localSelection = { reads += 1; return selection }
    editor.afterCursor = { reads += 1; return after }
    editor.canReplace = { reads += 1; return replaceable }
    editor.sentenceDocumentIsCurrent = { reads += 1; return current }
    editor.erase = { erases += 1; if !host.isEmpty { host.removeLast() } }
    editor.insert = { host += $0 }
    func begin(_ text:String) -> UUID {
        host = text
        editor.refresh(external:true)
        editor.openAgent()
        return editor.agentSession!
    }
    for (text,expected) in [
        ("Earlier.   how are you?  ","how are you?  "),
        ("One!\r\n\tSee Dr. Lee at 3.45 today.","See Dr. Lee at 3.45 today."),
        ("First? Are we still on?!","Are we still on?!"),
        ("“Done.” I love this 👩🏽‍💻","I love this 👩🏽‍💻"),
        ("Last line\n  great news\t","great news\t"),
        (String(repeating:"a",count:110)+". Next thought","Next thought")
    ] {
        let id = begin(text)
        reads = 0
        expect(editor.canWriteSentence && reads == 0,"sentence affordance uses cached context only")
        let source = editor.writingSentence(session:id)
        expect(source == expected,"capture only the last sentence and its exact separators")
        let result = WritingSelection.sentenceReplacement("  New plan.\n",for:expected)!
        erases = 0
        expect(editor.replaceSentence("  New plan.\n",session:id,replacing:expected),"commit a previewed sentence")
        expect(host == String(text.dropLast(expected.count))+result && erases == expected.count,
               "one bounded sentence edit keeps earlier sentences")
        expect(editor.agentSession == nil && !editor.replaceSentence("twice",session:id,replacing:expected),
               "a preview is single use")
        expect(editor.deleteRestoresEdit && editor.undoLast() && host.utf8.elementsEqual(text.utf8),
               "a confirmed host echo gives an exact one-step Undo")
        expect(!editor.undoLast(),"no second undo")
    }
    for blocked in ["", "12", "Hi", "123.45", "Earlier.\n  ", String(repeating:"x",count:91),
                    String(repeating:"x",count:100)+" tail", "Email foo@bar.org", "Visit https://example.org",
                    "Read example.org today", "Your verification code is 014 529", "OTP: 1234", "0341 is your code",
                    "My password is secret", "Call 5550123", "Hi \u{202e}there"] {
        let id = begin(blocked)
        expect(!editor.canWriteSentence && editor.writingSentence(session:id) == nil,
               "decline incomplete or sensitive unselected context")
    }
    let text = "Café. Ready now "
    let id = begin(text)
    erases = 0
    expect(!editor.replaceSentence("go",session:id,replacing:"Ready now "),"require preview before commit")
    let source = editor.writingSentence(session:id)!
    func blocked(_ reason:String) {
        expect(editor.writingSentence(session:id) == nil &&
               !editor.replaceSentence("no",session:id,replacing:source) && erases == 0,reason)
    }
    host = "Cafe\u{301}. Ready now "
    blocked("even a canonically equivalent prefix must match in bytes")
    host = "Other. Ready now "
    editor.refresh(external:true)
    blocked("a refreshed snapshot cannot silently recapture the new sentence")
    host = text
    editor.refresh(external:true)
    selection = "new"
    blocked("refuse a late selection")
    selection = nil
    current = false
    blocked("refuse a changed document")
    current = true
    after = " later"
    blocked("a punctuation or word boundary is not the end of the field")
    after = ""
    replaceable = false
    blocked("host no longer permits replacement")
    replaceable = true
    editor.predictions = false
    blocked("recheck prediction policy")
    editor.predictions = true
    editor.inputLayout = .webSearch
    blocked("exclude web search")
    editor.inputLayout = .standard
    for invalid in ["", " \n ", "Ready now", "Two\nlines", String(repeating:"a",count:96), "\u{301}accent",
                    "\u{200b}", "Go\u{0}", "\u{202e}direction"] {
        expect(!editor.replaceSentence(invalid,session:id,replacing:source) && erases == 0,
               "do not erase for invalid, boundary-changing, oversized or unchanged answers")
    }
    expect(!editor.replaceSentence("go",session:id,replacing:"Ready now"),"require the exact preview")
    editor.closeAgent()
    editor.openAgent()
    blocked("dismissed preview cannot edit a later session")
    let fresh = editor.agentSession!
    expect(editor.writingSentence(session:fresh) == source &&
           editor.replaceSentence("Go",session:fresh,replacing:source) && host == "Café. Go ",
           "a fresh preview works")
    current = false
    expect(!editor.undoLast() && host == "Café. Go ","Undo checks document identity")
    current = true
    after = "changed"
    expect(!editor.undoLast() && host == "Café. Go ","Undo checks trailing context")
    after = ""
    editor.backspace()
    expect(host == text && !editor.canUndo,"Delete restores only the rewritten sentence")
    let lagged = begin("First. Text")
    _ = editor.writingSentence(session:lagged)
    editor.insert = { _ in }
    expect(editor.replaceSentence("Else",session:lagged,replacing:"Text") && !editor.canUndo,
           "never manufacture Undo without a host echo")
    for purpose in [Typing.AutoFillPurpose.login,.emailLogin,.payment,.phone,.code] {
        editor.configureField(.normal,capitalization:.none,autoFill:purpose,predictions:true)
        reads = 0
        expect(!editor.canWriteSentence && editor.writingSentence(session:lagged) == nil && reads == 0,
               "protected fields never read sentence context")
    }
}
do {
    for format in SelectionFormat.allCases {
        for blank in ["", "  \t", "\r\n \t \n\u{a0}\r"] {
            expect(format.apply(blank).utf8.elementsEqual(blank.utf8),"formatting leaves blank selections intact")
        }
    }
    let wrapped = " \tHi   THERE 👩🏽‍💻 \r\n\tand\t  bye!\r\n  \r\nOne\nTwo\u{2029}Three\u{a0}"
    expect(SelectionFormat.clean.apply(wrapped) == " \tHi THERE 👩🏽‍💻 \r\n\tand bye!\r\n  \r\nOne\nTwo\u{2029}Three\u{a0}",
           "clean collapses horizontal gaps without trimming indentation or separators")
    expect(SelectionFormat.join.apply(wrapped) == " \tHi   THERE 👩🏽‍💻 and\t  bye!\r\n  \r\nOne Two\u{2029}Three\u{a0}",
           "join unwraps lines without flattening paragraphs or changing internal spacing")
    let mixed = "\t-  Apple  \r\n• NYC\n\n  8) 👩🏽‍💻\r* Tea\n+ coffee\n12.\tB\nC\n"
    let plain = "\tApple  \r\nNYC\n\n  👩🏽‍💻\rTea\ncoffee\nB\nC\n"
    let numbered = "\t1. Apple  \r\n2. NYC\n\n  3. 👩🏽‍💻\r4. Tea\n5. coffee\n6. B\n7. C\n"
    let bullets = "\t• Apple  \r\n• NYC\n\n  • 👩🏽‍💻\r• Tea\n• coffee\n• B\n• C\n"
    expect(SelectionFormat.numbers.apply(mixed) == numbered,"numbering skips blank lines and replaces existing markers")
    expect(SelectionFormat.bullets.apply(numbered) == bullets,"bullets replace numbers without changing indentation")
    expect(SelectionFormat.bullets.apply(bullets) == bullets,"bullets do not stack")
    expect(SelectionFormat.plain.apply(mixed) == plain,"remove only recognized list markers")
    let literal = "-42 apples\n+2 hours\n3.14 kg\n2026. A year\n1)word\n(a) Keep\n*bold* text\n- \n•"
    expect(SelectionFormat.plain.apply(literal) == literal,"preserve signs, decimals, years, unknown prefixes and standalone markers")
    expect(SelectionFormat.plain.apply(SelectionFormat.numbers.apply(literal)) == literal,
           "converting and removing a list preserves numeric content")
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var selected = "DON’T STOP.  IT'S ME!\nhello 🌍"
    var edited = ""
    var reads = 0
    editor.localSelection = { reads += 1; return selected }
    editor.insert = { edited = $0 }
    expect(Typing.LetterCase.words.apply(selected) == "Don’t Stop.  It's Me!\nHello 🌍","word case preserves contractions")
    expect(Typing.LetterCase.sentence.apply(selected) == "Don’t stop.  It's me!\nHello 🌍","sentence case preserves spacing")
    expect(Typing.LetterCase.upper.apply("straße") == "STRASSE","case expansion")
    expect(editor.previewCase(),"preview selected text")
    let old = editor.selectionEdit!.id
    selected = "Changed"
    expect(!editor.changeCase(.upper,id:old) && edited.isEmpty,"do not change a stale selection")
    expect(editor.previewCase(),"new selection")
    let current = editor.selectionEdit!.id
    expect(!editor.changeCase(.lower,id:old) && editor.changeCase(.upper,id:current) && edited == "CHANGED","only current preview inserts")
    expect(editor.selectionEdit == nil && !editor.changeCase(.lower,id:current),"commit once")
    selected = String(repeating:"x",count:8193)
    expect(!editor.previewCase(),"bounded preview")
    selected = "sensitive"
    editor.configureField(.normal,capitalization:.none,autoFill:.code,predictions:false)
    reads = 0
    expect(!editor.hasSelection && !editor.previewCase() && reads == 0,"never inspect protected selections")
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var selected:String? = "Café"
    var reads = 0
    var inserted = [String]()
    editor.context = { selected == nil ? "" : nil }
    editor.localSelection = { reads += 1; return selected }
    editor.readSelection = { fatalError("local formatting must not require Full Access") }
    editor.insert = { inserted.append($0); selected = nil }
    editor.refresh(external:true)
    expect(editor.showsSelectionActions && editor.previewFormat(),"selection reveals local tools")
    let old = editor.selectionEdit!.id
    selected = "Cafe\u{301}"
    expect(!editor.applyFormat(.bullets,id:old) && inserted.isEmpty,"require byte-identical selection")
    expect(editor.previewFormat(),"refresh preview")
    let preview = editor.selectionEdit!.id
    expect(!editor.changeCase(.lower,id:preview) && !editor.applyFormat(.numbers,id:old),"reject stale and mismatched actions")
    expect(editor.applyFormat(.bullets,id:preview) && inserted == ["• Cafe\u{301}"],"apply selected format locally")
    expect(!editor.showsSelectionActions && !editor.applyFormat(.bullets,id:preview),"restore typing and commit only once")
    reads = 0
    editor.refresh(external:true)
    expect(reads == 0,"normal typing does not query selected text")
    selected = String(repeating:"x",count:8193)
    expect(!editor.previewFormat(),"limit formatting to bounded previews")
    selected = "Hello"
    editor.refresh(external:true)
    expect(editor.previewFormat(),"format before switching fields")
    let pending = editor.selectionEdit!.id
    editor.configureField(.normal,capitalization:.none,autoFill:.code,predictions:false)
    reads = 0
    editor.refresh(external:true)
    expect(!editor.showsSelectionActions && editor.selectionEdit == nil && !editor.previewFormat() &&
           !editor.applyFormat(.bullets,id:pending) && reads == 0 && inserted.count == 1,
           "protected field drops previews and never exposes selected content")
}
// A host sends the same traits repeatedly while the user changes pages.
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = ""
    editor.context = { host }
    editor.insert = { host += $0 }
    editor.emptyCodeField = { host.isEmpty }
    func focus(_ purpose:Typing.AutoFillPurpose = .none, starting:Bool = false) {
        editor.configureField(.numbersAndPunctuation,capitalization:.sentences,
                              autoFill:purpose,predictions:true,starting:starting)
        editor.refresh(external:true)
    }
    focus()
    expect(editor.symbols && !editor.predictions && !editor.permitsTextTools,"literal punctuation layout")
    for key in "12 34" { editor.tap(String(key)); focus() }
    expect(host == "12 34" && editor.symbols,"space keeps numeric layout")
    editor.alternate = true
    focus()
    expect(editor.alternate,"preserve #+= during selection changes")
    editor.symbols = false
    editor.alternate = false
    focus()
    expect(!editor.symbols,"keep ABC in the current field")
    editor.endSession()
    focus(starting:true)
    expect(editor.symbols && !editor.alternate,"new field reopens on digits")
    host = ""
    editor.context = { fatalError("read protected punctuation input") }
    focus(.code)
    expect(editor.protectedInput && editor.codeSession != nil,"accept code in marked punctuation input")
    let session = editor.codeSession!
    focus(.payment)
    editor.insertCode(session:session) { fatalError("read stale offer") }
    expect(host.isEmpty && editor.codeSession == nil,"payment rejects stale offer")
    editor.configureField(.normal,capitalization:.sentences,autoFill:.none,predictions:true)
    expect(!editor.symbols && editor.predictions && editor.permitsTextTools,"restore normal typing")
}
// Sign-in layout is independent of the field's privacy rules. Host fields
// may switch purpose without a new document identifier or a changed prefix.
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = ""
    var reads = 0
    editor.requiresText = true
    editor.hostHasText = { !host.isEmpty }
    editor.context = { reads += 1; return host }
    editor.emptyCodeField = { host.isEmpty }
    editor.insert = { host += $0 }
    editor.erase = { if !host.isEmpty { host.removeLast() } }
    editor.configureField(.credential,capitalization:.sentences,autoFill:.emailLogin,predictions:true)
    editor.refresh(external:true)
    expect(editor.emailKeys && editor.returnDisabled,"keep email keys on a protected login")
    for c in "teh@ig.io" { editor.tap(String(c)) }
    expect(host == "teh@ig.io" && !editor.returnDisabled && reads == 0 && !editor.midWord,
           "email login stays literal without a document snapshot or tap run")
    editor.addressKey(.org,session:editor.addressSession)
    expect(host == "teh@ig.io.org" && reads == 0 && editor.inlineActions.isEmpty,
           "a protected email can add a literal domain without reading the login")
    host = "teh@ig.io"
    editor.openAgent()
    editor.insertVerbatim("paste")
    expect(editor.agentSession == nil && editor.inlineActions.isEmpty && editor.options.isEmpty &&
           !editor.canReview && host == "teh@ig.io","suppress login tools and guesses")
    editor.beginDelete()
    expect(editor.repeatDelete() != nil && host == "teh@ig." && !editor.canUndo,
           "login delete repeats by character without undo")
    host = ""
    editor.configureField(.number,capitalization:.none,autoFill:.login,predictions:true)
    editor.refresh(external:true)
    expect(!editor.emailKeys && editor.protectedInput && editor.codeSession == nil &&
           editor.repeatDelete() == nil,"numeric username never presents code offers")
    editor.configureField(.number,capitalization:.none,autoFill:.code,predictions:true)
    editor.refresh(external:true)
    let code = editor.codeSession!
    editor.configureField(.number,capitalization:.none,autoFill:.payment,predictions:true)
    editor.refresh(external:true)
    editor.insertCode(session:code) { fatalError("stale code consumed in payment field") }
    expect(editor.codeSession == nil && editor.protectedInput && host.isEmpty,"payment is not an OTP")
    editor.configureField(.credential,capitalization:.allCharacters,autoFill:.code,predictions:true)
    reads = 0
    editor.refresh(external:true)
    for c in "ab23cd" { editor.tap(String(c)) }
    expect(host == "AB23CD" && !editor.midWord && reads == 0 && editor.codeSession == nil,
           "respect uppercase codes without passing them into prediction")
}
// A form may specify only the semantic field type. Keep even free-form
// contact and card entries out of snapshots, tools and the code handoff.
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = ""
    var boundaries = 0
    editor.context = { fatalError("read checkout contents") }
    editor.startsNamePart = {
        boundaries += 1
        return Capitalization.words.shifts(after:String(host.suffix(1)))
    }
    editor.insert = { host += $0 }
    editor.emptyCodeField = { fatalError("requested a code for checkout") }
    func check(_ field:Field, _ purpose:Typing.AutoFillPurpose, _ mode:Capitalization,
               _ keys:String, _ output:String) {
        host = ""
        editor.configureField(field,capitalization:mode,autoFill:purpose,predictions:true,starting:true)
        editor.refresh(external:true)
        editor.openAgent()
        for key in keys { editor.tap(String(key)) }
        expect(host == output && editor.protectedInput && !editor.predictions &&
               !editor.permitsTextTools && !editor.midWord && !editor.canUndo &&
               editor.agentSession == nil && editor.displayedOptions.isEmpty &&
               editor.codeSession == nil,"protected checkout entry " + output)
    }
    check(.numbersAndPunctuation,.phone,.sentences,"+1 123 45","+1 123 45")
    expect(editor.symbols,"formatted phone number stays on 123")
    check(.number,.payment,.sentences,"04","04")
    check(.numbersAndPunctuation,.payment,.sentences,"12/3","12/3")
    check(.name,.payment,.none,"teh lee","teh lee")
    check(.name,.payment,.allCharacters,"teh lee","TEH LEE")
    expect(boundaries == 0,"no name boundary checks for other fields or fixed case")
    check(.name,.payment,.sentences,"teh o’neal","Teh O’Neal")
    check(.name,.payment,.words,"a-b c","A-B C")
    editor.toggleShift()
    editor.refresh(external:true)
    editor.tap("d")
    editor.tap("e")
    expect(host == "A-B CDe","keep manual shift for one letter in a name")
}
typing.capitalize = false
func typeLine(_ raw: String, prefix: String = "") -> String {
    typing.endSession()
    text = prefix
    typing.refresh()
    for c in raw { typing.tap(String(c)) }
    return text
}
// Whole-phrase choices append only the missing suffix. Space and a
// subsequent letter must follow the same path as ordinary literal typing.
do {
    let editor = Typing(url:URL(fileURLWithPath:"Engine/model.tsv"),defaults:nil)
    var host = "", right = "", erased = 0
    editor.context = { host }
    editor.afterCursor = { right }
    editor.erase = { erased += 1; if !host.isEmpty { host.removeLast() } }
    editor.insert = { host += $0 }
    editor.refresh()
    let deadline = Date().addingTimeInterval(6)
    while editor.options.isEmpty && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
    func type(_ raw:String,before:String = "") {
        editor.endSession()
        host = before
        editor.refresh()
        for c in raw { editor.tap(String(c),at:Layout.centers[c]) }
    }
    for (opening,completion) in [("hello","Hello, how are you?"),("happy","Happy birthday"),
                                 ("let me","Let me know"),("thank you","Thank you so much"),
                                 ("have a nice","Have a nice day")] {
        type(opening)
        let original = host
        expect(editor.displayedOptions.dropFirst().first == completion && editor.highlightedOption == completion,
               "offer the exact phrase for "+opening)
        let count = erased
        editor.choose(completion)
        expect(host == completion+" " && erased == count,"append without rewriting "+opening)
        editor.backspace()
        expect(host == original,"remove only the new suffix for "+opening)
        type(opening)
        editor.tap(" ")
        expect(host == original+" ","Space leaves phrase optional for "+opening)
    }
    type("hello")
    expect(editor.emojiSuggestion != nil && !editor.displayedOptions.contains("Hullo"),"preserve emoji beside greeting")
    editor.tap("s")
    expect(host == "Hellos" && !editor.displayedOptions.contains("Hello, how are you?"),"keep typing past a phrase")
    type("hello",before:"Say ")
    expect(!editor.displayedOptions.contains("hello, how are you?"),"respect earlier words")
    type("hello",before:"Great! ")
    expect(editor.highlightedOption == "Hello, how are you?","start a new sentence after punctuation")
    right = "later"
    editor.choose("Hello, how are you?")
    expect(host == "Great! Hello","never insert beside an existing suffix")
    type("happy")
    expect(!editor.displayedOptions.contains("Happy birthday"),"no phrase inside text")
    right = ""
    type("hello")
    host = "Other text"
    editor.choose("Hello, how are you?")
    expect(host == "Other text","ignore stale phrase after host edit")
    type("there")
    expect(!editor.displayedOptions.contains(where:{ $0.contains(" ") }),"no ambiguous single-word extrapolation")
    editor.configureField(.credential,capitalization:.none,autoFill:.code,predictions:true)
    type("hello")
    expect(editor.displayedOptions.isEmpty && host == "hello","no phrases in protected fields")
}
do {
    func configure(_ field:Field, _ mode:Capitalization, code:Bool = false) {
        typing.configureField(field,capitalization:mode,autoFill:code ? .code : .none,predictions:true)
        typing.refresh(external:true)
    }
    configure(.normal,.sentences)
    expect(typeLine("hello world. hey") == "Hello world. Hey","sentence boundaries")
    configure(.normal,.none)
    expect(typeLine("hello world. hey") == "hello world. hey","no automatic capitals")
    configure(.normal,.words)
    expect(typeLine("ada lee\nkim") == "Ada Lee\nKim","word capitals")
    expect(typeLine("teh lee ") == "Teh Lee ","unmarked name spelling")
    configure(.name,.sentences)
    expect(typeLine("jean-luc o’connor d'angelo teh ") == "Jean-Luc O’Connor D'Angelo Teh ",
           "capitalize name components without rewriting them")
    expect(typing.options.isEmpty && !typing.predictions && !typing.canReview,"no name learning or review")
    typing.toggleShift()
    typing.tap("d")
    expect(text.hasSuffix(" d"),"allow lowercase particles")
    configure(.name,.none)
    expect(typeLine("de la cruz") == "de la cruz","respect explicit lowercase name fields")
    configure(.normal,.allCharacters)
    expect(typeLine("idk 42b") == "IDK 42B","all characters after digits and whitespace")
    typing.toggleShift()
    typing.tap("x")
    typing.tap("y")
    expect(text == "IDK 42BxY","manual Shift changes one character")
    typing.deferSwipeSpace = true
    for mode in [Capitalization.allCharacters,.words] {
        configure(.normal,mode)
        _ = typeLine("")
        typing.swipe(Layout.path("hello"),fallback:"h")
        typing.tap("w")
        expect(text == (mode == .words ? "Hello W" : "HELLO W"),"capitalize swipe and deferred next word")
    }
    typing.deferSwipeSpace = false
    for field in [Field.credential,.number,.decimal,.numbersAndPunctuation] {
        configure(field,.sentences,code:true)
        expect(typeLine("teh ") == "teh " && typing.oneTimeCode && !typing.predictions &&
               typing.options.isEmpty && typing.inlineActions.isEmpty && !typing.canReview,
               "code stays literal and out of predictions")
    }
    configure(.number,.sentences)
    expect(!typing.oneTimeCode,"reset code affordance for ordinary numbers")
    configure(.normal,.none)
    expect(typeLine("teh ") == "the ","restore corrections after protected fields")
    configure(.normal,.words)
    expect(typing.shift && !typing.canUndo,"new traits invalidate stale correction on same text")
    configure(.normal,.none)
    expect(!typing.shift,"same document can change capitalization")
}
do {
    expect(typeLine("hellp") == "hellp" && typing.highlightedOption == "hello","pending repair")
    // Change once during eligibility checking. The subsequent phrase
    // suggestion also asks for eligibility after the separator is inserted.
    var moved = false
    typing.canReplace = {
        if !moved { moved = true; text = "cursor moved" }
        return true
    }
    typing.tap(" ")
    typing.canReplace = { true }
    expect(text == "cursor moved ","recheck the document after replacement eligibility changes")
}
do {
    for raw in ["Oct","oct","aps","neatest","IDK","ig","realllly","TONIGJT","toNigjt"] {
        expect(typeLine(raw+" ") == raw+" ","preserve an intentional spelling "+raw)
    }
    expect(typeLine("teh ") == "the ","a frequent transposition can beat a short spelling")
    _ = typeLine("tonigjt")
    expect(typing.highlightedOption == "tonight" && typing.displayedOptions.first == "tonigjt",
           "show the proposed neighbor and the literal")
    typing.tap(" ")
    expect(text == "tonight ","restore a neighboring key")
    typing.backspace()
    expect(text == "tonigjt","restore the typed word on delete")
    expect(typeLine("tonigjt ") == "tonigjt ","respect rejection on a broader search")
    expect(typeLine("overwhleming ") == "overwhelming ","reverse an internal pair outside the core vocabulary")
    _ = typeLine("enforcment")
    expect(typing.displayedOptions.contains("enforcement"),"offer the missing letter")
    for raw in ["twitcdh","whatsoeer","expexted"] {
        _ = typeLine("")
        for c in raw { typing.tap(String(c),at:Layout.centers[c]) }
        typing.tap(" ")
        expect(text == raw+" ","do not silently resolve ambiguous centered taps "+raw+" → "+text)
    }
    // Without touch coordinates the existing scorer has no penalty for
    // landing at the center of the neighboring key.
    expect(typeLine("expexted ") == "expected ","retain the original no-touch repair")
}
do {
    expect(typeLine("samrtlly ") == "smartly ","transposition plus repeated tap")
    expect(typeLine("flwoedd ") == "flowed ","final bounce after transposition")
    expect(typing.undoLast(),"undo compound correction")
    expect(typeLine("flwoedd ") == "flwoedd ","honor rejected compound correction")
    expect(typeLine("stpoipng ") == "stpoipng ","ambiguous two-edit neighbor")
    expect(typeLine("flwoeddd ") == "flwoeddd ","preserve expressive repeats")
    expect(typeLine("detreminaiton ") == "determination ","recover compound typo")
    expect(typing.undoLast(),"undo neural correction")
    expect(typeLine("detreminaiton ") == "detreminaiton ","honor rejection")
    for _ in 0..<2 {
        expect(typeLine("heavsnly ") == "heavsnly ","wait for repeated acceptance")
        _ = typeLine("heavsnly")
        expect(typing.options.contains("heavenly"),"offer plausible edit")
        typing.choose("heavenly")
    }
    expect(typeLine("heavsnly ") == "heavenly ","repeat choices boost confidence")
    expect(typing.undoLast(),"undo learned correction")
    expect(typeLine("heavsnly ") == "heavsnly ","rejection beats positive history")
}
do {
    expect(typeLine("flpwedd ") == "flowed ","neighbor and final repeated key")
    typing.backspace()
    expect(text == "flpwedd","restore both errors with a single delete")
    expect(typeLine("flpwedd ") == "flpwedd ","honor rejected mixed correction")
    for raw in ["causal","throughput","deterrence","admittable","cottoner","salleeman"] {
        expect(typeLine(raw+" ") == raw+" ","respect exact or ambiguous spelling "+raw)
    }
    _ = typeLine("didnt")
    expect(typing.highlightedOption == "didn't" && typing.displayedOptions.first == "didnt",
           "highlight apostrophe repair alongside the original")
    typing.tap(" ")
    expect(text == "didn't ","restore missing apostrophe on Space")
    typing.backspace()
    expect(text == "didnt","undo apostrophe")
    expect(typeLine("didnt ") == "didnt ","remember declined apostrophe")
    expect(typeLine("Youre ") == "You're ","preserve sentence capitalization")
    expect(typeLine("shouldve ") == "should've ","perfect auxiliary")
    for raw in ["were","well","shell","hell","cant","wont","aint","DONT","YouRE","ig","idk"] {
        expect(typeLine(raw+" ") == raw+" ","protect literal spelling "+raw)
    }
    typing.systemRecognizes = { _ in true }
    expect(typeLine("wouldnt ") == "wouldnt ","system spelling wins over apostrophe")
    typing.systemRecognizes = { _ in false }
}
do {
    _ = typeLine("did",prefix:"The ")
    expect(typing.displayedOptions.prefix(2).elementsEqual(["did","didn't"]) &&
           typing.highlightedOption == "didn't","finish The did with didn't: "+String(describing:typing.displayedOptions))
    typing.choose("didn't")
    expect(text == "The didn't ","select complete contraction")
    for stem in ["didn","isn","weren","doesn","wasn","wouldn","couldn","shouldn","aren","hasn","hadn","mustn","needn","mightn","oughtn"] {
        _ = typeLine(String(stem.dropLast()),prefix:"they ")
        expect(!typing.displayedOptions.contains(stem),"no clipped completion "+stem)
        typing.tap("n")
        expect(typing.highlightedOption == stem+"'t" && typing.literal == stem,"keep literal and offer contraction "+stem)
    }
    expect(typeLine("did ") == "did ","keep did intact")
    expect(typeLine("haven ") == "haven " && typeLine("Don ") == "Don ","keep standalone words")
}
do {
    let vocabulary = SystemVocabulary([("omw","On my way!"),("idk","I don’t know"),("ig","Instagram"),
        ("@@","address@example.org"),("brb2","Back in two"),("iphone","iPhone"),("Wrold","Wrold"),
        ("","Freind"),("WIP","Work in progress"),("dup","One"),("dup","Two"),("mult","Two\nlines")])
    typing.systemVocabulary = vocabulary
    _ = typeLine("wrold")
    expect(typing.highlightedOption == nil && typing.displayedOptions == ["wrold"],"no competing correction for a supplied name")
    expect(typeLine("wrold ") == "wrold " && typeLine("Freind ") == "Freind ","protect supplied names")
    expect(typing.preferences.words.isEmpty,"no automatic dictionary writes")
    for (trigger,output) in [("omw","On my way!"),("idk","I don’t know"),("ig","Instagram"),
                              ("@@","address@example.org"),("brb2","Back in two"),("iphone","iPhone"),
                              ("WIP","Work in progress")] {
        _ = typeLine(trigger,prefix:"Send ")
        expect(typing.displayedOptions == [trigger,output] && typing.highlightedOption == output,
               "offer exact iOS pair "+trigger)
        let row = typing.suggestionRow
        expect(row.offer == typing.systemOffer && row.literal == trigger &&
               row.words == [trigger,output] && row.highlighted == output,"consistent system row "+trigger)
        if let offer = row.offer {
            typing.chooseSystem(offer,keepLiteral:false)
            expect(text == "Send "+output+" " && typing.undoLast() && text == "Send "+trigger,
                   "insert and undo "+trigger)
            expect(typing.systemOffer == nil,"undo does not immediately reoffer")
            _ = typeLine(trigger)
            typing.chooseSystem(offer,keepLiteral:true)
            expect(text == trigger+" ","literal system choice "+trigger)
        }
        expect(typeLine(trigger+" ") == trigger+" ","no silent expansion "+trigger)
    }
    for token in ["xomw","omw2","OMW","wip","dup","mult","me@omw","https://omw"] {
        _ = typeLine(token)
        expect(typing.systemOffer == nil,"no partial, ambiguous or wrong case expansion "+token)
    }
    typing.capitalize = true
    _ = typeLine("omw")
    expect(text == "Omw" && typing.systemOffer?.output == "On my way!","allow automatic sentence capital")
    typing.capitalize = false
    _ = typeLine("")
    typing.toggleShift()
    for key in "omw" { typing.tap(String(key)) }
    expect(text == "Omw" && typing.systemOffer == nil,"honor manual Shift")
    _ = typeLine("mw",prefix:"o")
    expect(typing.systemOffer == nil,"no matching host-supplied prefix")
    _ = typeLine("")
    typing.insertVerbatim("omw")
    expect(typing.systemOffer == nil,"no expansion on pasted text")
    _ = typeLine("")
    typing.swipe(Layout.path("coffee"),fallback:"c")
    for key in "omw" { typing.tap(String(key)) }
    expect(typing.systemOffer != nil,"shortcut after a swipe")
    _ = typeLine("omw")
    if let offer = typing.systemOffer {
        typing.canReplace = { false }
        typing.chooseSystem(offer,keepLiteral:false)
        expect(text == "omw","no replacement before another letter")
        typing.canReplace = { true }
        text = "Different omw"
        typing.chooseSystem(offer,keepLiteral:false)
        expect(text == "Different omw","stale host snapshot")
        _ = typeLine("omw")
        typing.systemVocabulary = SystemVocabulary([("omw","New expansion")])
        typing.chooseSystem(offer,keepLiteral:false)
        expect(text == "omw","stale system vocabulary")
        typing.systemVocabulary = vocabulary
    }
    for field in [Field.credential,.email,.url,.number,.decimal] {
        typing.field = field
        _ = typeLine("omw")
        expect(typing.systemOffer == nil,"no system offers in literal fields")
    }
    typing.field = .normal
    typing.predictions = false
    _ = typeLine("omw")
    expect(typing.systemOffer == nil,"no system offers when predictions disabled")
    typing.predictions = true
    var saved = Preferences()
    saved.words = ["OMW"]
    typing.apply(saved)
    _ = typeLine("omw")
    expect(typing.systemOffer == nil && typing.options.first == "OMW","saved spelling takes priority")
    typing.apply(Preferences())
    typing.systemVocabulary = SystemVocabulary()
    expect(typeLine("wrold ") == "world ","normal typo correction without protected name")
}
do {
    let live = SystemVocabulary([("","Zoëline"),("","Zoehan"),("","Zoëline"),
                                 ("","Patchpilot"),("","Iggy"),("","O’Malley"),("idk","Live expansion")])
    typing.systemVocabulary = live
    for raw in ["zo","zoe","PATCH","ig","hey@patch","https://patch"] {
        _ = typeLine(raw)
        expect(typing.systemCompletion == nil,"avoid ambiguous or private prefix "+raw)
    }
    _ = typeLine("zoel")
    expect(typing.displayedOptions.contains("Zoëline"),"diacritic-insensitive Apple completion")
    if let choice = typing.systemCompletion {
        typing.chooseSystem(choice,keepLiteral:false)
        expect(text == "Zoëline " && typing.undoLast() && text == "zoel","restore unaccented prefix")
    }
    _ = typeLine("patchx")
    typing.backspace()
    expect(typing.systemCompletion?.output == "Patchpilot","completion after deleting mistap")
    typing.backspace()
    typing.tap("h")
    expect(typing.systemCompletion?.output == "Patchpilot","completion after retyping")
    let previousRow = typing.suggestionRow
    expect(previousRow.offer?.output == "Patchpilot" && previousRow.literal == "patch","capture name completion")
    if let stale = previousRow.offer {
        typing.systemVocabulary = SystemVocabulary()
        expect(typing.suggestionRow.offer == nil && !typing.suggestionRow.words.contains("Patchpilot"),
               "drop a removed name on the next render")
        typing.chooseSystem(stale,keepLiteral:false)
        expect(text == "patch","reject detached keyboard suggestion")
    }
    typing.systemVocabulary = live
    _ = typeLine("o'ma")
    expect(typing.systemCompletion?.output == "O’Malley","curly apostrophe name")
    _ = typeLine("tch",prefix:"pa")
    expect(typing.systemCompletion == nil,"host prefix cannot trigger name lookup")
    _ = typeLine("")
    typing.insertVerbatim("zoel")
    expect(typing.systemCompletion == nil,"pasted prefix cannot reveal a contact")
    for field in [Field.credential,.email,.url,.decimal,.number] {
        typing.field = field
        _ = typeLine("zoel")
        expect(typing.systemCompletion == nil,"no Apple completions in literal fields")
    }
    typing.field = .normal
    let xmlRows = [["replace":"zzz","with":"On the way back"],["replace":"zzz","with":"On the way back"],
                   ["shortcut":"idk","phrase":"File expansion"],["replace":"","with":"Garblox"],
                   ["replace":"x","with":"First"],["replace":"x","with":"Second"],
                   ["replace":"n o","with":"Unsupported"],["bad":"row"]]
    var settings = Preferences()
    settings.add("Duckling")
    for format in [PropertyListSerialization.PropertyListFormat.xml,.binary] {
        let data = try PropertyListSerialization.data(fromPropertyList:xmlRows,format:format,options:0)
        let batch = try AppleEntry.replacements(data)
        let items = AppleEntry.newEntries(batch,for:settings)
        expect(items.map(\.text) == ["On the way back","File expansion","Garblox"],"review plist, skip ambiguous shortcuts and duplicates")
        settings.imported = items
        expect(AppleEntry.newEntries(batch,for:settings).isEmpty,"reimport never duplicates")
        settings.imported = []
    }
    expect((try? AppleEntry.replacements(Data("invalid".utf8))) == nil,"malformed plist")
    expect((try? AppleEntry.replacements(Data(count:AppleEntry.maxBytes+1))) == nil,"limit oversized imports")
    let parts = AppleEntry.names(["Dara","Dara","Neo Vega","O’Malley","221b","Duckling",""])
    let selected = AppleEntry.newEntries(parts,for:settings)
    expect(selected.map(\.text) == ["Dara","Neo","Vega","O’Malley"],"deduplicate names and skip saved entries")
    settings.imported = selected + [AppleEntry("idk","File expansion")!,AppleEntry("","Patchpilot")!]
    expect(settings.importedSwipeNames == ["Patchpilot"],"short imported names do not boost short swipes")
    typing.apply(settings)
    _ = typeLine("idk")
    expect(typing.systemOffer?.output == "Live expansion","iOS has newer shortcut than export")
    settings.useAppleSuggestions = false
    let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try settings.save(to:location)
    let reloaded = Preferences.load(from:location)
    try FileManager.default.removeItem(at:location)
    expect(!reloaded.useAppleSuggestions && reloaded.imported == settings.imported,"imports persist after reopening")
    typing.apply(reloaded)
    _ = typeLine("idk")
    expect(typing.systemOffer?.output == "File expansion","file works without system vocabulary")
    _ = typeLine("zoel")
    expect(typing.systemCompletion == nil,"turn off live Apple names")
    _ = typeLine("patc")
    expect(typing.systemCompletion?.output == "Patchpilot","manually selected names stay available")
    _ = typeLine("")
    typing.swipe(Predictor.sample(Layout.path("patchpilot")),fallback:"p")
    expect(typing.options.contains("Patchpilot"),"explicitly imported name can be swiped")
    settings.imported += AppleEntry.names(["Will","Summer","May"])
    typing.apply(settings)
    for word in ["will","summer","may"] {
        _ = typeLine("")
        typing.swipe(Predictor.sample(Layout.path(word)),fallback:"w")
        expect(text == word+" ","imported names keep everyday swipes lowercase "+text)
    }
    settings.imported = []
    typing.apply(settings)
    _ = typeLine("patc")
    expect(typing.systemCompletion == nil && typing.preferences.words == ["Duckling"],"remove imports independently")
    typing.systemVocabulary = SystemVocabulary()
    typing.apply(Preferences())
}
do {
    let editor = Typing(url:nil,defaults:nil)
    var host = "", reads = 0
    editor.context = { reads += 1; return host }
    editor.insert = { host += $0 }
    var settings = Preferences()
    settings.words = ["Ducking"]
    settings.imported = [AppleEntry("omw","On my way")!]
    editor.apply(settings)
    for key in "omw" { editor.tap(String(key)) }
    expect(editor.systemOffer?.output == "On my way","initial saved shortcut")
    reads = 0
    settings.previews = false
    editor.beginSession(settings)
    expect(reads == 0 && editor.options.isEmpty && editor.systemOffer == nil && !editor.preferences.previews,
           "forget old field before checking new document permissions")
    host = ""
    editor.field = .credential
    editor.predictions = false
    editor.refresh(external:true)
    for key in "omw" { editor.tap(String(key)) }
    expect(editor.options.isEmpty && editor.systemOffer == nil,"keep cached shortcuts out of credentials")
    editor.field = .normal
    editor.predictions = true
    func offer(_ raw:String) {
        host = ""
        editor.apply(settings)
        for key in raw { editor.tap(String(key)) }
    }
    offer("omw")
    expect(editor.systemOffer?.output == "On my way","retain unchanged shortcuts after a field switch")
    settings.imported = [AppleEntry("omw","Just leaving")!]
    offer("omw")
    expect(editor.systemOffer?.output == "Just leaving","invalidate edited shortcut with same identifier")
    offer("ducki")
    expect(editor.options.first == "Ducking","retain saved prefixes when imports change")
    settings.words = ["Duckington"]
    offer("ducki")
    expect(editor.options.first == "Duckington","refresh edited personal prefix")
    settings.words = []
    offer("ducki")
    expect(editor.options.isEmpty,"forget deleted personal prefix")
}
do {
    expect(typeLine("PIZZA",prefix:"Get ") == "Get PIZZA","emoji is opt-in per word")
    let pizza = typing.emojiSuggestion!
    expect(pizza.emoji == "🍕","case insensitive emoji")
    typing.chooseEmoji(pizza)
    expect(text == "Get 🍕" && typing.undoLast() && text == "Get PIZZA","replace and undo emoji")
    _ = typeLine("lol ")
    let laugh = typing.emojiSuggestion!
    typing.chooseEmoji(laugh)
    expect(text == "lol 😂" && typing.undoLast() && text == "lol ","space keeps word")
    _ = typeLine("")
    // An earlier test taught this keyboard to replace the "hello" swipe.
    typing.swipe(Layout.path("coffee"),fallback:"c")
    expect(typing.options.count > 1 && typing.emojiSuggestion?.emoji == "☕️","keep swipe alternatives")
    if let match = typing.emojiSuggestion { typing.chooseEmoji(match) }
    expect(text == "☕️ " && typing.undoLast() && text == "coffee ","preserve swipe space")
    _ = typeLine("pizza")
    text = "Other pizza"
    typing.chooseEmoji(pizza)
    expect(text == "Other pizza","stale emoji button")
    typing.refresh()
    typing.canReplace = { false }
    typing.chooseEmoji(pizza)
    expect(text == "Other pizza","protect cursor in word")
    typing.canReplace = { true }
    for input in ["pizz","hotdog","me@pizza","https://pizza","123pizza","pizza  "] {
        expect(EmojiSuggestion(input,committed:false) == nil,"no partial emoji "+input)
    }
    typing.field = .email
    expect(typing.emojiSuggestion == nil,"no email emoji")
    typing.field = .normal
    typing.predictions = false
    expect(typing.emojiSuggestion == nil,"no emoji without predictions")
    typing.predictions = true
    var settings = typing.preferences
    settings.emojiSuggestions = false
    typing.apply(settings)
    expect(typing.emojiSuggestion == nil,"emoji toggle")
    typing.apply(Preferences())
}
for literal in ["heyyy", "noooo", "yall", "SRE", "NASA", "GPU", "API", "LLMs", "XQZ", "iOS", "iPhone", "OpenAI", "ChatGPT", "SwiftUI", "GPT4o", "TEH", "ThW", "wRoLd", "tbh", "frfr", "idk", "ngl", "finna", "ain't", "y'all", "yaar", "nahi", "prolly", "tryna", "workin", "ion", "imma", "lowkey", "deadass", "we finna go", "she be working", "they been done", "he stay ready", "I ain't even tryna go", "IYKYK", "gome", "https://teh", "a@teh"] {
    expect(typeLine(literal+" ") == literal+" ","preserve "+literal+" got "+text)
}
for (input,desired) in [("teh ","the "),("i wqs goinf ","i was going "),("we finna go tomorow.","we finna go tomorrow."),("she be workign ","she be working "),("going gome ","going home "),("was gome ","was gone "),("goingbto ","going to "),("thnaks!","thanks!")] {
    let result = typeLine(input)
    expect(result == desired,input+" gave "+result)
}
_ = typeLine("wrold ")
expect(typing.undoLast() && text == "wrold","undo")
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
// Exercise the same per-controller indexes used by the extension throughout
// the full prediction suite. Personal overlays must stay local to the editor.
let bundled = Predictor(try String(contentsOfFile:"Engine/model.tsv",encoding:.utf8),directory:URL(fileURLWithPath:"Engine"))
let expanded = Predictor(base:bundled)
expect(bundled.canRetryErasedSwap("Exatc",correction:"Exact"),"retry an unambiguous swap after erasing")
for (raw,word) in [("wierd","wired"),("hatse","haste"),("boerd","bored"),("phoen","phone"),("wrold","world"),
                   ("wires","worse"),("ig","if"),("idk","ilk"),("FBI","fib")] {
    expect(!bundled.canRetryErasedSwap(raw,correction:word),"keep rejection for ambiguous or protected "+raw)
}
#if DUCKING_TEST_FIXTURES
expect(bundled.verifyStrokeStorage(),"compact spelling filter retains swipe geometry, bonuses and stride")
#endif
do {
    // Reference alignment deliberately retains the whole matrix and
    // consults the profile at every cell, even across the keyboard.
    func fullFit(_ raw:String, _ word:String, _ taps:[TouchProfile.Tap], _ profile:TouchProfile) -> Double {
        let a = Array(raw), b = Array(word)
        var costs = Array(repeating:Array(repeating:0.0,count:b.count+1),count:a.count+1)
        for i in 0...a.count { costs[i][0] = Double(i) }
        for j in 0...b.count { costs[0][j] = Double(j) }
        for i in a.indices {
            let tap = taps.count == a.count ? taps[i] : TouchProfile.Tap(point:Layout.centers[a[i]]!,fast:false)
            for j in b.indices {
                let target = profile.center(b[j],fast:tap.fast,origin:tap.origin)!
                let penalty = a[i] == b[j] ? 0 : min(2,tap.point.distance(target))
                var best = min(costs[i][j]+penalty, costs[i+1][j]+1, costs[i][j+1]+1)
                if i > 0 && j > 0 && a[i] == b[j-1] && a[i-1] == b[j] {
                    best = min(best,costs[i-1][j-1]+0.75)
                }
                costs[i+1][j+1] = best
            }
        }
        return costs[a.count][b.count]
    }
    var trained = TouchProfile()
    let letters = Calibration.text
    for i in 0..<24 {
        let shifted = letters.map { c -> TouchProfile.Tap in
            let p = Layout.centers[c]!
            return .init(point:Point(p.x+0.37,p.y-0.14),fast:i%3 != 0,origin:Point(2,1))
        }
        trained.learn(shifted,word:letters)
    }
    for profile in [TouchProfile(),trained] {
        var tested = 0
        for raw in ["wrold","hellp","tommorow","reciever","securitt","enviornment","keybaord","tehcnolpgy"] {
            let taps = raw.enumerated().map { i,c -> TouchProfile.Tap in
                let p = Layout.centers[c]!
                return .init(point:Point(p.x+0.24,p.y),fast:i%3 != 0,origin:Point(2,1))
            }
            for samples in [taps,[]] {
                for (word,x) in bundled.tapCandidates(raw,previous:"the",taps:samples,profile:profile) {
                    expect(x[4] == fullFit(raw,word,samples,profile),"preserve full tap alignment for \(raw) and \(word)")
                    tested += 1
                }
            }
        }
        expect(tested >= 8,"exercise tap alignment with and without contact coordinates")
    }
}
do {
    let first = Predictor(base:bundled)
    first.setPersonal(["Patchpilot","Wouldnt"])
    let second = Predictor(base:bundled)
    let path = Predictor.sample(Layout.path("patchpilot"))
    expect(first.swipe(path).contains("Patchpilot"),"session includes its chosen name")
    expect(!second.swipe(path).contains("Patchpilot") && !bundled.swipe(path).contains("Patchpilot"),
           "keep personal swipes out of other sessions")
    for raw in ["","w","wo","woul","wouldnt","hellp","ig","idk","API","didn","wrold"] {
        for left in ["","good","the","we"] {
            expect(second.suggest(raw,after:left) == bundled.suggest(raw,after:left),
                   "shared base preserves suggestion ranking")
        }
    }
}
do {
    func contact(_ raw:String, _ index:Int, _ dx:Double) -> String? {
        var path = Layout.path(raw)
        let q = path[index]
        path[index] = Point(q.x+dx,q.y)
        let taps = path.map { TouchProfile.Tap(point:$0,fast:true) }
        return expanded.correction(raw,after:"",taps:taps,profile:TouchProfile())
    }
    expect(contact("snarttly",1,0.45) == "smartly","border hit with internal repeat")
    expect(contact("snarttly",1,0) == nil,"central hit lacks evidence for internal repeat")
    expect(contact("sopilrd",5,-0.45) == "spoiled","border hit with reversal")
    expect(contact("sopilrd",5,0.45) == nil,"border in the wrong direction")
    expanded.setPersonal(["Wouldnt"])
    expect(expanded.correction("wouldnt",after:"",taps:[],profile:TouchProfile()) == nil,
           "personal dictionary vetoes apostrophe")
    expanded.setPersonal([])
}
for term in ["Moltbook","Clawdbot","Moltbot","NanoClaw","Chinamaxxing"] {
    let raw = term.lowercased()
    expect(expanded.recognizes(raw),"recognize "+term)
    expect(expanded.correction(raw,after:"",taps:[],profile:TouchProfile()) == nil,"preserve "+term)
    expect(expanded.swipe(Layout.path(raw)).first?.lowercased() == raw,"swipe "+term)
}
// Synthetic rows from the named benchmark sets, after the same
// sub-point motion filter as Preference.swift. No personal traces.
do {
    let rows = try String(contentsOfFile:"Tests/LongSwipes.tsv",encoding:.utf8).split(separator:"\n")
    expect(rows.count == 8,"long swipe fixtures")
    for row in rows {
        let f = row.split(separator:"\t").map(String.init)
        precondition(f.count == 5)
        let xy = f[4].split(separator:" ").map { Double($0)! }
        precondition(xy.count.isMultiple(of:2))
        let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
        let prefix = f[2].split(separator:" ").map(String.init)
        let choices = expanded.swipe(path,after:prefix.last ?? "",phrasePrefix:prefix)
        expect(choices.first == f[3],"long swipe \(f[0]) row \(f[1]) expected \(f[3]) got \(choices)")
    }
}
// Each synthetic stroke is replayed unchanged with two different
// prefixes. A global preference for one of the spellings fails this test.
do {
    let rows = try String(contentsOfFile:"Tests/SwipeContext.tsv",encoding:.utf8).split(separator:"\n")
    expect(rows.count == 22,"contrasting swipe fixtures")
    for row in rows {
        let f = row.split(separator:"\t").map(String.init)
        precondition(f.count == 7 && f[3] != f[5])
        let xy = f[6].split(separator:" ").map { Double($0)! }
        precondition(xy.count.isMultiple(of:2))
        let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
        for i in [2,4] {
            let prefix = f[i].split(separator:" ").map(String.init)
            let choices = expanded.swipe(path,after:prefix.last!,phrasePrefix:prefix)
            if f[0] == "wide69", i == 2 {
                expect(choices.count == 3 && choices.contains(f[5]),"keep the other reading accessible for "+f[2])
            }
            expect(choices.first == f[i+1],"swipe \(f[0]) row \(f[1]) expected \(f[i]) \(f[i+1]) got \(choices)")
        }
    }
}
// A cursor passing the boundary is ambiguous. A deliberate path to
// the other key must still win even with a more common phrase available.
for (prefix,word) in [("turn","in"),("log","on"),("she","had"),("it","has")] {
    let keys = Layout.path(word)
    let stroke = Predictor.sample(keys)
    let options = expanded.swipe(stroke,after:prefix,phrasePrefix:[prefix])
    expect(options.first == word,"keep precise swipe for "+prefix+" "+word+" "+String(describing:options))
}
// A weak recovery can be offered without changing the insertion.
// Landing simulation, seed 642917, rows 1050 and 398.
do {
    for (context,first,alternative,samples) in [
        ("say","guy","hi","5.95479 1.2108 5.97388 1.27028 6.02149 1.18294 6.00302 1.1609 6.04055 1.18097 6.0704 1.13316 6.1361 1.10873 6.21724 1.05295 6.25354 0.95159 6.43356 0.82839 6.64286 0.60857 6.8033 0.47382 6.90628 0.4619 6.95258 0.38467 6.93779 0.279 6.84935 0.30794 6.74773 0.27281 6.54409 0.23176 6.34597 0.21009 6.08456 0.1405"),
        ("find","put","out","10.0 0.74875 9.88076 0.72438 9.54831 0.67883 9.35702 0.7306 9.1531 0.66292 8.9265 0.68416 8.68082 0.62528 8.23581 0.6051 7.75821 0.55427 7.38541 0.4535 7.07603 0.52975 6.88386 0.51731 6.8072 0.45358 6.66464 0.48262 6.38645 0.40269 5.92161 0.40627 5.4432 0.32393 4.97208 0.26315 4.77635 0.23256 4.70734 0.25929 4.6654 0.28994 4.57991 0.22263 4.50917 0.2742 4.52553 0.27133")
    ] {
        let xy = samples.split(separator:" ").map { Double($0)! }
        let path = stride(from:0,to:xy.count,by:2).map { Point(xy[$0],xy[$0+1]) }
        let choices = expanded.swipe(path,after:context,phrasePrefix:[context])
        expect(choices.first == first && choices.last == alternative,"recover a missed endpoint \(choices)")
    }
}
// Off-center and quick synthetic strokes. An independent key sequence
// can recover a word that was missing from all three geometric choices.
do {
    // search.py, row 2607
    let developer = [
        Point(2.55088,1.44444),Point(2.61694,1.44032),Point(2.55445,1.14497),Point(2.40703,0.79815),
        Point(2.99363,1.04091),Point(3.94656,1.87056),Point(4.07990,2.08339),Point(3.43281,0.99055),
        Point(4.51662,0.86483),Point(6.64263,1.23658),Point(8.21025,1.38034),Point(8.80285,1.28227),
        Point(8.84338,0.71254),Point(9.12673,0.45465),Point(9.18661,0.37285),Point(7.71070,0.47688),
        Point(4.46739,0.47819),Point(3.05001,0.49807),Point(3.18619,0.20930),Point(3.55922,0.19465),
        Point(3.85657,0.11333),
    ]
    let recovered = expanded.swipe(developer,after:"the",phrasePrefix:["the"])
    expect(recovered.first == "developer" && recovered.contains("door"),"recover developer and preserve door")
    // search.py, row 1373
    let carrier = [
        Point(3.76718,2.21940),Point(3.68936,2.24718),Point(3.42351,2.19309),Point(2.86586,2.17310),
        Point(2.21625,1.96507),Point(1.79558,1.82817),Point(1.64230,1.79418),Point(1.73211,1.62938),
        Point(1.99747,1.42909),Point(2.34393,1.06486),Point(2.92554,0.82710),Point(3.78002,0.82075),
        Point(3.77891,0.77257),Point(3.79987,0.81935),Point(3.83203,0.85613),Point(4.63988,0.77443),
        Point(5.47680,0.58201),Point(6.08148,0.68132),Point(6.04913,0.74481),Point(5.32032,0.82196),
        Point(4.34683,0.75908),Point(3.70524,0.81205),Point(3.21973,0.88931),Point(3.18352,0.95643),
        Point(3.38511,0.96371),Point(3.67261,0.84179),Point(4.01929,0.87269),Point(4.39498,0.98639),
        Point(4.49508,1.00593),
    ]
    let offered = expanded.swipe(carrier,after:"a",phrasePrefix:["a"])
    expect(offered.first == "father" && offered.last == "carrier","offer an uncertain path without changing the winner")
    // turns.py, row 996
    let layer = [
        Point(8.83100,1.15438),Point(8.62334,1.09515),Point(8.09048,1.24138),Point(7.04669,1.32617),
        Point(5.79005,1.41991),Point(3.73972,1.37631),Point(2.26283,1.37987),Point(2.58031,1.13337),
        Point(3.74675,0.55611),Point(4.65511,0.29399),Point(4.32010,0.31063),Point(3.47173,0.10528),
        Point(2.93414,0.24493),Point(2.70242,0.24303),Point(2.69259,0.26158),Point(2.71070,0.22690),
        Point(2.66178,0.20874),Point(2.68908,0.23996),Point(2.69979,0.26737),Point(2.68189,0.32380),
        Point(2.70923,0.26643),Point(2.90740,0.27541),Point(3.08458,0.33959),Point(3.12025,0.37378),
    ]
    expect(expanded.swipe(layer,after:"a",phrasePrefix:["a"]).first == "layer","protect a clear layer")
    // compact.py, row 364
    let quiz = [
        Point(1.28397,0.40398),Point(1.24540,0.38075),Point(1.34170,0.41587),Point(1.38413,0.40156),
        Point(1.42158,0.40419),Point(1.59639,0.45660),Point(2.03538,0.48648),Point(2.74761,0.52397),
        Point(3.80351,0.59769),Point(5.13670,0.78116),Point(6.26730,0.89708),Point(7.01938,1.00435),
        Point(7.38820,0.95896),Point(7.55587,0.98862),Point(7.55604,0.96436),Point(7.70157,1.02366),
        Point(7.81587,1.06408),Point(7.90344,1.06301),Point(8.04182,1.18077),Point(7.99460,1.15234),
        Point(8.03026,1.17306),Point(8.06524,1.21496),Point(8.01403,1.19970),Point(7.84294,1.24497),
        Point(7.65284,1.35050),Point(7.17723,1.41460),Point(6.54373,1.65318),Point(5.67295,1.84013),
        Point(4.32210,2.14747),Point(3.16964,2.43523),Point(2.46342,2.63308),Point(2.20399,2.72602),
        Point(2.16461,2.69355),Point(2.14338,2.71760),Point(2.06112,2.70136),
    ]
    expect(expanded.swipe(quiz,after:"a",phrasePrefix:["a"]).first == "quiz","protect a clear quiz")
    for word in ["rickrolling","memecoin","shapewear","superfood","promposal","letterboxing","neckbeards","shishito"] {
        expect(expanded.recognizes(word) && expanded.swipe(Layout.path(word)).first == word,"current vocabulary "+word)
    }
    expect(expanded.spelling("fafo") == "FAFO","canonical FAFO casing")
    expect(expanded.spelling("finetuning") == "finetuning","no internal capital in finetuning")
}
// Noisy short gestures from Benchmarks/Human/brief.py (default seed).
do {
    func choices(_ stroke:[Point], _ words:[String]) -> [String] {
        expanded.swipe(stroke,after:words.last ?? "",phrasePrefix:words)
    }
    let crossing = [Point(0.93812,1.83927),Point(1.07362,1.77081),Point(1.28712,1.74313),
        Point(1.77442,1.49530),Point(2.88209,1.00066),Point(3.42372,0.76707),
        Point(3.70165,0.68829),Point(3.90844,0.54512),Point(4.07087,0.53078),
        Point(4.13341,0.56473),Point(4.09925,0.49639)]
    let art = choices(crossing,["modern"])
    expect(art.first == "art" && art.contains("at"),"modern art with a brief stop near R")
    let shared = [Point(1.88113,1.87645),Point(2.30219,1.68853),Point(3.93409,1.25731),
        Point(6.20996,0.91904),Point(7.89152,0.76106),Point(7.99908,1.19030),
        Point(7.82784,2.02742),Point(7.47544,2.66044),Point(7.37059,2.66311)]
    expect(choices(shared,["sometime"]).first == "soon","sometime soon")
    expect(choices(shared,["our"]).first == "son","our son on the identical path")
    let past = [Point(6.38527,1.44907),Point(5.03945,1.41715),Point(2.85006,1.51259),
        Point(1.67702,1.43534),Point(2.00122,1.57520),Point(2.14074,1.55008)]
    expect(choices(past,["they","both"]).first == "had","agreement after they both")
    let request = [Point(0.40406,1.42682),Point(0.62616,1.45377),Point(1.12585,1.62338),
        Point(1.55710,1.60644),Point(2.09445,1.68013),Point(2.34748,1.80526),Point(2.54372,1.86021)]
    expect(choices(request,["please"]).first == "add","please add on a clipped stroke")
    expect(choices(Layout.path("as"),["please"]).first == "as","respect clear AS")
}
// Use the same imprecise gesture in several sentences. The final key
// lies between T, F and G (pair_context.py, default seed).
do {
    func readPair(_ path:[Point],_ prefix:String) -> String? {
        let words = Typing.swipeContext(prefix)
        return expanded.swipe(path,after:words.last ?? "",phrasePrefix:words).first
    }
    let middle = [
        Point(7.93307,0.10136),Point(7.81584,0.19247),Point(7.45319,0.3946),Point(6.84675,0.57556),
        Point(5.86247,0.67849),Point(5.17592,0.98764),Point(4.90032,1.16228)
    ]
    expect(readPair(middle,"What ") == "if","What if from context")
    expect(readPair(middle,"I know what ") == "it","I know what it from context")
    expect(readPair(middle,"Yeah ") == "ig","Yeah ig from context")
    expect(readPair(middle,"I know. What ") == "if","I know. What if from context")
    let reply = [
        Point(7.15969,0.3761),Point(7.03566,0.39672),Point(6.97722,0.4464),Point(6.32317,0.66005),
        Point(5.38689,1.00897),Point(4.83188,1.18396),Point(4.53925,1.24695),Point(4.49241,1.31261),
        Point(4.46115,1.29572),Point(4.4442,1.39018)
    ]
    expect(readPair(reply,"Yeah ") == "ig","Yeah ig from context")
    expect(readPair(reply,"Even ") == "if","Even if from context")
    let toggle = [
        Point(8.62341,0.42083),Point(8.43126,0.46501),Point(8.10961,0.77768),Point(7.75648,1.27252),
        Point(7.43185,1.55647),Point(7.25616,1.63689)
    ]
    expect(readPair(toggle,"Turn ") == "on","Turn on from context")
    expect(readPair(toggle,"") == "ok","ok from context")
    expanded.setPersonal(["IG"])
    expect(readPair(middle,"What ") == "IG","protect personal initials")
    expect(readPair(Layout.path("if"),"What ") == "if","keep a direct swipe beside saved initials")
    expanded.setPersonal([])
}
// Downsampled synthetic strokes from Human/modern.py. Repeat each
// ambiguous gesture with the same lift and a different preceding word.
do {
    func predict(_ path:[Point],_ previous:String) -> String? {
        expanded.swipe(path,after:previous,phrasePrefix:[previous]).first
    }
    let screenshots = [
        Point(1.621,1.444),Point(2.318,1.965),Point(3.471,2.208),Point(3.409,1.241),
        Point(2.929,0.677),Point(3.423,1.437),Point(6.006,2.382),Point(3.007,1.504),
        Point(3.577,1.353),Point(6.814,1.139),Point(7.624,0.715),Point(6.605,0.537),
        Point(4.252,0.533),Point(3.358,0.898),Point(2.302,1.331),Point(2.303,1.522)
    ]
    expect(predict(screenshots,"some") == "screenshots","some screenshots")
    expect(predict(screenshots,"i") == "screenshotted","i screenshotted")
    let developer = [
        Point(2.810,1.487),Point(2.478,0.913),Point(3.375,1.494),Point(4.184,2.261),
        Point(2.940,1.368),Point(6.237,1.288),Point(8.328,0.890),Point(8.654,0.606),
        Point(7.960,0.587),Point(4.809,0.435),Point(2.712,0.416),Point(2.818,0.550)
    ]
    expect(predict(developer,"a") == "developer","a developer")
    expect(predict(developer,"we") == "developed","we developed")
    let vibecoded = [
        Point(5.010,2.478),Point(6.661,1.068),Point(6.461,1.994),Point(4.109,1.375),
        Point(2.962,0.965),Point(4.558,1.862),Point(4.549,1.864),Point(5.884,1.363),
        Point(7.290,0.627),Point(3.401,0.952),Point(2.460,0.308),Point(2.532,0.794)
    ]
    expect(predict(vibecoded,"i") == "vibecoded","i vibecoded")
    expect(predict(vibecoded,"she") == "vibecodes","she vibecodes")
    let shared = [
        Point(1.673,1.173),Point(1.984,1.258),Point(3.384,1.331),Point(4.702,1.367),
        Point(4.622,1.513),Point(2.637,1.364),Point(2.012,1.228),Point(3.209,0.676),
        Point(2.643,0.324),Point(2.375,0.505),Point(2.544,0.790),Point(2.710,0.990)
    ]
    expect(predict(shared,"some") == "shared","some shared")
    expanded.setPersonal(["Vibecodes"])
    expect(predict(vibecoded,"i")?.lowercased() == "vibecodes","keep a saved spelling ahead of the ending model")
    expanded.setPersonal([])
}
// Simulated fast stroke 1204 from Benchmarks/Human/sequence.py. P and O
// are barely separated and the last two turns of "posted" are clipped.
do {
    let path = [
        Point(9.35626,0.77906),Point(9.17730,0.61227),Point(9.04388,0.52631),Point(8.97827,0.60171),
        Point(8.56891,0.57024),Point(7.62947,0.56889),Point(6.22206,0.81369),Point(4.83980,1.14821),
        Point(3.84782,1.25824),Point(2.91417,1.41954),Point(3.26717,1.28268),Point(4.00190,1.42438),
        Point(4.44716,1.20121),Point(4.43545,1.13102),Point(3.99735,0.95814),Point(3.44009,0.90379),
        Point(2.71868,0.88270),Point(2.53415,1.06055),Point(2.74915,1.56332),Point(2.71062,1.78629)
    ]
    let options = expanded.swipe(path,after:"i",phrasePrefix:["i"])
    expect(options.first == "posted" && options.contains("pushed"),"align skipped turns and keep the runner-up")
    var history = TypingHabits(nil)
    for _ in 0..<6 { history.record(["i","pushed"]) }
    expect(expanded.swipe(path,after:"i",habits:history,phrasePrefix:["i"]).first == "pushed",
           "keep the familiar phrase when the swipe is ambiguous")
    expect(expanded.isSpellingFragment("temperatur",of:"temperature"),"protect a clipped ending")
    expect(!expanded.isSpellingFragment("crosswind",of:"friend"),"allow a distinct longer word")
    expect(!expanded.isSpellingFragment("charge",of:"charger"),"allow a real shorter word")
    // Sparse samples alone should not replace a familiar long word
    // with an unusual alternative (simulation 3443).
    let sparse = [
        Point(3.98908,0.23073),Point(3.74060,0.26247),Point(3.14873,0.12961),Point(2.77153,0.19777),
        Point(2.39408,0.32268),Point(1.83106,0.59333),Point(1.31502,0.68997),Point(1.26548,1.12822),
        Point(1.79229,1.43552),Point(1.81233,1.42018),Point(1.79304,1.38509),Point(1.77902,1.43974),
        Point(1.79428,1.39089),Point(1.78718,1.47845),Point(1.75529,1.46112),Point(2.91844,1.73638),
        Point(4.20594,1.91161),Point(5.13848,2.15729),Point(5.27885,2.18326),Point(4.54327,2.07597),
        Point(3.27558,1.73997),Point(2.35796,1.54023),Point(1.99873,1.41632),Point(2.17090,1.31904),
        Point(2.66491,1.00821),Point(3.59688,0.94309),Point(4.93568,0.76019),Point(6.23382,0.45930),
        Point(6.81167,0.37173),Point(6.13743,0.42564),Point(4.55488,0.41222),Point(3.84612,0.79938),
        Point(4.62743,1.31164),Point(5.82072,1.78619),Point(6.40949,2.13997),Point(5.50527,1.94165),
        Point(3.75134,1.27203),Point(2.71099,0.95132),Point(2.09720,0.86495),Point(2.03865,0.92119),
        Point(2.15510,1.02122),Point(2.44609,1.23740),Point(2.58510,1.41889)
    ]
    expect(expanded.swipe(sparse,after:"it",phrasePrefix:["it"]).first == "transformed",
           "avoid an unsupported rare word")
}
for word in ["quantitative","microbiology","diffusion"] {
    expect(expanded.swipe(Layout.path(word)).first == word,"supplemental swipe "+word)
    expect(!expanded.recognizes(word),"swipe vocabulary must not change the tap dictionary")
}
// The mapped index is for swipes only. Check the entire path, including
// the last key of a longer word that could otherwise be lost at lift.
for word in ["turbocharger","grandfathered","crosswind","paperclip","boathouses","motorsports"] {
    let path = Layout.path(word)
    expect(expanded.swipe(path).first == word,"extended swipe "+word)
    let drift = path.enumerated().map { i,p in
        Point(p.x+0.14*sin(Double(i)),p.y+0.12*cos(Double(i)))
    }
    let options = expanded.swipe(drift)
    expect(options.first == word,"slight drift \(word): \(options)")
    expect(!expanded.recognizes(word),"extended vocabulary must not change taps "+word)
}
// Downsampled public FUTO swipe for "socially" (Training/FUTO-LICENSE.txt).
// A rare, sensitive term previously displaced the intended word.
do {
    let path = [
        Point(1.78823,1.94871),Point(1.84511,1.93299),Point(3.00242,1.47312),Point(5.20082,0.53372),
        Point(6.82303,0.56123),Point(7.21128,0.76169),Point(6.53865,1.56745),Point(4.41197,2.50685),
        Point(3.72450,2.62083),Point(4.06081,2.38500),Point(5.78442,1.28052),Point(7.22611,0.82458),
        Point(7.49566,0.84423),Point(7.00355,0.90319),Point(4.39713,0.97394),Point(1.47912,1.34341),
        Point(0.87079,1.54386),Point(1.09582,1.66178),Point(3.46238,1.87796),Point(6.78594,1.60675),
        Point(8.34881,1.81900),Point(8.86317,1.84259),Point(8.98187,1.85045),Point(8.95714,1.77577),
        Point(8.16334,1.45346),Point(6.15288,0.87174),Point(4.96589,0.62412),Point(4.82988,0.57695),
        Point(4.80268,0.57695),Point(4.80021,0.59267)
    ]
    let matches = expanded.swipe(path)
    expect(matches.first == "socially" && !matches.contains("suicidally"),"sensitive near miss: \(matches)")
}
// FUTO "some" (Training/FUTO-LICENSE.txt). A precise start and end
// should not automatically grant a specialist spelling priority.
do {
    let path = [
        Point(2.08558,1.43837),Point(2.08558,1.43837),Point(2.08558,1.43837),Point(2.62720,1.29750),
        Point(3.47831,1.03085),Point(4.39977,0.81954),Point(5.42673,0.60321),Point(6.50997,0.44724),
        Point(7.22743,0.38184),Point(7.63540,0.35669),Point(7.91677,0.33656),Point(8.10668,0.33153),
        Point(8.17702,0.34662),Point(8.19109,0.42712),Point(8.08558,0.60824),Point(7.81125,0.88998),
        Point(7.43845,1.24216),Point(7.10082,1.65471),Point(6.83353,2.04713),Point(6.66471,2.31378),
        Point(6.60141,2.41440),Point(6.50293,2.54018),Point(6.39742,2.60558),Point(6.05979,2.57540),
        Point(5.58851,2.39931),Point(5.04689,2.12763),Point(4.56155,1.84086),Point(4.17468,1.59433),
        Point(3.85111,1.36290),Point(3.52052,1.13147),Point(3.19695,0.88495),Point(2.94373,0.69377),
        Point(2.76084,0.56296),Point(2.63423,0.48749),Point(2.54279,0.44724),Point(2.50762,0.43215),
        Point(2.49355,0.42712),Point(2.48652,0.42712)
    ]
    let matches = expanded.swipe(path,after:"follows",phrasePrefix:["data","follows"])
    expect(matches.first == "some","protect a common short word: \(matches)")
}
for word in ["smartwatch","audiobook","afterparty","photobomb","screenshotting","copypasta",
             "deepfaking","deplatforming","oversharing","socialmaxxing","fibermaxxers"] {
    expect(expanded.recognizes(word),"recognize current term "+word)
    expect(expanded.swipe(Layout.path(word)).first == word,"swipe current term "+word)
}
do {
    let path = Layout.path("paperclip")
    expanded.setPersonal(["PaperClip"])
    expect(expanded.swipe(path).first == "PaperClip","personal case wins over the extended index")
    expanded.setPersonal([])
    expect(expanded.swipe(path).first == "paperclip","reset personal case")
}
expect(expanded.suggest("",after:"me",phrasePrefix:["let","me"]).first == "know","let me know")
expect(expanded.suggest("",after:"you",phrasePrefix:["see","you"]).contains("soon"),"see you soon")
expect(expanded.suggest("",after:"you",phrasePrefix:["have","you"]).contains("been"),"have you been")
do {
    let saved = text
    text = "Let me "
    typing.refresh()
    expect(typing.options.first == "know","context in the live prediction strip")
    text = "Let me. "
    typing.refresh()
    expect(!typing.options.contains("know"),"sentence boundary resets the prediction strip")
    text = saved
    typing.refresh()
}
do {
    let saved = text
    for (context,word) in [("vibe","coding"),("aura","farming"),("harness","engineering"),
                           ("let me","know"),("agentic","workflows"),("parallel","subagents")] {
        _ = typeLine("",prefix:context+" ")
        for letter in word.dropLast() {
            typing.tap(String(letter))
            expect(typing.displayedOptions.contains(word),"keep "+word+" visible after "+text)
            expect(typing.displayedOptions.first == typing.literal,"keep the literal on the left")
        }
        typing.choose(word)
        expect(text == context+" "+word+" ","accept only the completion for "+word)
    }
    // A single bad tap in a prefix should still leave a usable
    // continuation. Only the selection replaces the original fragment.
    for (context,partial,word) in [("vibe","cdoi","coding"),("vibe","cofi","coding"),
                                  ("vibe","coi","coding"),("vibe","coddi","coding"),
                                  ("parallel","suabge","subagents"),("ive","nevve","never"),
                                  ("take a","breea","break"),("catch a","traai","train")] {
        let prefix = context+" "
        _ = typeLine(partial,prefix:prefix)
        expect(text == prefix+partial && typing.displayedOptions.first == partial,"preserve "+partial)
        expect(typing.displayedOptions.contains(word),"recover "+word+" after "+partial)
        typing.choose(word)
        expect(text == prefix+word+" ","accept "+word+" after "+partial)
    }
    // The same taps can have different winners. The literal stays
    // on the left and both suggestions remain tap-to-accept.
    for (prefix,fragment,other,word) in [
        ("good ","mon","money","morning"),("semantic ","ser","service","search"),
        ("context ","wid","wide","window"),("catch a ","tri","tried","train"),
        ("has been ","knw","knew","known"),("he ","knw","knows","knew"),
        ("i ","knw","knew","know"),("save ","mon","months","money"),
        ("customer ","ser","serious","service"),("take a ","tri","tried","trip")
    ] {
        _ = typeLine(fragment,prefix:prefix)
        expect(typing.highlightedOption == word,"highlight "+word+" in "+text)
        expect(typing.displayedOptions == [fragment,word,other],"finish "+text+" "+String(describing:typing.displayedOptions))
        expect(text == prefix+fragment,"leave a possible missing letter uncommitted")
        typing.choose(word)
        expect(text == prefix+word+" ","accept contextual completion "+word)
    }
    _ = typeLine("subu",prefix:"in the ")
    expect(typing.displayedOptions.contains("suburb"),"keep four matching taps ahead of subject")
    _ = typeLine("mon",prefix:"save ")
    expect(!typing.displayedOptions.contains("morning"),"avoid unrelated morning suggestion")
    _ = typeLine("mon",prefix:"good. ")
    expect(!typing.displayedOptions.contains("morning"),"do not cross a sentence boundary to finish mon")
    _ = typeLine("MON",prefix:"good ")
    expect(typing.displayedOptions == ["MON"],"keep uppercase input protected from completion")
    _ = typeLine("cdoi",prefix:"vibe ")
    expect(typing.highlightedOption == "coding","highlight a contextual repair")
    typing.tap(" ")
    expect(text != "vibe coding ","space does not commit an unfinished completion")
    _ = typeLine("CDOI",prefix:"vibe ")
    expect(typing.displayedOptions == ["CDOI"],"preserve an uppercase initialism")
    for raw in ["ig","idk","frfr","iykyk","fam"] {
        expect(typeLine(raw+" ",prefix:"aura ") == "aura "+raw+" ","protect "+raw)
    }
    for raw in ["cdoé","co'i","co’ii","ābcd","abßd","ca👋r","🦆"] {
        _ = expanded.suggest(raw,after:"vibe",phrasePrefix:["vibe"])
    }
    _ = typeLine("k",prefix:"let me ")
    expect(typing.highlightedOption == "know" && text == "let me k","highlight a continuation without editing")
    typing.tap(" ")
    expect(text == "let me k ","space keeps a shortcut")
    _ = typeLine("k",prefix:"let me. ")
    expect(!typing.displayedOptions.contains("know"),"no completion across a sentence boundary")
    _ = typeLine("eng",prefix:"harness. ")
    let neutral = typing.displayedOptions
    _ = typeLine("eng")
    expect(typing.displayedOptions == neutral,"ignore the old cue for longer prefixes")
    _ = typeLine("")
    typing.swipe(Layout.path("vibe"),fallback:"v")
    typing.tap("c")
    expect(text == "vibe c" && typing.highlightedOption == "coding","continue after swiping the cue")
    typing.choose("coding")
    expect(text == "vibe coding ","complete a mixed swipe and tap phrase")
    typing.predictions = false
    _ = typeLine("c",prefix:"vibe ")
    expect(typing.displayedOptions.isEmpty && typing.highlightedOption == nil,"honor disabled predictions")
    typing.predictions = true
    text = saved
    typing.refresh(external:true)
}
for (cue,end) in [("vibe","coding"),("agentic","workflows"),("context","window"),
                  ("aura","farming"),("harness","engineering"),("pull","request"),
                  ("hydration","break"),("scroll","fatigue"),("weather","whiplash")] {
    expect(expanded.suggest("",after:cue,phrasePrefix:[cue]).contains(end),"predict "+cue+" "+end)
}
for term in ["skibidi","ragefarming","doomspending","deinfluencer","vibecode","screenshotted","fandom",
             "tasteslop","frictionmaxxing","algospeak","moodboard","compaction","vibecoders",
             "birthdayzilla","bridezilla","wildflowering","turbodating","pinger","pingers","larper",
             "friendslop","firewave","tokenmaxxing","nonnamaxxing","swicy","fricy","carspreading"] {
    expect(expanded.recognizes(term),"recognizes "+term)
    expect(expanded.swipe(Layout.path(term)).first?.lowercased() == term,"swipe "+term)
    expect(typeLine(term+" ",prefix:"a ") == "a "+term+" ","keep "+term)
}
// Filtered public FUTO development traces, used for regression only.
// Copyright (c) 2025 FUTO. See Training/FUTO-LICENSE.txt.
do {
    func checkTurn(_ prefix:String,_ expected:String,_ points:[Point]) {
        let words = prefix.split(separator:" ").map(String.init)
        let choices = expanded.swipe(points,after:words.last!,phrasePrefix:words)
        expect(choices.first == expected,"rounded turn after "+prefix+" should give "+expected+" in "+String(describing:choices))
    }
    checkTurn("most of","these",[
        Point(4.58289,0.38607),Point(4.55062,0.37507),Point(4.74676,0.70520),Point(4.94041,1.30770),
        Point(4.95531,1.62683),Point(4.90565,1.77814),Point(4.72441,1.78089),Point(4.41158,1.71211),
        Point(3.91254,1.55805),Point(3.28688,1.29944),Point(2.74315,0.97481),Point(2.36080,0.70245),
        Point(2.16218,0.56214),Point(2.13983,0.56765),Point(2.15473,0.61166),Point(2.13238,0.80149),
        Point(2.02066,1.18390),Point(1.96852,1.51403),Point(1.99335,1.77539),Point(2.00328,1.86342),
        Point(2.02811,1.81665),Point(2.03307,1.59931),Point(2.04052,1.43425),Point(2.09514,1.03534),
        Point(2.12990,0.75747),Point(2.15969,0.61717),Point(2.19197,0.61442),Point(2.21928,0.63367)
    ])
    checkTurn("the fainter","stars",[
        Point(1.73623,1.45011),Point(1.78312,1.45011),Point(1.85815,1.45011),Point(1.94256,1.45011),
        Point(2.49590,1.42327),Point(2.97421,1.31595),Point(3.44314,1.14824),Point(3.89332,0.95371),
        Point(4.09027,0.86650),Point(4.39977,0.68538),Point(4.50293,0.61159),Point(4.57796,0.49085),
        Point(4.54045,0.46401),Point(4.51231,0.44389),Point(4.41852,0.43047),Point(4.09027,0.42376),
        Point(3.55569,0.43718),Point(2.88042,0.51097),Point(2.28957,0.66526),Point(2.08324,0.73905),
        Point(1.59555,0.95371),Point(1.38921,1.08787),Point(1.27667,1.17507),Point(1.22040,1.22203),
        Point(1.19226,1.25557),Point(1.23916,1.26228),Point(1.34232,1.22874),Point(1.49238,1.17507),
        Point(1.66120,1.12141),Point(1.90504,1.06104),Point(2.32708,0.94029),Point(2.95545,0.75246),
        Point(3.53693,0.56463),Point(4.00586,0.42376),Point(4.08089,0.41035),Point(4.11841,0.41706),
        Point(4.08089,0.45731),Point(4.02462,0.52439),Point(3.96835,0.57805),Point(3.71512,0.78600),
        Point(3.48066,0.96041),Point(3.32122,1.05433),Point(2.79601,1.34949),Point(2.64596,1.42327),
        Point(2.30832,1.58427),Point(2.23329,1.60440),Point(2.11137,1.62452)
    ])
    checkTurn("important being","social",[
        Point(1.99052,1.99183),Point(2.10900,1.88615),Point(2.60664,1.74523),Point(3.19905,1.53385),
        Point(3.98104,1.28725),Point(4.83412,1.04064),Point(5.66351,0.84688),Point(6.42180,0.74119),
        Point(6.99052,0.74119),Point(7.29858,0.84688),Point(7.41706,1.02303),Point(7.44076,1.19917),
        Point(7.32227,1.44578),Point(6.82464,1.78046),Point(6.18483,2.15037),Point(5.54502,2.50266),
        Point(4.92891,2.81972),Point(4.33649,3.03110),Point(3.86256,3.13679),Point(3.57820,3.15440),
        Point(3.48341,3.11917),Point(3.48341,2.89018),Point(3.64929,2.52028),Point(4.07583,2.09752),
        Point(4.71564,1.65716),Point(5.45024,1.30486),Point(6.20853,1.09349),Point(6.89573,0.95257),
        Point(7.41706,0.89972),Point(7.77251,0.88211),Point(7.89100,0.88211),Point(7.77251,0.88211),
        Point(7.29858,0.98780),Point(6.58768,1.12872),Point(5.87678,1.26963),Point(5.16588,1.37532),
        Point(4.43128,1.48101),Point(3.72038,1.60431),Point(3.10427,1.74523),Point(2.60664,1.92138),
        Point(2.36967,2.06229),Point(2.36967,2.11514),Point(2.44076,2.13275),Point(2.63033,2.15037),
        Point(2.98578,2.15037),Point(3.45972,2.09752),Point(4.09953,1.99183),Point(4.81043,1.88615),
        Point(5.52133,1.79807),Point(6.30332,1.74523),Point(7.03791,1.69239),Point(7.74882,1.67477),
        Point(8.36493,1.67477),Point(8.81517,1.67477),Point(9.09953,1.67477),Point(9.26540,1.67477)
    ])
    for word in ["starts","suicidal","the","those","beehive","timebox"] {
        expect(expanded.swipe(Layout.path(word)).first == word,"respect clear spelling of "+word)
    }
}
// Development strokes with an off-center turn or an early lift.
// A short article should still leave the shorthand reading selectable.
do {
    let article = [Point(4.78,0.58),Point(4.94,0.65),Point(5.21,0.76),Point(6.12,1.26),
                   Point(6.37,1.47),Point(6.19,1.48),Point(4.60,1.15),Point(3.75,0.95),Point(3.52,0.94)]
    let options = expanded.swipe(article)
    expect(options.first == "the" && options.contains("tmr"),"recover the and retain tmr: \(options)")
    let initials = [Point(5.80,2.76),Point(5.85,2.68),Point(5.73,2.57),Point(5.54,2.36),
                    Point(4.79,1.48),Point(4.25,0.89),Point(3.85,0.80),Point(2.67,0.78),
                    Point(2.01,0.88),Point(1.89,0.85),Point(1.76,0.82),Point(1.66,0.81)]
    expect(expanded.swipe(initials).first == "btw","recognize an offset BTW")
    let name = [Point(0.96,1.83),Point(1.06,1.87),Point(1.15,1.89),Point(2.90,2.00),
                Point(4.99,2.16),Point(6.23,2.17),Point(6.66,2.33),Point(6.29,2.27),
                Point(5.06,2.05),Point(1.49,1.50),Point(1.31,1.60),Point(1.25,1.52)]
    expect(expanded.swipe(name).first?.lowercased() == "anna","recognize a return to A")
    for w in ["tmr","tbr","tbf","ig","idk","anna","anne","and","the"] {
        expect(expanded.swipe(Layout.path(w)).first?.lowercased() == w,"preserve a clear "+w)
    }
}
// The same polyline travels past T or slows down to hit it.
// Change only the spacing between samples, keeping both endpoints.
do {
    func crossing(_ power:Double) -> [Point] {
        let knot = Point(4.5,0.74)
        return (-6...6).map { step in
            let target = step < 0 ? Point(7.5,0.5) : Point(2,1.5)
            let t = pow(abs(Double(step)/6),power)
            return Point(knot.x+t*(target.x-knot.x),knot.y+t*(target.y-knot.y))
        }
    }
    expect(expanded.swipe(crossing(1)).first == "is","passing through the middle key")
    expect(expanded.swipe(crossing(1.8)).first == "its","deliberate visit to the middle key")
    let three = [Point(4.42,0.61),Point(4.56,0.64),Point(4.90,0.84),Point(5.65,1.30),
                 Point(5.88,1.42),Point(5.91,1.46),Point(5.75,1.47),Point(5.31,1.19),
                 Point(4.25,0.73),Point(3.70,0.54),Point(3.50,0.42),Point(3.32,0.36),
                 Point(3.10,0.47),Point(2.89,0.59),Point(2.85,0.70),Point(2.85,0.73),Point(2.77,0.77)]
    let result = expanded.swipe(three,after:"all",phrasePrefix:["all"])
    expect(result.first == "three" && result.contains("the"),"deliberate R keeps the shorter choice accessible")
    expect(expanded.swipe(Layout.path("the"),after:"all",phrasePrefix:["all"]).first == "the","clear article")
    expect(VisitRanker.extra(VisitRanker.path("we"),VisitRanker.path("were")) == 2,"return to E")
    expect(VisitRanker.extra(VisitRanker.path("three"),VisitRanker.path("there")) == 2,"extra E before R")
    expect(VisitRanker.extra(VisitRanker.path("is"),VisitRanker.path("if")) == nil,"different endpoint")
}
// Sparse development strokes with rounded turns. The timing pass
// distinguishes these from "computer" and "worker", respectively.
do {
    let compiler = [Point(4.76,2.77),Point(7.65,1.02),Point(8.57,0.98),Point(8.16,2.54),Point(9.25,0.10),
                    Point(8.16,0.26),Point(9.30,0.66),Point(5.61,0.47),Point(3.41,0.22),Point(4.23,0.10)]
    let worktree = [Point(1.81,0.58),Point(6.66,0.44),Point(7.41,0.39),Point(4.50,0.44),Point(7.91,1.44),
                    Point(7.25,1.12),Point(4.86,0.28),Point(3.99,0.54),Point(3.57,0.51),Point(3.48,0.45)]
    expect(expanded.swipe(compiler,after:"the",phrasePrefix:["the"]).first == "compiler","rounded compiler")
    expect(expanded.swipe(worktree,after:"a",phrasePrefix:["a"]).first == "worktree","rounded worktree")
}
for term in ["copium","isekai","roguelike","roguelikes","roguelite","roguelites","femtech",
             "timebox","timeboxed","timeboxes","timeboxing","swiftie","swifties","trekkie","trekkies","beyhive",
             "subagent","subagents","agentic","autofill","microdrama","ragebait","slopaganda","vibecoding","doomerism","worktree"] {
    expect(expanded.recognizes(term),"recognized modern term "+term)
    expect(expanded.swipe(Layout.path(term)).first?.lowercased() == term,"modern swipe "+term)
}
for word in ["syntax","reboot","faucet","zoning","pixel","observatory","astrophysics","cardiovascular","intercontinental","sustainability"] {
    expect(expanded.swipe(Layout.path(word)).first == word,"distinctive long path "+word)
}
for term in ["clanker","glazing","larping","mewing","ragebaiting","doomscrolled","openclaw","reranker","workspaces","sidequest"] {
    expect(expanded.recognizes(term),"contemporary vocabulary "+term)
    expect(expanded.swipe(Layout.path(term)).first?.lowercased() == term,"contemporary swipe "+term)
    expect(typeLine(term+" ",prefix:"a ") == "a "+term+" ","preserve typed term "+term)
}
expect(Typing.swipeContext("he said I’m on ") == ["i'm","on"],"normalize contractions")
expect(Typing.swipeContext("please turn. ") == [],"swipe context stops at a sentence boundary")
expect(Typing.swipeContext("take off\nTurn ") == ["turn"],"new line resets swipe context")
for document in ["", "two  words    ", "he said I’m on ", "abc.  it's  déjà vu", "hi 👋🏽 hello\nTry me",
                 "e\u{301}lan, 中文 now ", String(repeating:"one two  three ",count:9),String(repeating:"x",count:105)] {
    for count in 0...document.count {
        let prefix = document.suffix(96).dropLast(count)
        let adjacent = prefix.reversed().prefix { $0.isLetter || $0 == " " || $0 == "'" || $0 == "’" }
        let expected = String(adjacent.reversed()).split(separator:" ").suffix(2).map {
            String($0).lowercased().replacingOccurrences(of:"’",with:"'")
        }
        expect(Typing.swipeContext(document,dropping:count) == expected,"bounded two-word context at \(count)")
    }
}
expect(expanded.swipe(Layout.path("met"),after:"we",phrasePrefix:["we"]).first == "met","sentence opening we met")
expect(expanded.swipe(Layout.path("met"),after:"we",phrasePrefix:["can","we"]).first == "meet","can we meet")
expect(expanded.swipe(Layout.path("meet"),after:"we",phrasePrefix:["when","we"]).first == "met","when we met")
expect(expanded.swipe(Layout.path("of"),after:"turn").first == "off","turn off with no double trace")
expect(expanded.swipe(Layout.path("of"),after:"out").first == "of","out of")
for (phrase,stroke,expected) in [("can you","fed","feed"),("i've","feed","fed"),
                                   ("please","fed","feed"),("already","feed","fed"),
                                   ("mountain","dew","dew"),("morning","dew","dew"),
                                   ("olive","oil","oil"),("out","of","of")] {
    let cue = phrase.split(separator:" ").map(String.init)
    let choices = expanded.swipe(Layout.path(stroke),after:cue.last!,phrasePrefix:cue)
    expect(choices.first == expected,"short turn after \(phrase): \(choices)")
}
expect(expanded.swipe(Layout.path("oil")).first == "oil","common word oil")
expect(!expanded.swipe(Layout.path("dew")).contains("dew"),"reserve uncommon short words for context")
expect(expanded.swipe(Layout.path("met"),after:"we").contains("met"),"keep close alternative")
// The finger can follow exactly the same path in each pair.
for (context,shape,want) in [
    ("me","to","too"), ("send me","to","to"), ("way","to","too"),
    ("the way","to","to"), ("try not","to","to"), ("part","of","of"),
    ("the power","of","of"), ("switch them","of","off"), ("lights","of","off"),
    ("the back","of","of"), ("back","of","off"), ("would you","met","meet"),
    ("have they","met","met"), ("when they","met","met"), ("did you","met","meet"),
    ("has she","met","met"), ("could we","lose","lose"), ("came","lose","loose"),
    ("how you","feel","feel")
] {
    let prefix = context.split(separator:" ").map(String.init)
    let matches = expanded.swipe(Layout.path(shape),after:prefix.last!,phrasePrefix:prefix)
    expect(matches.first == want,"same-key spelling: \(context) \(want) got \(matches)")
}
expect(expanded.recognizes("cryptic"),"recognition dictionary loads")
expect(expanded.suggest("api").contains("API"),"optional canonical acronym")
// T through Y toward P, then back toward O. The same ambiguous trace
// should keep the short word by default and respond to sentence context.
do {
    let glide = [4.55,4.817,5.085,5.353,5.62,6.44,7.26,8.08,8.9,8.75,8.6,8.45,8.3]
        .map { Point($0,0.58) }
    expect(expanded.swipe(glide).first == "to","default to the common spelling")
    let alternatives = expanded.swipe(glide,after:"a",phrasePrefix:["made","a"])
    expect(alternatives.first == "typo" && alternatives.contains("to"),"typo after an article: \(alternatives)")
    for (prompt,expected) in [("made a ","typo"), ("i want ","to"), ("i'm going ","to")] {
        typing.endSession()
        text = prompt
        typing.refresh(external:true)
        typing.swipe(glide,fallback:"t")
        expect(text == prompt+expected+" ","contextual glide: \(text)")
    }
    typing.endSession()
    text = ""
    typing.refresh(external:true)
    for word in ["fork","form","edit","exit","typo","debug","fonts","italic"] {
        let matches = expanded.swipe(Layout.path(word))
        expect(matches.first == word,"specific motion \(word): \(matches)")
    }
}
// An off-center R can still anchor a precise turn through A and N.
// Retain the original guess for correction with one tap.
do {
    let trace = [Point(3.76,0.66),Point(3.66,0.70),Point(3.61,0.65),Point(3.42,0.81),
                 Point(2.87,0.84),Point(1.89,1.13),Point(1.59,1.36),Point(1.49,1.47),
                 Point(1.78,1.56),Point(2.81,1.83),Point(4.84,2.22),Point(5.98,2.47),
                 Point(6.42,2.37),Point(7.01,2.23),Point(7.71,1.64),Point(8.07,1.40),
                 Point(8.17,1.31),Point(8.25,1.27)]
    let result = expanded.swipe(trace,after:"my",phrasePrefix:["my"])
    expect(result.first == "rank" && result.contains("tank"),"recover rank and keep tank: \(result)")
    for word in ["rank","tank","clip","quiz","logo","memo","grip","font","folk"] {
        let options = expanded.swipe(Layout.path(word))
        expect(options.first == word,"clear compact swipe \(word): \(options)")
    }
    var memory = EditMemory(nil)
    memory.teachSwipe(Predictor.sample(trace),from:"rank",to:"tank",prefix:["my"])
    let learned = expanded.swipe(trace,after:"my",memory:memory,phrasePrefix:["my"])
    expect(learned.first == "tank","explicit correction outweighs recovery: \(learned)")
}
// Common swipe mode filters both winners and alternatives. A brief
// overshoot through O or U should still produce the greeting.
do {
    for trace in ["hi","hui","huo","hoi","hio","huoi"] {
        let guesses = expanded.swipe(Layout.path(trace))
        let dense = Predictor.sample(Layout.path(trace))
        expect(expanded.swipe(dense).first == "hi","sampled overshoot "+trace)
        expect(guesses.first == "hi","hi despite "+trace+" got "+guesses.joined(separator:"/"))
        expect(Set(guesses).isDisjoint(with:["hoi","huo","hui"]),"rare alternatives for "+trace)
    }
    for word in ["go","no","ok","if","of","in","so","ya","yo","it","me","we","is","us","bff","you","hit","hey","hook"] {
        expect(expanded.swipe(Layout.path(word)).first == word,"short gesture "+word)
    }
    // Two visible key landings should survive a bowed path. Include
    // both readings at the troublesome F/G and M/N boundaries.
    for word in ["if","ig","am","an","yo","to"] {
        let keys = Layout.path(word)
        for j in 0..<10 {
            let angle = Double(j)*2.4
            let start = Point(keys[0].x+0.32*cos(angle),keys[0].y+0.32*sin(angle))
            let end = Point(keys[1].x+0.45*sin(angle*1.71),keys[1].y+0.45*cos(angle*1.71))
            let arc = (0...10).map { i -> Point in
                let t = Double(i)/10, bend = 4*t*(1-t)
                return Point(start.x+(end.x-start.x)*t+bend*0.22*cos(angle),
                             start.y+(end.y-start.y)*t+bend*0.34*sin(angle))
            }
            expect(expanded.swipe(arc).first == word,"bowed swipe for "+word+" sample "+String(j))
        }
    }
    // Offset I and a late lift between F and G, with a conversational cue.
    let shifted = [Point(6.74788,0.76371),Point(6.69502,0.74630),Point(6.67704,0.75828),
                   Point(6.68034,0.73253),Point(6.65947,0.79551),Point(6.66707,0.75639),
                   Point(6.51965,0.83761),Point(6.48852,0.87403),Point(6.30979,0.96109),
                   Point(6.06682,1.06417),Point(5.68102,1.26576),Point(5.30557,1.44411),
                   Point(4.89289,1.62405),Point(4.65846,1.72661),Point(4.49033,1.78429),
                   Point(4.38711,1.87922),Point(4.34676,1.92387),Point(4.32198,1.90166),
                   Point(4.30223,1.92090),Point(4.28663,1.90394),Point(4.29273,1.91721)]
    let message = expanded.swipe(shifted,after:"yeah",phrasePrefix:["yeah"])
    expect(message.first == "ig" && message.contains("if"),"shorthand after a shifted start: \(message)")
    let diagonal = Predictor.sample([Point(5.74,1.64),Point(7.70,0.34)])
    let hello = expanded.swipe(diagonal)
    expect(hello.first == "hi" && !hello.contains("GPU"),"keep irrelevant initialisms out of hi alternatives")
    expect(expanded.swipe(Layout.path("gpu")).first == "GPU","recognize a deliberate GPU swipe")
    let rare = Layout.path("hoi")
    expect(expanded.recognizes("hoi"),"tap vocabulary is independent")
    expect(expanded.swipe(rare,preferCommon:false).first == "hoi","full vocabulary opt-out")
    expanded.setPersonal(["Hoi"])
    expect(expanded.swipe(rare).first == "Hoi","personal dictionary exception")
    expanded.setPersonal([])
    var usage = TypingHabits(nil)
    usage.record(["hoi"])
    expect(!expanded.swipe(rare,habits:usage).contains("hoi"),"one use is insufficient")
    usage.record(["hoi"])
    expect(expanded.swipe(rare,habits:usage).first == "hoi","typed repeatedly")
    usage.clear()
    expect(expanded.swipe(rare,habits:usage).first == "hi","cleared habits")
    var memory = EditMemory(nil)
    memory.teachSwipe(Predictor.sample(rare),from:"hi",to:"hoi")
    expect(expanded.swipe(rare,memory:memory).first == "hoi","explicit swipe correction")
    memory.clear()
    expect(expanded.swipe(rare,memory:memory).first == "hi","cleared swipe correction")
    _ = typeLine("")
    typing.swipe(rare,fallback:"h")
    expect(text == "hi " && typing.emojiSuggestion?.emoji == "👋","commit hi and offer wave")
    typing.backspace()
    expect(text.isEmpty && typing.undoLast() && text == "hi ","remove and restore swipe with its space")
}
// Uneven corner cutting on a phone can shift a whole later segment.
for (word,j) in [("coffee",4),("early",13),("water",14),("parking",20),("camera",46)] {
    let keys = Layout.path(word)
    let path = keys.indices.map { i -> Point in
        let k = keys[i], a = keys[max(0,i-1)], b = keys[min(keys.count-1,i+1)]
        let t = Double(i)*2.17+Double(j)*3.744
        let weight = i == 0 || i == keys.count-1 ? 0.0 : 0.075
        return Point(k.x+weight*(a.x+b.x-2*k.x)+0.23*sin(t),
                     k.y+weight*(a.y+b.y-2*k.y)+0.21*cos(t+2))
    }
    expect(expanded.swipe(path).first?.lowercased() == word,"rounded swipe "+word)
}
expect(expanded.swipe(ambiguous,after:"very").first == "good","context resolves a close swipe")
expect(expanded.swipe(Layout.path("food"),after:"very").first == "food","precise swipe beats context")
expect(expanded.swipe(Layout.path("finna")).first == "finna","swipe slang")
expect(expanded.swipe(Layout.path("github")).first == "GitHub","swipe tech term")
// A phrase makes an initialism eligible. It still needs the right motion.
do {
    func readings(_ phrase:String,_ word:String) -> [String] {
        let cue = phrase.split(separator:" ").map(String.init)
        let path = Predictor.sample(VisitRanker.path(word))
        return expanded.swipe(path,after:cue.last ?? "",phrasePrefix:cue)
    }
    for (cue,term) in [("configure","MCP"),("install the","SDK"),("write a","SQL"),
                       ("parse the","JSON"),("local","LLM"),("merge the","PR"),
                       ("open your","IDE"),("redesign the","UI"),("scan a","QR")] {
        let choices = readings(cue,term.lowercased())
        expect(choices.contains(term),"offer \(term) after \(cue): \(choices)")
    }
    for (cue,word) in [("generative","so"),("merge the","changes"),("open your","eyes"),
                       ("a new","hi"),("local","news"),("scan the","room"),
                       ("configure","map"),("write a","book"),("parse the","file")] {
        let choices = readings(cue,word)
        expect(choices.first == word,"keep \(word) after \(cue): \(choices)")
    }
    expect(readings("","mcp").first != "MCP","no technical preference without a cue")
    expect(readings("an","mcp").first != "MCP","an article alone cannot force MCP")
    expect(expanded.suggest("",after:"the",phrasePrefix:["merge","the"]).contains("PR"),
           "predict canonical PR from two words")
    expect(!expanded.suggest("",after:"the",phrasePrefix:["the"]).contains("PR"),
           "do not suggest PR after an article alone")
    expect(expanded.suggest("mc",after:"configure").contains("MCP"),"complete an initialism")
    expect(expanded.suggest("ig",after:"configure") == ["ig"],"preserve literal texting shortcuts")
    expect(expanded.suggest("MCP",after:"configure") == ["MCP"],"leave explicit casing intact")
    for term in ["worldschooling","runcation","chatfishing","dogfishing","sideloading","searchless",
                 "bragawatts","dusking","slopper","VLM","GRPO","vLLM","RAMageddon"] {
        expect(expanded.recognizes(term),"recognize \(term)")
        expect(expanded.correction(term,after:"the",taps:[],profile:TouchProfile()) == nil,
               "no automatic replacement of \(term)")
    }
}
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
do {
    let editor = fresh()
    var selected:String?
    var before = "", after = ""
    var reads = 0
    editor.localSelection = { selected }
    editor.selectionContext = { reads += 1; return (before,after) }
    editor.context = { selected == nil ? before : nil }
    editor.afterCursor = { after }
    editor.canReplace = { selected == nil && after.first.map(Typing.endsWord) != false }
    editor.insert = { selected = nil; before += $0 }
    editor.erase = { before.removeLast() }
    let accepted = Set(["exact","receiver","receivers","forward","toward","hello","eat","ratio","me"])
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    func select(_ word:String,_ left:String = "",_ right:String = "") {
        before = left
        selected = word
        after = right
        editor.refresh(external:true)
    }
    editor.tap("a")
    expect(reads == 0,"ordinary taps do not request selection context")
    select("Exatc")
    expect(editor.selectionSpelling?.words == ["Exact"],"one close correction without a distracting weaker guess")
    if let offer = editor.selectionSpelling {
        editor.refresh(external:true)
        expect(editor.selectionSpelling?.id == offer.id,"same selection keeps the visible action stable")
        expect(!editor.replaceSelection(with:"Eat",id:offer.id),"reject unoffered spelling")
        after = " changed"
        expect(!editor.replaceSelection(with:"Exact",id:offer.id),"same word in a different location is stale")
        after = ""
        selected = "Other"
        expect(!editor.replaceSelection(with:"Exact",id:offer.id),"check selection bytes at tap time")
        select("reciever","a ",".")
        expect(!editor.replaceSelection(with:"Exact",id:offer.id),"previous offer cannot edit a new selection")
    }
    for (original,word,left,right) in [("Exatc","Exact","",""),("reciever","receiver","a ","."),
                                      ("Im","I'm","",""),("ive","I've","",""),("thats","that's","",""),
                                      (" reciever  "," receiver  ","one","two"),("foward","forward","go ","!")] {
        select(original,left,right)
        let body = word.trimmingCharacters(in:.whitespaces)
        guard let offer = editor.selectionSpelling, offer.words.contains(body) else {
            expect(false,"missing selected spelling for "+original)
            continue
        }
        expect(editor.replaceSelection(with:body,id:offer.id) && before == left+word && after == right &&
               !editor.replaceSelection(with:body,id:offer.id),"replace exactly once with original spaces")
        editor.backspace()
        expect(before == left+original && after == right,"Delete restores exact selected text and spacing")
    }
    select("exatc ","say ","next")
    if let offer = editor.selectionSpelling {
        expect(editor.replaceSelection(with:"exact",id:offer.id),"replace without adding a space")
        after = "different"
        expect(!editor.undoLast() && before == "say exact ","do not undo against a moved cursor")
    }
    for (word,left,right) in [("exatc","@",""),("exatc","foo.",""),("exatc","",".com"),
                              ("exatc","a",""),("exatc","","ly"),("exatc","","@example.org"),
                              ("eXatc","",""),("EXATC","",""),("exatc hello","",""),
                              ("exatc\n","",""),("hello","",""),("teh2","","")] {
        select(word,left,right)
        expect(editor.selectionSpelling == nil && editor.showsSelectionActions,"retain selection tools for "+left+word+right)
    }
    for word in Predictor.shorthand {
        select(word)
        expect(editor.selectionSpelling == nil,"no selection correction for "+word)
    }
    select("Exatc")
    let pending = editor.selectionSpelling
    editor.systemVocabulary = SystemVocabulary([("","Exatc")])
    if let pending {
        expect(!editor.replaceSelection(with:"Exact",id:pending.id),"new system vocabulary vetoes a pending offer")
    }
    editor.refresh(external:true)
    expect(editor.selectionSpelling == nil,"protect Apple vocabulary")
    editor.systemVocabulary = .init()
    editor.predictions = false
    select("Exatc")
    expect(editor.selectionSpelling == nil,"respect host autocorrection setting")
    editor.predictions = true
    editor.field = .credential
    let oldReads = reads
    select("Exatc")
    expect(editor.selectionSpelling == nil && reads == oldReads,"don't request protected field context")
    editor.field = .normal
    var settings = Preferences()
    settings.words = ["Exatc"]
    editor.apply(settings)
    select("exatc")
    expect(editor.selectionSpelling == nil,"keep personal spellings literal")
    editor.endSession()
    expect(editor.selectionSpelling == nil && !editor.showsSelectionActions,"leave no selection state across sessions")
}
do {
    let editor = fresh()
    editor.resetPreferences()
    func edgeWord(_ raw:String = "connevcting", after prefix:String = "for ", manual:Bool = false) {
        editor.endSession()
        editor.resetTouchLearning()
        text = prefix
        editor.refresh()
        if manual { editor.toggleShift() }
        for (i,c) in raw.enumerated() {
            let point = c == "v" ? Point(4.51,2.5) : Layout.centers[c]
            editor.tap(String(c),at:point,now:100.0+Double(i)*0.09)
        }
    }
    editor.systemRecognizes = { ["connecting","pandemic"].contains($0.lowercased()) }
    edgeWord()
    expect(text == "for conneccting" && editor.highlightedOption == "connecting",
           "show repair for a repeated adaptive key before Space")
    editor.tap(" ")
    expect(text == "for connecting ","remove the extra mapped contact on Space")
    editor.backspace()
    expect(text == "for conneccting","restore the displayed spelling on Delete")
    editor.tap(" ")
    expect(text == "for conneccting ","keep the restored spelling")
    edgeWord()
    editor.tap(" ")
    expect(text == "for conneccting ","respect earlier rejection on a new attempt")
    editor.resetPreferences()
    edgeWord("pandemivc",after:"the ")
    expect(text == "the pandemicc" && editor.displayedOptions.contains("pandemic"),
           "keep a possible alternate ending selectable")
    editor.tap(" ")
    expect(text == "the pandemicc ","leave an ambiguous ending alone")
    edgeWord("pandemivc",after:"the ")
    editor.choose("pandemic")
    expect(text == "the pandemic ","accept an explicit repair")
    editor.backspace()
    expect(text == "the pandemicc","undo an explicit adaptive repair")
    edgeWord(manual:true)
    let original = text
    editor.tap(" ")
    expect(text == original+" ","preserve explicit capitalization")
    editor.systemRecognizes = { ["connecting","connevcting"].contains($0.lowercased()) }
    edgeWord()
    editor.tap(" ")
    expect(text == "for conneccting ","a recognized physical spelling blocks automatic repair")
    editor.systemRecognizes = { $0.lowercased() == "connecting" }
    editor.capitalize = true
    edgeWord(after:"")
    editor.tap(".")
    expect(text == "Connecting.","preserve automatic Shift on a repaired opening")
    editor.resetTouchLearning()
    editor.resetPreferences()
}
do {
    var editor = fresh()
    editor.resetPreferences()
    func enterRepair(manual:Bool = false) {
        editor.endSession()
        text = "in "
        editor.refresh()
        if manual { editor.toggleShift() }
        for c in "fuschia" { editor.tap(String(c),at:Layout.centers[c]) }
    }
    func pickRepair() {
        enterRepair()
        expect(editor.displayedOptions.contains("fuchsia"),"offer spelling for explicit practice")
        editor.choose("fuchsia")
        expect(text == "in fuchsia ","apply explicit selection")
    }
    pickRepair()
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","one choice cannot authorize a replacement")
    editor = fresh()
    pickRepair()
    editor = fresh()
    enterRepair()
    expect(editor.highlightedOption == "fuchsia","highlight the preferred correction")
    editor.tap(" ")
    expect(text == "in fuchsia ","honor two visible selections across restarts")
    enterRepair(manual:true)
    editor.tap(" ")
    expect(text == "in Fuschia ","manual Shift preserves names despite learned corrections")
    editor.systemRecognizes = { _ in true }
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","respect a newly learned system spelling")
    editor.systemRecognizes = { _ in false }
    var settings = Preferences()
    settings.learnFromTyping = false
    editor.apply(settings)
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","turn off learned replacements")
    settings.learnFromTyping = true
    editor.apply(settings)
    enterRepair()
    editor.tap(".")
    expect(text == "in fuchsia.","restore after learning enabled and preserve punctuation")
    editor.backspace()
    expect(text == "in fuschia","Delete undoes learned correction")
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","reject learned correction in subsequent fields")
    pickRepair()
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","one pick does not erase a rejection")
    editor = fresh()
    pickRepair()
    editor = fresh()
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuchsia ","two fresh picks can restore an undone repair across restarts")
    editor.resetPreferences()
    pickRepair()
    pickRepair()
    enterRepair()
    editor.choose("fuschia")
    enterRepair()
    editor.tap(" ")
    expect(text == "in fuschia ","quoted spelling overrides repeated picks")
    editor.resetPreferences()
    expect(prefs.data(forKey:"ducking.tapChoices.v1") == nil,"reset removes pick memory")
    var memory = EditMemory(nil)
    for word in ["first","second","first"] { memory.recordRepair("input",as:word) }
    expect(memory.preferredRepair("input",among:["first","second"]) == nil,"a competing pick restarts practice")
    memory.recordRepair("input",as:"first")
    expect(memory.preferredRepair("Input",among:["other","First"]) == "First","match visible casing")
    expect(memory.preferredRepair("input",among:["other"]) == nil,"never invent a hidden pick")
    for index in 0..<64 { memory.recordRepair("test"+String(index),as:"other") }
    expect(memory.preferredRepair("input",among:["first"]) == nil,"expire older picks")
}
// The original word was swiped. Either of the following words may be
// tapped. Punctuation must survive Review, acceptance and undo.
do {
    let editor = fresh()
    func begin() {
        text = ""
        editor.endSession()
        editor.refresh()
        editor.swipe(ambiguous,fallback:"f")
        expect(text == "food ","mixed input starts with the ambiguous literal")
    }
    func tapText(_ words:String) {
        for c in words { editor.tap(String(c)) }
    }
    begin()
    tapText("morning everyone ")
    expect(text == "food morning everyone ","leave the swipe alone until acceptance")
    expect(editor.options.contains("good morning everyone"),"revisit a swipe after two tapped words")
    editor.choose("good morning everyone")
    expect(text == "good morning everyone ","accept the delayed suggestion")
    expect(editor.undoLast() && text == "food morning everyone ","restore the original after a delayed suggestion")
    begin()
    tapText("morning everyone ")
    expect(!editor.options.contains("good morning everyone"),"remember a declined phrase")
    begin()
    tapText("morning ")
    editor.swipe(Layout.path("everyone"),fallback:"e")
    editor.tap("!")
    editor.proofread(useSystemModel:false)
    expect(editor.review == "good morning everyone!","preserve punctuation across swipe, taps and swipe")
    editor.acceptReview()
    expect(text == "good morning everyone!","accept a mixed review")
    expect(editor.undoLast() && text == "food morning everyone!","restore punctuation and all three words")
    begin()
    tapText("morning everyone")
    editor.proofread(useSystemModel:false)
    expect(editor.review == "good morning everyone","review without final space")
    editor.moveCursor(-1)
    editor.proofread(useSystemModel:false)
    expect(editor.review == "","cursor movement invalidates uncertain swipes")
    begin()
    tapText("morning.")
    editor.tap(" ")
    tapText("everyone")
    editor.proofread(useSystemModel:false)
    expect(editor.review == "","no review across a period")
    begin()
    tapText("morning ")
    editor.endSession()
    editor.refresh()
    editor.proofread(useSystemModel:false)
    expect(editor.review == "","identical text in a new session has no swipe evidence")
    func offer(_ words:[[String]], after prefix:[String] = []) -> String? {
        expanded.readings(words,prefix:prefix).first(where:{ $0.gain > 0.25 })?.text
    }
    expect(offer([["are","ate"],["dinner"],["together"]],after:["we"]) == "ate dinner together","review uses the left subject")
    expect(offer([["are","ate"],["at"],["home"]],after:["we"]) == nil,"abstain on ambiguous are or ate")
    expect(offer([["to","too"],["far"],["away"]],after:["go"]) == "too far away","same gesture in a longer phrase")
    expect(offer([["ig","if"],["we"],["go"]],after:["what"]) == nil,"protect shorthand")
    expect(offer([["API","a"],["few"],["words"]]) == nil,"protect uppercase terms")
    expect(offer([["three","there"],["are"],["many"],["who"],["gave","have"],["been"]]) ==
           "there are many who have been","combine independent, well-supported corrections")
    editor.endSession()
    text = "go "
    editor.refresh()
    editor.swipe(Layout.path("to"),fallback:"t")
    tapText("far away ")
    expect(text == "go to far away ","no silent double-letter edit")
    expect(editor.options.contains("too far away"),"carry a same-path spelling through two taps")
    editor.proofread(useSystemModel:false)
    expect(editor.review == "go too far away","retain a same-path spelling for the wand")
    editor.acceptReview()
    expect(text == "go too far away " && editor.undoLast() && text == "go to far away ","restore original spacing")
    prefs.removePersistentDomain(forName:suite)
}
// Later evidence can unlock a close spelling but cannot modify the text.
do {
    let editor = fresh()
    func begin() {
        editor.endSession()
        text = ""
        editor.refresh()
        editor.swipe(Layout.path("were"),fallback:"w")
    }
    func tapText(_ words:String) {
        for c in words { editor.tap(String(c)) }
    }
    let label = "we're going to be"
    begin()
    tapText("going to be ")
    expect(text == "were going to be ","keep the inserted swipe untouched: "+text)
    expect(editor.highlightedOption == label,"third word supports new reading: "+String(describing:editor.options))
    editor.choose(label)
    expect(text == label+" ","accept third-word repair")
    expect(editor.undoLast() && text == "were going to be ","undo third-word repair")
    begin()
    tapText("going to be ")
    expect(!editor.options.contains(label),"remember rejected longer reading")
    begin()
    tapText("going to ")
    text = "different words going to "
    tapText("be ")
    expect(!editor.options.contains(label),"discard old candidate after host mutation")
    expect(expanded.lateReading(["just","must"],left:["they"],right:["happen","to","be"]) == nil,
           "preserve plausible original")
    for first in ["IG","API","ig","idk","ITS"] {
        expect(expanded.lateReading([first,"it's"],left:[],right:["not","something","i"]) == nil,
               "protect shorthand and case in later review")
    }
    prefs.removePersistentDomain(forName:suite)
}
// A real word can be a boundary miss. Preserve the literal text until the
// user accepts a suggestion, and never edit a word supplied by the host.
do {
    let editor = fresh()
    let nearT = Point(3.94,0.5)
    func start(_ phrase:String = "we are ", edge:Bool = true) {
        editor.endSession()
        editor.resetTouchLearning()
        text = ""
        editor.refresh(external:true)
        for c in phrase {
            let p = c == "r" && edge ? nearT : Layout.centers[c]
            editor.tap(String(c),at:p,fixedTarget:true)
        }
    }
    func finish(_ suffix:String = "dinner") {
        for c in suffix { editor.tap(String(c)) }
    }
    start()
    finish()
    expect(text == "we are dinner" && editor.options.first == "ate dinner","offer a touch-aware phrase")
    expect(editor.displayedOptions.first == "dinner","preserve literal while offering a phrase")
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && editor.undoLast() && text == "we are dinner","undo before Space")
    start()
    finish("dinner ")
    expect(!editor.displayedOptions.contains("ate dinner"),"remember a refused tap repair")
    editor.resetPreferences()
    start()
    finish("dinner!")
    expect(editor.options.first == "ate dinner","offer after punctuation")
    editor.choose("ate dinner")
    expect(text == "we ate dinner!" && editor.undoLast() && text == "we are dinner!","preserve punctuation")
    editor.resetPreferences()
    start(edge:false)
    finish()
    expect(!editor.displayedOptions.contains("ate dinner"),"trust a centered R tap")
    start()
    finish("ready ")
    expect(text == "we are ready " && !editor.options.contains("ate ready"),"respect a plausible original")
    start()
    editor.swipe(Predictor.sample(Layout.path("dinner")),fallback:"d")
    expect(text == "we are dinner " && editor.options.first == "ate dinner","resolve taps followed by a swipe")
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && editor.undoLast() && text == "we are dinner ","undo after swipe")
    editor.resetPreferences()
    start()
    finish()
    text = "another app"
    editor.choose("ate dinner")
    expect(text == "another app","reject stale tap repair")
    start()
    editor.endSession()
    editor.refresh(external:true)
    finish()
    expect(!editor.options.contains("ate dinner"),"discard tap evidence between fields")
    start()
    editor.canReplace = { false }
    finish()
    expect(!editor.options.contains("ate dinner"),"never offer across a selection")
    editor.canReplace = { true }
    editor.field = .credential
    start()
    finish()
    expect(!editor.options.contains("ate dinner"),"ignore credential fields")
    editor.field = .normal
    var settings = Preferences()
    settings.add("are")
    editor.apply(settings)
    start()
    finish()
    expect(!editor.options.contains("ate dinner"),"honor a personal word")
    editor.apply(Preferences())
    editor.resetPreferences()
    for value in ["ARE","ig","idk","finna","API"] {
        let points = Layout.path(value.lowercased()).map { TouchProfile.Tap(point:Point($0.x+0.47,$0.y),fast:true) }
        expect(expanded.neighboringTaps(value,left:"",taps:points,profile:TouchProfile()) == nil,
               "respect intentional spelling "+value)
    }
}
do {
    let editor = fresh()
    for key in "write a sq" { editor.tap(String(key)) }
    expect(editor.displayedOptions.contains("SQL") && text == "write a sq","offer a two-word technical completion")
    editor.choose("SQL")
    expect(text == "write a SQL ","keep selected capitalization")
    editor.endSession()
    text = "configure. "
    editor.refresh(external:true)
    editor.swipe(Predictor.sample(Layout.path("mcp")),fallback:"m")
    expect(text != "configure. MCP ","do not reach across sentence boundaries")
    editor.endSession()
    text = "merge the "
    editor.refresh(external:true)
    var saved = Preferences()
    saved.add("Pr")
    editor.apply(saved)
    editor.swipe(Predictor.sample(Layout.path("pr")),fallback:"p")
    expect(!editor.options.contains("PR"),"keep the personal dictionary spelling")
    editor.resetPreferences()
}
do {
    let old = try JSONDecoder().decode(TouchProfile.self,from:Data(#"{"offsets":{"e":{"x":0.15,"y":0,"count":30}}}"#.utf8))
    expect(old.center("e",fast:true)!.x > 2.5,"existing calibration survives profile upgrade")
    let keyGrid = TapGrid(width:40,height:54)
    var profile = TouchProfile()
    for i in 0..<40 {
        let d = i.isMultiple(of:2) ? 0.34 : -0.34
        profile.learn([.init(point:Point(2.5+d,0.5),fast:true),
                       .init(point:Point(3.5,0.5),fast:true)],word:"er")
    }
    let seam = Point(3.024,0.5)
    let editor = fresh()
    var prefs = Preferences()
    prefs.calibrate(profile)
    editor.apply(prefs)
    func target(_ c:Character, _ point:Point) -> Character {
        editor.tapTarget(c,at:point,now:100,grid:TapGrid(width:40,height:54,areas:prefs.tapAreas))
    }
    expect(keyGrid.resolve(seam) == .key("r") && target("r",seam) == "e","wider letter gains a narrow strip")
    expect(target("w",Point(1.976,0.5)) == "e","spread changes both edges of a letter")
    expect(target("r",Point(3.125,0.5)) == "r","never claim a central contact")
    expect(target("d",Point(3.0,1.024)) == "d","horizontal spread leaves row size alone")
    for field in [Field.credential,.url,.email,.number,.decimal] {
        editor.field = field
        expect(target("r",seam) == "r","literal fields skip adaptation")
    }
    editor.field = .normal
    editor.capsLock = true
    expect(target("r",seam) == "r","preserve caps lock")
    editor.capsLock = false
    prefs.tapAreas.leftShare = 25
    editor.apply(prefs)
    expect(target("r",seam) == "r","manual gap takes precedence")
    prefs.tapAreas.leftShare = 50
    prefs.tapAreas.adaptiveKeys = false
    editor.apply(prefs)
    expect(target("r",seam) == "r","adaptive targets switch off")
    let restored = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(prefs))
    expect(!restored.tapAreas.adaptiveKeys,"fixed mode persists")
    prefs.tapAreas.adaptiveKeys = true
    editor.apply(prefs)
    expect(target("r",seam) == "e","resume the saved profile")
    editor.tap("r",at:seam,target:target("r",seam))
    expect(text == "e","commit the previewed boundary target")
    for c in "oad " { editor.tap(String(c)) }
    expect(text == "road ","recover valid raw spelling after an adaptive miss")
    editor.endSession()
    text = ""
    editor.refresh()
    editor.resetTouchLearning()
    expect(target("r",seam) == "r","forget spread on reset")
    for _ in 0..<5 {
        editor.endSession()
        text = ""
        editor.refresh()
        for c in "good morning " { editor.tap(String(c)) }
    }
    editor.endSession()
    text = ""
    editor.refresh()
    for c in "good mor" { editor.tap(String(c)) }
    let edge = Point(7.559,2.5)
    expect(keyGrid.resolve(edge) == .key("m"),"contact lands just inside M")
    expect(target("m",edge) == "n","repeated phrase expands likely next key")
    expect(target("m",Point(7.75,2.5)) == "m","deliberate tap wins against phrase")
    editor.resetTypingHabits()
    expect(target("m",edge) == "m","clearing habits removes phrase expansion")
}
prefs.removePersistentDomain(forName:suite)
let learner = fresh()
// The punctuation row spans seven letter pitches. Native capture frames,
// previews and the one-shot 123 drag must agree even at extreme cutoffs.
for width in [31.3,39.5,43.3] {
    for share in [0,50,100] {
        let areas = TapAreas(leftShare:share,upperShare:share,edgeReach:share,letterShare:share)
        for rows in [TapGrid.digits,TapGrid.moreSymbols] {
            let pad = TapGrid(width:width,height:54,areas:areas,rows:rows)
            for row in 0..<3 {
                for (col,key) in rows[row].enumerated() {
                    let x = row == 2 ? 2.2 + 1.4*Double(col) : 0.5 + Double(col)
                    let y = Double(row)+0.5
                    let frame = pad.keyFrame(row:row,column:col,top:4)
                    let screenX = x*width + TapGrid.outerInset
                    expect(frame.contains(CGPoint(x:screenX,y:4+y*54)),"symbol capture frame")
                    expect(pad.slideKey(at:CGPoint(x:screenX,y:(y-3)*54)) == key,"slide to "+String(key))
                    for dx in [-1.0,1.0] {
                        let offset = dx*((row == 2 ? 0.7 : 0.5)-3.1/width)
                        expect(pad.resolve(Point(x+offset,y)) == .key(key),"symbol edges")
                    }
                }
            }
            for point in [CGPoint(x:width,y:-27),CGPoint(x:9*width,y:-27),
                          CGPoint(x:width,y:0),CGPoint(x:width,y:-163),
                          CGPoint(x:-1,y:-100),CGPoint(x:10*width+8,y:-100)] {
                expect(pad.slideKey(at:point) == nil,"cancel symbol slide outside keys")
            }
        }
    }
}
let grid = TapGrid(width:40,height:51)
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
reloaded.tap("r",at:boundary,fixedTarget:grid.inGap(boundary,for:"r"))
expect(text == "err","explicit gap cutoff overrides learned remapping")
reloaded.backspace()
reloaded.resetTouchLearning()
reloaded.tap("r",at:boundary)
expect(text == "err","reset")
prefs.removePersistentDomain(forName:suite)
// A session that stays open must still save. Start the burst immediately
// after that checkpoint so it has a fresh, full batching window.
do {
    var a = LearningWrites(), b = LearningWrites()
    let checkpoint = DispatchSemaphore(value:0)
    a.submit { checkpoint.signal() }
    expect(checkpoint.wait(timeout:.now()+4) == .success,"periodic learning save without closing the field")
    var saved = [Int]()
    for i in 0..<128 {
        a.submit { saved.append(i) }
        b.submit { saved.append(1000+i) }
    }
    a.submit { saved.append(128) }
    a.finish()
    expect(saved == [1127,128],"coalesce each writer and preserve order of its latest submission")
    b.finish()
    LearningWrites.drain()
    expect(saved == [1127,128],"finished writes must never replay after a second drain")
}
// A fast burst may replace pending snapshots, never the latest learned
// values. Check the persisted state without sleeping for the writer.
do {
    var history = TypingHabits(prefs)
    for _ in 0..<128 { history.record(["daily","news"]) }
    history.finishWrites()
    struct HabitFixture:Codable {
        let completed:Int
        let entries:Data
    }
    let list = "ducking.typingHabits.v1"
    func snapshot() throws -> HabitFixture {
        try PropertyListDecoder().decode(HabitFixture.self,from:prefs.data(forKey:list) ?? Data())
    }
    let saved = try snapshot()
    expect(saved.completed == 128 && saved.entries.count == 90,"all burst updates survive the last habit save")
    expect(TypingHabits(prefs).bonus("news",after:["daily"]) == history.bonus("news",after:["daily"]),
           "reloaded habit matches in-memory state")
    // Recreate the previous dictionary format with this suite’s random key.
    var legacy = ["completed":128]
    for start in stride(from:0,to:saved.entries.count,by:45) {
        legacy[String(decoding:saved.entries[start..<start+44],as:UTF8.self)] = Int(saved.entries[start+44])
    }
    prefs.set(legacy,forKey:list)
    var migrated = TypingHabits(prefs)
    expect(migrated.bonus("news",after:["daily"]) == history.bonus("news",after:["daily"]) &&
           migrated.bonus("news",after:["daily"]) > 0,"load legacy habits with the existing seed")
    migrated.record(["daily","news"])
    migrated.finishWrites()
    let upgraded = try snapshot()
    expect(upgraded.completed == 129,"keep the decay counter when upgrading")
    let entry = saved.entries.prefix(45)
    for invalid in [HabitFixture(completed:513,entries:entry),
                    HabitFixture(completed:0,entries:entry+entry),
                    HabitFixture(completed:0,entries:entry.dropLast()),
                    HabitFixture(completed:0,entries:entry.dropLast()+Data([17]))] {
        prefs.set(try PropertyListEncoder().encode(invalid),forKey:list)
        expect(!TypingHabits(prefs).hasHistory,"ignore invalid or duplicate habit records")
    }
    history.record(["daily","news"])
    history.clear()
    expect(!TypingHabits(prefs).hasHistory && prefs.data(forKey:"ducking.typingHabits.seed") == nil,
           "pending history cannot undo reset")

    let editor = fresh()
    func enterWord() {
        for c in "tree " {
            let offset = Layout.centers[c].map { Point($0.x+0.16,$0.y) }
            editor.tap(String(c),at:offset)
        }
    }
    enterWord()
    editor.endSession()
    let key = "ducking.touch.v1"
    expect(prefs.data(forKey:key) != nil,"session close flushes the last touch profile")
    enterWord()
    editor.resetTouchLearning()
    editor.endSession()
    expect(prefs.data(forKey:key) == nil,"pending touch save cannot undo reset")
    enterWord()
    var calibration = Preferences()
    calibration.calibrate(nil)
    editor.apply(calibration)
    let neutral = try JSONDecoder().decode(TouchProfile.self,from:prefs.data(forKey:key)!)
    expect(neutral.center("e",fast:true) == Layout.centers["e"],"calibration replaces pending touch learning")
    prefs.removePersistentDomain(forName:suite)
}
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
do {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { Calibration.discardCheckpoint(at:url) }
    var exercise = Calibration()
    exercise.pause(at:url,now:issued)
    expect(!FileManager.default.fileExists(atPath:url.path),"no checkpoint for an empty exercise")
    for letter in "quickbr" {
        let center = Layout.centers[letter]!
        exercise.accept(Point(center.x+0.18,center.y+0.02),now:0.12*Double(exercise.count))
    }
    exercise.pause(at:url,now:issued)
    let json = try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as! [String:Any]
    expect(Set(json.keys) == ["exercise","date","count","profile"],"persist only exercise position and aggregates")
    let resumed = Calibration.resume(from:url,now:issued.addingTimeInterval(86399))
    expect(resumed?.target == "o" && resumed?.count == 7 && resumed?.currentPrompt.index == 1,
           "interrupted welcome resumes mid-word")
    var resumedExercise = resumed!
    resumedExercise.undo()
    expect(!resumedExercise.canUndo && resumedExercise.count == 7,"undo history stays in memory")
    resumedExercise.accept(Layout.centers["o"]!,now:5)
    resumedExercise.undo()
    expect(!resumedExercise.canUndo && resumedExercise.target == "o","resumed calibration can undo new taps")
    for c in "quickbr" {
        let old = exercise.profile.center(c,fast:true)!
        let new = resumed?.profile.center(c,fast:true)
        expect(new?.distance(old) == 0,"resume keeps learned thumb offsets")
    }
    expect(Calibration.resume(from:url,now:issued.addingTimeInterval(86400)) == nil &&
           !FileManager.default.fileExists(atPath:url.path),"discard stale calibration")
    exercise.pause(at:url,now:issued)
    expect(Calibration.resume(from:url,now:issued.addingTimeInterval(-1)) == nil,"reject future checkpoint")
    try Data("invalid".utf8).write(to:url)
    expect(Calibration.resume(from:url) == nil && !FileManager.default.fileExists(atPath:url.path),
           "malformed progress never blocks setup")
    exercise.pause(at:url,now:issued)
    while let next = exercise.target { exercise.accept(Layout.centers[next]!,now:Double(exercise.count)) }
    exercise.pause(at:url)
    expect(!FileManager.default.fileExists(atPath:url.path),"no incomplete profile after finishing")
}
do {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    func snapshot(_ session:Calibration) -> Data { try! encoder.encode(session.profile) }
    var session = Calibration()
    var snapshots = [Data]()
    for letter in "quickbrownfoxjumpsoverthelazydo" {
        snapshots.append(snapshot(session))
        let point = Layout.centers[letter]!
        session.accept(Point(point.x+0.2,point.y-0.1),now:Double(session.count)*0.11)
    }
    for previous in snapshots.reversed() {
        session.undo()
        expect(snapshot(session) == previous,"undo restores all touch aggregates across repeated letters")
    }
    session.undo()
    expect(!session.canUndo && session.target == "q","delete at start is a no-op")
    let q = Layout.centers["q"]!
    let u = Layout.centers["u"]!
    session.accept(q,now:1)
    session.accept(u,now:1.05)
    session.undo()
    expect(session.target == "u" && session.canUndo,"undo only removes the last accepted letter")
    session.accept(u,now:1.1)
    var spaced = Calibration()
    spaced.accept(q,now:1)
    spaced.accept(u,now:2)
    expect(snapshot(session) == snapshot(spaced),"retyping after undo starts a fresh motion")
    var missed = Calibration()
    missed.accept(q,now:1)
    missed.accept(q,now:1.05)
    missed.accept(u,now:1.1)
    expect(missed.retries == 1 && snapshot(missed) == snapshot(spaced),"retry doesn't teach spurious speed or direction")
}
do {
    var lesson = Calibration()
    for word in Calibration.prompts {
        for (offset,letter) in word.enumerated() {
            let prompt = lesson.currentPrompt
            expect(prompt.word == word && prompt.offset == offset && lesson.target == letter,"calibration prompt alignment")
            lesson.accept(Layout.centers[letter]!,now:Double(lesson.count))
        }
    }
    lesson.undo()
    expect(lesson.finished && !lesson.canUndo && lesson.currentPrompt.word.isEmpty,"calibration ends after the final tap")

    let code = VerificationCode(" 031459 ",now:issued)!
    let shared = "031 459"
    let directPaste = SharedCodeSelection(text:shared)
    expect(directPaste?.code.value == "031459" && directPaste?.fromLine == false,"standalone Paste remains immediate")
    let archived = try! NSKeyedArchiver.archivedData(withRootObject:shared as NSString,requiringSecureCoding:true)
    for data in [Data(shared.utf8),archived] {
        let selection = SharedCodeSelection(data)
        expect(selection?.code.value == code.value && selection?.fromLine == false,"accept one shared plain text selection")
    }
    let whole = try! NSKeyedArchiver.archivedData(withRootObject:"Use 031459" as NSString,requiringSecureCoding:true)
    let list = try! NSKeyedArchiver.archivedData(withRootObject:[shared] as NSArray,requiringSecureCoding:true)
    for data in [whole,list,Data("bplist00".utf8)+Data(repeating:0,count:80),archived+Data(repeating:0,count:1024)] {
        expect(SharedCodeSelection(data) == nil,"reject ambiguous messages, collections and invalid envelopes")
    }
    let preview = code.preview
    for (selection,value) in [
        ("Your verification code is 031459","031459"),
        ("Your Example security code is: 007-341. This code expires in 10 minutes.","007341"),
        ("001\u{202f}521 is your sign-in code. Don't share it.","001521"),
        ("Your one-time passcode: 00rT6B","00rT6B"),
        ("Your one-time password for Example Mail is 00rT6B.","00rT6B"),
        ("Your verification code for Example is:\n\n  012-003","012003"),
        ("001234 is your one time password. It expires in 5 minutes. Never share this code.","001234"),
        ("OTP for Example: 0008. Don’t share it with anyone! This code expires in 1 minute.","0008"),
        ("00aB07 is your sign-in code for Example Mail.","00aB07"),
        ("A1bc23 is your Example login code.","A1bc23"),
        ("OTP: 0041","0041"),
        ("Your sign-in code is:\r\n\r\n  00rT6B","00rT6B"),
        ("Your login code is\n031 459","031459"),
        ("Verification code:\n\t008-816.","008816"),
        ("Your one\u{2011}time passcode\u{00a0}is:\u{202f}000123","000123"),
        ("001\u{202f}521 is your sign\u{2011}in code. Don’t share it.","001521"),
        ("Your\u{2009}verification code is\u{202f} 012\u{2009}345.\r\n\r\n  Valid for 10 minutes.\r\nDon’t share this code.","012345"),
        ("OTP: 012345.\nDon't share it.","012345"),
        ("Use 031459 as your verification code","031459"),
        ("Use 00aB07 as your sign-in code for Example Mail. This code is valid for 1 minute.","00aB07"),
        ("Use 031459 to sign in to Example.\nNever share it with anyone!\nIt expires in 5 minutes.","031459"),
        ("Use 005-642 to log in to Example Mail. Valid for 10 minutes.","005642"),
        ("Enter this code to verify your email address:\r\n\r\n  00rT6B\r\nValid for 10 minutes.\r\nIf you didn’t request this code, you can safely ignore this email.","00rT6B"),
        ("Use the following code to sign in:\n001 521","001521"),
        ("Enter 031-459 to verify your phone number. Never share this OTP.","031459"),
        ("Use aB123Z to verify your identity.","aB123Z"),
        ("Your login code is 001234. If you did not request this, ignore this message.","001234"),
        ("Your Amex sign-in code is 001234","001234"),
        ("Your Old Navy verification code is 007342","007342"),
        ("Your Example verification code is:\n\n004-502\nValid for 10 minutes","004502"),
        ("009854 is your OTP.\n\tIt is valid for 5 minutes.","009854"),
        ("OTP\n0934","0934"),
        ("  VERIFICATION CODE:008816.\n","008816")
    ] {
        let archived = try NSKeyedArchiver.archivedData(withRootObject:selection as NSString,requiringSecureCoding:true)
        for data in [Data(selection.utf8),archived] {
            let sharedLine = SharedCodeSelection(data)
            expect(sharedLine?.code.value == value && sharedLine?.fromLine == true,"recognize explicitly shared sign-in line")
        }
        let paste = SharedCodeSelection(text:selection)
        expect(paste?.fromLine == true && paste?.code.value == value,"labeled Paste requires a preview")
        expect(SharedCodeSelection.labeledCode(in:selection)?.value == value,"review preserves the labeled code")
        expect(VerificationCode(selection) == nil,"Offer Verification Code and immediate insertion still require only the code")
    }
    for bare in ["031459","000 234","003-971","00aB07"] {
        expect(SharedCodeSelection.labeledCode(in:bare) == nil,"review requires a sign-in label")
        expect(IncomingVerification.code(in:bare) == nil,"incoming messages require a sign-in label")
    }
    let mail = "Hello Taylor,\r\n\r\nEnter this code to verify your email address:\r\n\r\n  00rT6B\r\nValid for 10 minutes.\r\nIf you didn’t request this, ignore this email.\r\n\r\nThanks,\r\nExample Mail"
    for (input,value) in [
        (mail,"00rT6B"),
        ("OTP: 0004","0004"),
        ("Your verification code is: 043562. Do not share this code with anyone.","043562"),
        ("Your Example login code is 038214. It expires in 5 minutes. Do not share this code.","038214"),
        ("Use 012345 to sign in to Example.","012345"),
        ("Your Example sign-in code is 001\u{202f}742. Never share it.","001742"),
        ("Use 034-067 to log in to Example. It expires in 5 minutes.","034067"),
        ("Welcome!\n\n001234 is your verification code.\nNever share this code.\nIt expires in 5 minutes.\n— Example","001234"),
        ("Hello there,\nYour sign-in code:\n00aB3X\n\nThanks for signing in.","00aB3X"),
        ("Hello,\nOTP:\n\n  004-572\n\n"+String(repeating:"Please do not reply to this message. ",count:10),"004572")
    ] {
        expect(IncomingVerification.code(in:input)?.value == value,"one labeled code in the automation input")
    }
    for (input,value) in [
        ("613527 is your Example code. Do not share it.","613527"),
        ("Example code: 012345. Use this code to sign in.","012345"),
        ("Your Example Mail code is 001-543.\r\nDon’t share this code with anyone!","001543"),
        ("007\u{202f}418 is your Example Mail code.\nNever share it.","007418"),
        ("Your code is: 018009. Enter it to log in.","018009")
    ] {
        expect(IncomingVerification.code(in:input)?.value == value,"require independent sign-in or secrecy wording")
        expect(SharedCodeSelection(text:input) == nil && SharedCodeSelection.labeledCode(in:input) == nil,
               "automation-only service messages stay out of manual flows")
    }
    expect(SharedCodeSelection(text:mail) == nil && SharedCodeSelection.labeledCode(in:mail) == nil,
           "automation support does not broaden manual Share, Paste or Review")
    let login = "Your verification code is 031459"
    for (input,value) in [
        ("Your Example login code is 00rT6B\r\n\r\n"+mail,"00rT6B"),
        ("031-459 is your sign-in code.\nHello,\n\nEnter 031\u{202f}459 to sign in.\nThis code will expire in 10 minutes.\nThanks","031459"),
        (login+"\n\nVerification code:\n031 459","031459"),
        ("Your sign-in code is 005-201. It will expire in 1 minute. Never share it.","005201"),
        ("Verification code:\n008124\nThis code is valid for the next 15 minutes.","008124")
    ] {
        expect(IncomingVerification.code(in:input)?.value == value,"recognize a single code across a mail subject and body or expiry notice")
        expect(SharedCodeSelection(text:input) == nil && SharedCodeSelection.labeledCode(in:input) == nil,
               "mail parsing stays out of manual sharing, pasting and review")
    }
    for input in [
        "Hello,\n031459\nRegards", "Order number:\n031459\nThanks", "Your password is 123456.",
        "Example code: 123456", "613527 is your Example code.", "Your code is 018009. Enjoy!",
        "Example code: 123456. Expires in 5 minutes.", "Your Example code is 0034. Never share it.",
        "Your Example code is SAVE50. Never share it.", "013456 is your promo code. Do not share it.",
        "Your discount code is 123456. Do not share it.", "Your order verification code is 013456.",
        "Tracking code: 001345. Do not share it.", "Your parcel security code is 001345.",
        "Use this coupon\n"+login, login+"\nTrack your shipment", "Your pickup code is 013456. Never share it.",
        "Your Visa code is 012345. Never share it.", "Your old Example code is 012345. Never share it.",
        "Your Example code is 012345. Never share it.\nOTP: 000045",
        "Your Example code is 012345.\nDo not share it.\n@example.test #012345",
        "Your Example code is 012345. Never share it.\nhttps://example.test",
        "Fwd: Your Example code is 012345. Never share it.",
        "OTP: 012345\n"+login, login+"\n031459", "Ticket 12\n"+login, login+"\nA1bc23",
        "Your login code is 00RT6B\n"+mail, "Your login code is 00rT6B\n"+mail+"\nTicket 12",
        login+"\nYour sign-in code is 031458", login+"\nYour sign-in code is 31459",
        login+"\n\n031 459", login+"\n"+login+"\n"+login, login+"\nTicket 031459\n"+login,
        login+"\nPayment approval\n"+login, login+"\nYour previous code\n"+login,
        login+"\nYour old sign-in code is 031459", "Your old login code is 031459\n"+login,
        login+"\nYour old one\u{2011}time passcode is 031459",
        login+"\n"+login+"\n@example.test #031459", login+"\n"+login+"\nhttps://example.test",
        login+"\n"+login+"\nExpires in 10 minutes.\nOTP: 111111",
        login+". It will expire in 0001 minutes.", login+". It will expire in 10 minutes. Call 123456.",
        login+". This code is valid for the next 0 minutes.", login+"\nIt will expire in 10 minutes.\n1234",
        login+"\nSecond OTP: 012 345", login+"\nIt expires in 10 minutes.\n0045",
        login+"\n@example.test #031459", login+"\nPlease visit example.test",
        "https://example.test\n"+login, login+"\nCall tel:555555", "Re: Login\n"+login,
        "Fwd: Sign in\n"+login, "On Monday, Sam wrote:\n"+login, "-----Original Message-----\n"+login,
        "> "+login, "Forwarded message\n"+login, "Expired\n"+login, login+"\nThis code is no longer valid.",
        "Your credit card\nSecurity code: 1234", "Purchase approval\nOTP: 012345", login+"\nCVV",
        login+"\n\u{202e}Hidden", login+"\n１２３４", "OTP:\n\n\n004572", "OTP:\n004\n572",
        login+"\n"+String(repeating:"a",count:4096), String(repeating:"\n",count:64)+login
    ] {
        expect(IncomingVerification.code(in:input) == nil,"reject ambiguous or unsafe automation input")
    }
    for selection in [
        "Your code is 903814", "Order number: 001234", "Your postal code is 12345", "Discount code: SALE123",
        "Your password is 001234", "Temporary password: A1bc23", "Your card security code is 1234",
        "Expired OTP: 031459", "Your old verification code is 003444", "0044 is your previous OTP",
        "Invalid login code:\n012345", "Your Mastercard security code is 1234", "Your Amex security code is 1234",
        "1234 is your American Express security code.", "Security code for Visa: 1234",
        "Use the following code to verify your card: 1234", "Enter 1234 to verify your purchase",
        "Enter this code to sign in:\n004459\n000123", "Enter this code to verify your email: 000333\n@example.test #000333",
        "Use this code to sign in: 000333. If you didn't request this, call 012345.",
        "Use 004478 to sign in. If you didn't request this, ignore this email. https://example.test",
        "Enter 000123 to verify your email. If you didn't request this, ignore this email. OTP: 031459",
        "1234 is your credit card verification code.", "Security code for your card: 0001",
        "OTP for Example 4567: 1234", "Verification code for example.test: 000000",
        "OTP for Example: 031459. It expires in 5 minutes. Your next code is 012345.",
        "OTP: 031459. It expires in 5 minutes. Do not share this code. https://example.test",
        "OTP: 031459. It expires in 5 minutes. Expires in 6 minutes.",
        "Your verification code is 123456 or 654321", "Verification code: 123456 123456",
        "Security code: 003971\n@example.test #003971", "OTP: 001234. https://example.test",
        "OTP: 01234\u{200b}5", "Your security code is 012345678", "OTP: 1A2B", "OTP: ABCDEF",
        "Verification code: 1234 5678", "OTP: 012345.\nDon't share it.\n996641", "OTP: 031-459/008-443",
        "Use 031459", "Use 031459 as your code", "Use 031459 to sign in to Example 5678",
        "Use 031459 to sign in to https://example.test", "Use 031459 to sign in to Example.test",
        "Use 031459 to sign in to Example.\n@example.test #031459",
        "Use 031459 as your security code for a card", "Use 031459 as your credit card verification code",
        "Use 031459 as your verification code for CreditCard", "Use 031459 to sign in to Example.\nCVC 123",
        "Use 031459 to sign in to Example. Valid for 1234 minutes.", "OTP: 031459. Valid for 0 minutes.",
        "Use 031459 as your OTP.\nValid for 5 minutes.\nExpires in 3 minutes.",
        "OTP: 031459\nDon't share this code.\nDo not share it.",
        "OTP: 031459.\n\n\nValid for 10 minutes.", "OTP: 031459.\nOpen your app to confirm.",
        "Use 031459 as your ſecurity code", "Use 031459 to sign in to Examp\u{202e}le",
        "Use 031\u{2009}\u{2009}459 as your verification code", "Use 031\n459 as your verification code",
        "Your login code is:\n001234\n005612", "OTP:\n\n\n001234", "OTP:\n001\n234",
        "OTP:\n001234\n@example.test #001234", "Login code:\nhttps://example.test/001234",
        "OTP:\n001234\nDo not share this", "OTP:\n001234\nOTP: 001234", "OTP:\n#001234",
        "Your security\ncode is 003444", "OTP:\n\u{202e}123456", "Order number:\n001234",
        "OTP: ００９８７６", "OTP: 000001. It expires in 1234 minutes.", "OTP: 012345"+String(repeating:" ",count:240)
    ] {
        expect(SharedCodeSelection(Data(selection.utf8)) == nil && SharedCodeSelection(text:selection) == nil &&
               SharedCodeSelection.labeledCode(in:selection) == nil,
               "reject ambiguous, oversized or domain-bound shares and pastes")
    }
    expect(preview.id == code.id && preview.ending == "59" && preview.masked == "••59",
           "masked preview belongs to the offered code")
    expect(preview.interval == issued...issued.addingTimeInterval(60),"preview uses original deadline")
    expect(VerificationCode("041459",now:issued)?.preview != preview,"equal endings are distinct offers")
    expect(code.value == "031459" && code.masked == "••59","preserve and mask verification code")
    expect(code.valid(at:issued) && !code.valid(at:issued.addingTimeInterval(-1)) &&
           !code.valid(at:issued.addingTimeInterval(60)),"short verification code lifetime")
    for split in [" ","-","\u{00a0}","\u{202f}","\u{2009}","\u{2011}"] {
        let selected = VerificationCode("  031"+split+"459\n",now:issued)
        expect(selected?.value == code.value && selected?.masked == code.masked &&
               selected?.valid(at:issued) == true,"normalize a selected code before masking and storage")
    }
    for raw in ["0000","00000","000000","0000000","00000000"] {
        expect(VerificationCode(raw)?.value == raw,"preserve every leading zero")
    }
    for raw in ["0b4AQ7","7Jk9MaX","01xVr9Q7","X0ABCDE","321K00"] {
        let mixed = VerificationCode(raw,now:issued)!
        expect(mixed.value == raw && mixed.preview.requiresLetters && mixed.valid(at:issued) &&
               mixed.preview.masked == "••"+String(raw.suffix(2)),"preserve case in a masked mixed code")
        let data = try JSONEncoder().encode(mixed)
        let decoded = try JSONDecoder().decode(VerificationCode.self,from:data)
        expect(decoded == mixed && !decoded.valid(at:issued.addingTimeInterval(60)),"mixed code expiry")
        expect(SharedCodeSelection(Data(raw.utf8))?.code.value == raw,"mixed code from Share")
    }
    expect(!preview.requiresLetters,"digits work with either layout")
    for raw in ["abcdef","ABCDE","AB123","12abcdef0","Q12 3F5","Q12-3F5","a1b_23","Ａb23CD","ᏟD3456","123ÄBC","ab12\nCD","a1b2\u{200B}CD"] {
        expect(VerificationCode(raw) == nil,"reject non-codes and ambiguous mixed selections")
    }
    for invalid in ["", "code 031459", "987", "012345678", "123  456", "👇1234", "1234\n5678",
                    "1234 5678","123-4567","12-3456","123\u{200b}456","123\n456","123\t456",
                    "1 2 3 4","123.456","123/456","123:456","123-45a","code 031 459",
                    "https://example.org/031-459","@example.org #031-459","031-459 000-001",
                    "１１２２", "@example.org #1234", "1234."] {
        expect(VerificationCode(invalid) == nil,"decline messages and malformed codes")
    }
    var boxes = CodeBoxSequence()
    let firstBox = UUID(), secondBox = UUID(), thirdBox = UUID()
    boxes.entered(firstBox,now:0)
    expect(!boxes.isContinuation,"allow whole code in first box")
    boxes.typedOne(in:firstBox,now:1)
    boxes.entered(secondBox,now:1.06)
    expect(boxes.isContinuation,"hide whole code after automatic advance")
    boxes.typedOne(in:secondBox,now:8)
    boxes.entered(thirdBox,now:8.08)
    expect(boxes.isContinuation,"slow typing with automatic advance")
    boxes.updated(hasText:true,now:8.15)
    boxes.deleting()
    boxes.updated(hasText:false,now:8.24)
    expect(boxes.isContinuation,"editing the last digit is not a whole-code reset")
    boxes.entered(UUID(),hasText:true,now:8.7)
    boxes.updated(hasText:true,now:8.72)
    boxes.updated(hasText:false,now:8.85)
    expect(boxes.isContinuation,"returning to an earlier digit keeps the offer hidden")
    boxes.entered(thirdBox,hasText:true,now:8.9)
    boxes.typedOne(in:thirdBox,now:9)
    boxes.entered(firstBox,now:9.02)
    expect(!boxes.isContinuation,"reset on immediate return to first box")
    boxes.typedOne(in:firstBox,now:10)
    boxes.entered(secondBox,now:11)
    expect(!boxes.isContinuation,"later field change is not an automatic advance")
    boxes.typedOne(in:secondBox,now:12)
    boxes.entered(thirdBox,now:12.07)
    boxes.entered(UUID(),now:12.08)
    expect(!boxes.isContinuation,"one manual key only accounts for one focus advance")
    boxes.typedOne(in:firstBox,now:13)
    boxes.updated(hasText:true,now:13.04)
    boxes.updated(hasText:false,now:13.12)
    boxes.updated(hasText:false,now:14)
    expect(boxes.isContinuation,"WebKit can advance to an empty box in the same document")
    boxes.updated(hasText:true,now:15)
    boxes.updated(hasText:false,now:15.01)
    expect(!boxes.isContinuation,"actual text followed by a clear is not a new box")
    boxes.typedOne(in:firstBox,now:16)
    boxes.deleting()
    boxes.updated(hasText:false,now:16.08)
    expect(!boxes.isContinuation,"immediate manual Delete restores a single field")
    boxes.typedOne(in:firstBox,now:17)
    expect(boxes.isContinuation,"manual entry immediately suppresses the whole code")
    boxes.updated(hasText:false,now:18)
    expect(!boxes.isContinuation,"late clear without a text callback restores the original offer")

    let editor = Typing(url:nil,defaults:nil)
    var output = ""
    editor.insert = { output += $0 }
    editor.emptyCodeField = { output.isEmpty }
    editor.configureField(.number,capitalization:.none,autoFill:.code,predictions:true)
    editor.context = { "" } // Cursor at the start in both the empty and occupied states
    editor.refresh(external:true)
    let stale = editor.codeSession!
    var reads = 0
    func redeem() -> String { reads += 1; return "031459" }
    output = "4"
    editor.insertCode(session:stale,read:redeem)
    expect(reads == 0 && output == "4","never consume a code after the field fills")
    editor.refresh(external:true)
    expect(editor.codeSession == nil,"no code offer with text after the caret")
    output = ""
    editor.refresh(external:true)
    let original = editor.codeSession!
    editor.insertCode(session:stale,read:redeem)
    expect(reads == 0 && stale != original,"a cleared field cannot reuse a prior callback")
    editor.insertCode(session:original,read:redeem)
    editor.insertCode(session:original,read:redeem)
    expect(reads == 1 && editor.codeSession == nil,"consume exactly once")
    expect(output == "031459" && !editor.canUndo && !editor.predictions,"one literal insertion")
    output = ""
    editor.endSession()
    editor.configureField(.number,capitalization:.none,autoFill:.code,predictions:true)
    editor.refresh(external:true)
    editor.insertCode(session:original,read:redeem)
    expect(output.isEmpty,"stale callback can't follow focus")
    let second = editor.codeSession!
    editor.configureField(.credential,capitalization:.none,autoFill:.none,predictions:true)
    editor.insertCode(session:second,read:redeem)
    expect(output.isEmpty && editor.codeSession == nil,"no code handoff to unrelated credentials")
    for layout in [Field.number,.decimal] {
        editor.configureField(layout,capitalization:.none,autoFill:.code,predictions:true)
        editor.refresh(external:true)
        let id = editor.codeSession!
        editor.insertCode(session:id) { "0b4AQ7" }
        expect(!editor.acceptsCodeLetters && output.isEmpty && editor.codeSession == id,
               "incompatible code leaves numeric receiver available")
    }
    editor.configureField(.numbersAndPunctuation,capitalization:.none,autoFill:.code,predictions:true)
    for alternate in [false,true] {
        editor.alternate = alternate
        editor.refresh(external:true)
        let current = editor.codeSession!
        expect(editor.symbols && editor.acceptsCodeLetters,"mixed offers are available on 123 and #+=")
        editor.insertCode(session:current) { "00s8Tf" }
        expect(output == "00s8Tf" && editor.codeSession == nil && !editor.canUndo && !editor.predictions,
               "a single tap inserts a mixed code literally from the punctuation pages")
        expect(editor.symbols && editor.alternate == alternate,"mixed insertion keeps the current page")
        editor.insertCode(session:current) { fatalError("one-time code was consumed twice") }
        output = ""
    }
    editor.refresh(external:true)
    let digits = editor.codeSession!
    output = "1"
    editor.insertCode(session:digits) { fatalError("partial input cannot consume a delayed code") }
    expect(editor.symbols && editor.alternate && output == "1","partial entry stays untouched")
    output = ""
    editor.alternate = false
    editor.symbols = false
    let abc = editor.codeSession!
    expect(editor.acceptsCodeLetters && output.isEmpty && abc != digits,"showing ABC does not consume a code")
    editor.insertCode(session:digits) { fatalError("123 callback followed focus to ABC") }
    editor.symbols = true
    editor.insertCode(session:abc) { fatalError("ABC callback consumed an offer after returning to 123") }
    expect(editor.symbols && editor.acceptsCodeLetters,"mixed codes remain available after returning to 123")
    editor.symbols = false
    editor.insertCode(session:abc) { fatalError("revisiting ABC restored a stale callback") }
    let freshABC = editor.codeSession!
    editor.configureField(.numbersAndPunctuation,capitalization:.none,autoFill:.code,predictions:true)
    editor.refresh(external:true)
    expect(freshABC == editor.codeSession && editor.acceptsCodeLetters,"a repeated trait update preserves ABC")
    editor.insertCode(session:freshABC) { "00s8Tf" }
    expect(output == "00s8Tf" && editor.codeSession == nil && !editor.canUndo && !editor.predictions,
           "preserve exact mixed code on ABC")
    output = ""
    editor.configureField(.credential,capitalization:.allCharacters,autoFill:.code,predictions:true)
    editor.refresh(external:true)
    let id = editor.codeSession!
    editor.insertCode(session:id) { "0b4AQ7" }
    expect(editor.acceptsCodeLetters && output == "0b4AQ7" && !editor.canUndo &&
           !editor.predictions && editor.codeSession == nil,"insert mixed code literally once")
}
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
    expect(text == input,"Delete restores unsplit input "+input)
    expect(typeLine(input+" ") == input+" ","remember refused split "+input)
}
for (input,target) in [("i lobe you","i love you"),("i eamt ti gi hone","i want to go home"),("ill be there in 5","I'll be there in 5"),("cant wait","can't wait")] {
    expect(typeLine(input+" ") == input+" ","no silent rewrite "+input)
    expect(typing.displayedOptions.contains(target),"offer "+target)
    typing.choose(target)
    expect(text == target+" ","accept "+target)
    typing.beginDelete()
    typing.endDelete()
    expect(text == input+" ","Delete restores the original phrase "+target)
    _ = typeLine(input+" ")
    expect(!typing.displayedOptions.contains(target),"phrase rejection "+target)
}
_ = typeLine("i lobe you ")
typing.resetPreferences()
_ = typeLine("i lobe you ")
text = "another document"
typing.choose("i love you")
expect(text == "another document","refuse stale phrase edit")
for (literal,offer) in [("were ready","we're ready"),("well meet","we'll meet"),("its time","it's time"),("lets talk","let's talk")] {
    expect(typeLine(literal+" ") == literal+" ","keep ambiguous spelling "+literal)
    expect(typing.displayedOptions.contains(offer),"offer contraction "+offer)
    typing.choose(offer)
    expect(text == offer+" ","accept contraction "+offer)
    expect(typing.undoLast() && text == literal+" ","undo contraction "+offer)
}
_ = typeLine("were ready ",prefix:"they ")
expect(!typing.displayedOptions.contains("we're ready"),"respect host context outside the current typing window")
_ = typeLine("were delayed ",prefix:"the guests, however, ")
expect(!typing.displayedOptions.contains("we're delayed"),"respect plural subjects across a parenthetical")
_ = typeLine("were delayed ",prefix:"hey, ")
expect(typing.displayedOptions.contains("we're delayed"),"allow a greeting before a shared predicate")
_ = typeLine("well decide ")
expect(typing.displayedOptions.contains("we'll decide"),"generalize from auxiliary verbs")
typing.choose("we'll decide")
expect(text == "we'll decide " && typing.undoLast() && text == "well decide ","undo a role-based repair")
_ = typeLine("well played ")
expect(!typing.displayedOptions.contains("we'll played"),"respect completed adjective")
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
expect(typing.undoLast() && text == "ill be there!","restore exact phrase punctuation")
let original = fresh()
for key in "wrold " { original.tap(String(key)) }
expect(text == "world ","initial autocorrect")
expect(original.undoLast(),"reject original correction")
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
// Correct a near miss through the suggestion strip, then replay it
// with jitter after relaunch. Deleting and typing must work independently.
let paused = fresh()
var pausedPreferences = Preferences()
pausedPreferences.preferCommon = false
pausedPreferences.learnSwipes = false
let pausedRoundTrip = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(pausedPreferences))
expect(!pausedRoundTrip.learnSwipes && !pausedRoundTrip.preferCommon,"swipe settings survive save")
paused.apply(pausedRoundTrip)
paused.swipe(ambiguous,fallback:"f")
paused.choose("good")
expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"learning disabled")
let swipeLearner = fresh()
swipeLearner.resetPreferences()
swipeLearner.swipe(ambiguous,fallback:"f")
expect(text == "food " && swipeLearner.options.contains("good"),"ambiguous baseline")
swipeLearner.choose("good")
let replay = fresh()
let nearbyPath = ambiguous.map { Point($0.x+0.02,$0.y+0.02) }
replay.swipe(nearbyPath,fallback:"f")
expect(text == "good ","learn nearby gesture after restart, got "+text)
replay.beginDelete()
replay.dragDelete(steps:1)
replay.endDelete()
replay.swipe(Layout.path("food"),fallback:"f")
expect(text == "food ","precise different gesture stays food")
replay.resetPreferences()
let retype = fresh()
retype.swipe(ambiguous,fallback:"f")
retype.backspace()
expect(text.isEmpty,"one Delete clears a rejected swipe")
for c in "good " { retype.tap(String(c)) }
let corrected = fresh()
corrected.swipe(nearbyPath,fallback:"f")
expect(text == "good ","learn delete and retype after restart, got "+text)
corrected.resetPreferences()
let noLearning = fresh()
noLearning.swipe(ambiguous,fallback:"f")
expect(text == "food ","reset clears learned swipe")
noLearning.beginDelete()
noLearning.dragDelete(steps:1)
noLearning.endDelete()
text = "elsewhere "
noLearning.refresh(external:true)
for c in "good " { noLearning.tap(String(c)) }
expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"never learn across a cursor move")
noLearning.endSession()
text = ""
noLearning.refresh()
noLearning.swipe(ambiguous,fallback:"f")
noLearning.beginDelete()
noLearning.dragDelete(steps:1)
noLearning.endDelete()
for c in "zebra " { noLearning.tap(String(c)) }
expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"unrelated retype ignored")
// A Backspace inside a fully tapped word should keep its remaining letters
// eligible for correction, without adopting any text supplied by the host.
do {
    let editor = fresh()
    func begin(_ raw:String, prefix:String = "", contacts:Bool = false) {
        editor.endSession()
        text = prefix
        editor.refresh()
        for c in raw {
            editor.tap(String(c),at:contacts ? Layout.centers[c] : nil,fixedTarget:true)
        }
    }
    begin("exatcx")
    editor.backspace()
    expect(editor.highlightedOption == "exact","offer the repair after deleting an extra letter")
    editor.tap(" ")
    expect(text == "exact ","commit the repair on Space after Backspace")
    editor.backspace()
    expect(text == "exatc","Delete restores the edited spelling")
    editor.tap(" ")
    expect(text == "exatc ","respect rejection after editing a typo")
    editor.resetPreferences()
    begin("wrolxx")
    editor.backspace()
    editor.backspace()
    editor.tap("d")
    editor.tap("!")
    expect(text == "world!","repair a retyped ending on punctuation")
    begin("hx",prefix:"te")
    editor.backspace()
    editor.tap(" ")
    expect(text == "teh ","do not adopt the host's word prefix after deleting")
    begin("tehx")
    text = "elsewhere tehx"
    editor.backspace()
    editor.tap(" ")
    expect(text == "elsewhere teh ","a changed document invalidates the tapped prefix")
    for (prefix,delimiter) in [("“","”"),("[","]"),("(",")"),("say \"","\""),("say “"," ")] {
        begin("exatc",prefix:prefix,contacts:true)
        editor.tap(delimiter)
        expect(text == prefix+"exact"+delimiter,"repair a delimited word inside "+prefix)
    }
    for delimiter in ["…","—","😂","❤️","👍🏽","🤷‍♂️"] {
        begin("exatc",contacts:true)
        expect(editor.highlightedOption == "exact","highlight before "+delimiter)
        editor.symbols = delimiter == "…" || delimiter == "—"
        editor.tap(delimiter)
        expect(text == "exact"+delimiter,"commit the repair against "+delimiter)
        editor.backspace()
        expect(text == "exatc","Delete restores the spelling without splitting "+delimiter)
        editor.tap(delimiter)
        expect(text == "exatc"+delimiter,"respect rejection before "+delimiter)
        editor.symbols = false
        editor.resetPreferences()
    }
    for suffix in ["4","#","*","1️⃣","©","❤","☕\u{FE0E}","-","'","@","_"] {
        begin("exatc",contacts:true)
        editor.tap(suffix)
        expect(text == "exatc"+suffix,"keep token intact before "+suffix)
    }
    begin("exatc",prefix:"@",contacts:true)
    editor.tap("😂")
    expect(text == "@exatc😂","emoji does not authorize editing a handle")
    begin("exatc",contacts:true)
    editor.canReplace = { false }
    editor.tap("❤️")
    expect(text == "exatc❤️","keep selection and right context safeguards for emoji")
    editor.canReplace = { true }
    for prefix in ["@","/","https://","foo[","name."] {
        begin("exatc",prefix:prefix,contacts:true)
        editor.tap(" ")
        expect(text == prefix+"exatc ","keep identifier "+prefix+"exatc")
    }
    editor.capitalize = true
    for method in ["hold","tap","choose","extend","reset"] {
        begin("exatc",contacts:true)
        expect(editor.highlightedOption == "Exact","highlight the swap before "+method)
        editor.tap(" ")
        expect(text == "Exact ","initial correction before "+method)
        editor.beginDelete()
        expect(text == "Exatc","Delete restores the original before "+method)
        switch method {
        case "hold":
            for _ in 0..<5 { _ = editor.repeatDelete() }
            expect(text.isEmpty,"repeat Delete clears the restored spelling")
        case "tap":
            editor.endDelete()
            editor.backspace()
            expect(text == "Exat","second Delete edits the restored spelling")
        case "choose":
            editor.endDelete()
            editor.choose("Exact")
            expect(text == "Exact ","accept the suggestion immediately after Delete")
        case "extend": editor.tap("s")
        default: editor.resetPreferences()
        }
        editor.endDelete()
        begin("exatc",contacts:true)
        editor.tap(".")
        expect(text == "Exact.","do not learn a rejection from "+method)
    }
    begin("exatcx",contacts:true)
    editor.backspace()
    expect(text == "Exatc" && editor.highlightedOption == "Exact","keep highlighted swap after Delete")
    editor.tap(" ")
    expect(text == "Exact ","commit highlighted swap after Delete")
    editor.backspace()
    editor.tap(" ")
    expect(text == "Exatc ","respect rejection of the swap")
    for pick in 1...2 {
        begin("exatc",contacts:true)
        editor.choose("Exact")
        expect(text == "Exact ","a deliberate selection still works after rejection")
        begin("exatc",contacts:true)
        editor.tap(" ")
        expect(text == (pick == 2 ? "Exact " : "Exatc "),"require two new choices to restore an undone swap")
    }
    editor.backspace()
    expect(text == "Exatc","the restored repair is still reversible")
    begin("exatc",contacts:true)
    editor.tap(" ")
    expect(text == "Exatc ","another rejection takes effect immediately")
    editor.systemRecognizes = { $0.lowercased() == "tomorrow" }
    begin("tommorowx",contacts:true)
    editor.backspace()
    editor.tap(" ")
    expect(text == "Tomorrow ","preserve automatic Shift and contacts after Backspace")
    editor.resetPreferences()
}
// A new spelling can be taught without adding any raw words or
// gesture examples to preferences. Only the active field can reuse it.
do {
    let editor = fresh()
    let name = "PatchPilot", token = name.lowercased()
    let stroke = Predictor.sample(Layout.path(token))
    func start(_ value:String = "") {
        editor.endSession()
        text = value
        editor.refresh()
    }
    func enter(_ word:String) {
        for c in word {
            if c.isUppercase { editor.toggleShift() }
            editor.tap(String(c).lowercased())
        }
    }
    func reject() {
        editor.swipe(stroke,fallback:"p")
        expect(!text.isEmpty && text != name+" ","unknown spelling absent before correction")
        editor.deleteWord()
        expect(text.isEmpty,"remove the entire rejected spelling")
    }
    let before = prefs.persistentDomain(forName:suite) as NSDictionary? ?? [:]
    reject()
    enter(name+" ")
    expect(text == name+" ","keep mixed case replacement "+text)
    editor.swipe(stroke.map { Point($0.x+0.12,$0.y-0.06) },fallback:"p")
    expect(text == name+" "+name+" ","one correction teaches a new spelling "+text)
    expect(editor.options.first == name,"draft spelling leads its swipe")
    editor.choose(name)
    enter("pat")
    expect(editor.highlightedOption == name,"offer just-taught name after three letters")
    editor.choose(name)
    expect(text == name+" "+name+" "+name+" ","accept temporary completion "+text)
    expect(before.isEqual(prefs.persistentDomain(forName:suite) ?? [:]),"temporary spelling leaves preferences alone")
    start()
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"field switch forgets the spelling")
    start()
    reject()
    enter(token)
    editor.choose(token)
    editor.swipe(stroke,fallback:"p")
    expect(text == token+" "+token+" ","quoted correction teaches a spelling")
    let alternative = editor.options.dropFirst().first
    if let alternative { editor.choose(alternative) }
    editor.swipe(stroke,fallback:"p")
    expect(alternative != nil && !editor.options.contains(token),"reject a temporary suggestion")
    start()
    reject()
    enter(name+" ")
    text = "new draft "
    editor.refresh(external:true)
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"external edits clear temporary vocabulary")
    start()
    reject()
    enter(name+" ")
    editor.resetPreferences()
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"reset forgets new spelling")
    start()
    var settings = Preferences()
    settings.learnSwipes = false
    editor.apply(settings)
    reject()
    enter(name+" ")
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"disabled learning skips unfamiliar names")
    start()
    editor.apply(Preferences())
    reject()
    enter(token+" ")
    editor.swipe(stroke,fallback:"p")
    expect(text == token+" "+token+" ","plain Space commits an uncorrected spelling")
    editor.deleteWord()
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(token),"deleting an entire learned swipe withdraws it")
    start()
    reject()
    enter(name+" ")
    editor.endSession()
    editor.refresh()
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"same text in new session cannot recover name")
    for field in [Field.credential,.email,.url,.number,.decimal] {
        start()
        editor.field = field
        editor.swipe(stroke,fallback:"p")
        editor.deleteWord()
        enter(name+" ")
        editor.swipe(stroke,fallback:"p")
        expect(!editor.options.contains(name),"literal fields skip draft learning")
    }
    editor.field = .normal
    start()
    reject()
    editor.predictions = false
    enter(name+" ")
    editor.predictions = true
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"predictions off skips new names")
    start()
    let straight = Predictor.sample(Layout.path("werty"))
    editor.swipe(straight,fallback:"w")
    expect(!text.isEmpty && text != "werty ","new name requires correction")
    editor.deleteWord()
    enter("werty")
    expect(editor.displayedOptions.contains("werty"),"straight gesture correction is selectable")
    editor.choose("werty")
    editor.swipe(straight,fallback:"w")
    expect(text == "werty werty ","replaying an ambiguous straight gesture "+text)
    // No prior swipe needed. Only the quoted button counts as an
    // explicit confirmation, and the host must have accepted the space.
    start()
    let quotedBefore = prefs.persistentDomain(forName:suite) as NSDictionary? ?? [:]
    enter(name)
    expect(editor.displayedOptions.first == name,"offer the literal new spelling")
    editor.choose(name)
    editor.swipe(stroke.map { Point($0.x-0.1,$0.y+0.1) },fallback:"p")
    expect(text == name+" "+name+" ","swipe a confirmed name on the first try "+text)
    expect(quotedBefore.isEqual(prefs.persistentDomain(forName:suite) ?? [:]),"typed spelling stays in draft")
    editor.choose(name)
    enter("pat")
    expect(editor.highlightedOption == name,"complete the confirmed spelling")
    editor.backspace()
    expect(text.hasSuffix("pa") && !editor.displayedOptions.contains(name),"refresh after deleting a prefix letter")
    enter("t")
    expect(editor.highlightedOption == name && editor.displayedOptions.dropFirst().first == name,
           "restore the confirmed suggestion after retyping a prefix letter")
    editor.backspace()
    text = "another field pa"
    editor.refresh(external:true)
    enter("t")
    expect(!editor.displayedOptions.contains(name),"external edit clears the retained name prefix")
    start()
    enter(name)
    editor.choose(name)
    enter("pat")
    expect(editor.highlightedOption == name,"confirmed completion before reset")
    editor.resetTypingHabits()
    expect(!editor.options.contains(name),"reset typing habits clears typed names")
    start()
    enter(token)
    expect(editor.displayedOptions.first == token,"quoted spelling even without dictionary neighbors")
    editor.choose(token)
    editor.swipe(stroke,fallback:"p")
    expect(editor.options.first == token,"confirmed lowercase name is available")
    start()
    enter(name+" ")
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"ordinary space does not teach a new name")
    start()
    let priorStore = prefs.persistentDomain(forName:suite) as NSDictionary? ?? [:]
    enter(name+" "+name+" ")
    editor.swipe(stroke,fallback:"p")
    expect(text == name+" "+name+" "+name+" ","repeat a name with taps, then swipe it: "+text)
    expect(priorStore.isEqual(prefs.persistentDomain(forName:suite) ?? [:]),"repeated draft spelling stays local to the field")
    editor.deleteWord()
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"deleting an inferred swipe removes the example")
    start()
    enter(name+" and "+name+" pat")
    expect(editor.highlightedOption == name,"complete a repeated name across intervening words")
    editor.resetTypingHabits()
    expect(!editor.options.contains(name),"reset clears repeated spellings")
    start(name+" ")
    enter(name+" pat")
    expect(!editor.options.contains(name),"host text alone cannot count as the first use")
    start()
    enter(name+" ")
    start(name+" ")
    enter(name+" pat")
    expect(!editor.options.contains(name),"a fresh session requires two new examples")
    start()
    enter(name+" ")
    editor.resetTypingHabits()
    enter(name+" pat")
    expect(!editor.options.contains(name),"reset also clears pending examples")
    start()
    enter(name+" "+name)
    editor.insert = { _ in }
    editor.tap(" ")
    editor.insert = { text += $0 }
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"a refused second separator is not confirmation")
    for toggle in [\Preferences.learnFromTyping,\Preferences.learnSwipes] {
        var settings = Preferences()
        settings[keyPath:toggle] = false
        start()
        editor.apply(settings)
        enter(name+" "+name+" pat")
        expect(!editor.options.contains(name),"both controls required for repeated names")
    }
    editor.apply(Preferences())
    start()
    editor.insertVerbatim(name)
    editor.choose(name)
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"quoted pasted name stays out of swipe vocabulary")
    start("@")
    enter(name)
    editor.choose(name)
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"quoted handle is not a standalone name")
    start()
    enter(name)
    editor.insert = { _ in }
    editor.choose(name)
    editor.insert = { text += $0 }
    editor.swipe(stroke,fallback:"p")
    expect(!editor.options.contains(name),"host refusal prevents learning")
    for toggle in [\Preferences.learnFromTyping,\Preferences.learnSwipes] {
        var settings = Preferences()
        settings[keyPath:toggle] = false
        start()
        editor.apply(settings)
        enter(name)
        editor.choose(name)
        editor.swipe(stroke,fallback:"p")
        expect(!editor.options.contains(name),"both controls required for typed names")
    }
    editor.apply(Preferences())
    start()
    var typedNames = Predictor.DraftSwipes()
    expect(typedNames.confirm("Mesage"),"confirm a near spelling")
    let ordinary = Predictor.sample(Layout.path("message"))
    let options = typedNames.rank(["message","massage"],points:ordinary,trail:ordinary,model:expanded)
    expect(options.first == "message","identical key sequence preserves familiar spelling")
    expect(options.contains("Mesage"),"offer indistinguishable name without inserting it")
    start()
    enter("Mesage")
    editor.choose("Mesage")
    editor.swipe(ordinary,fallback:"m")
    expect(editor.options.first?.lowercased() == "message" && editor.options.contains("Mesage"),
           "standard spelling leads until the first explicit correction "+editor.options.description)
    editor.choose("Mesage")
    editor.swipe(ordinary,fallback:"m")
    expect(editor.options.first == "Mesage","choosing a typed name teaches the actual gesture")
    editor.endSession()
    expect(!typedNames.confirm("Hiii") && !typedNames.confirm("hey123"),"ignore short and mixed credentials")
    var draft = Predictor.DraftSwipes()
    expect(!draft.teach("we",rejected:"wet",trail:stroke),"reject short tokens")
    expect(!draft.teach("hello123",rejected:"hello",trail:stroke),"reject digits")
    expect(!draft.teach("totally",rejected:"hello",trail:stroke),"reject unrelated replacement")
    expect(draft.isEmpty,"invalid examples leave no record")
    for w in ["patchpilot","taskforge","pixelmill","bytebake","devgarden","sprintdock","storbloom"] {
        expect(draft.teach(w,rejected:"other",trail:Predictor.sample(Layout.path(w))),"add example "+w)
    }
    expect(!draft.contains("patchpilot") && draft.contains("taskforge") && draft.contains("storbloom"),
           "evict the oldest of seven names")
    let short = Layout.path("hi")
    expect(draft.rank(["hi","ho"],points:short,trail:Predictor.sample(short),model:expanded) == ["hi","ho"],
           "unrelated short choices remain untouched with a full draft")
}
var swipeEdits = EditMemory(prefs)
let shape = Predictor.sample(ambiguous)
swipeEdits.teachSwipe(shape,from:"food",to:"good")
let initialBoost = swipeEdits.swipeBoost("good",trail:shape)
swipeEdits.teachSwipe(shape,from:"food",to:"good")
expect(initialBoost > 0 && swipeEdits.swipeBoost("good",trail:shape) > initialBoost,"repeat correction strengthens ranking")
swipeEdits.teachSwipe(shape,from:"good",to:"food")
expect(swipeEdits.swipeBoost("good",trail:shape) == 0,"opposite correction reverses learning")
expect(swipeEdits.swipeBoost("food",trail:Predictor.sample(Layout.path("zebra"))) == 0,"do not transfer unrelated shapes")
for i in 0..<70 {
    swipeEdits.teachSwipe(shape,from:"food",to:"choice"+String(i))
}
let savedSwipes = try JSONSerialization.jsonObject(with:prefs.data(forKey:"ducking.swipeExamples.v1")!) as? [[String:Any]]
expect(savedSwipes?.count == 64 && swipeEdits.swipeBoost("choice0",trail:shape) == 0,"bounded swipe history")
swipeEdits.clear()
expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"reset removes persisted examples")
// Teach the exact same ambiguous gesture with ordinary taps only.
let habitual = fresh()
habitual.resetTypingHabits()
func tapMessage(_ editor:Typing,_ message:String) {
    editor.endSession()
    text = ""
    editor.refresh()
    for key in message { editor.tap(String(key)) }
}
do {
    let editor = fresh()
    editor.resetPreferences()
    func typeAfter(_ left:String,_ spelling:String) {
        editor.endSession()
        text = left+" "
        editor.refresh()
        for c in spelling { editor.tap(String(c),at:Layout.centers[c]) }
    }
    // A key near its edge can still be intentional. Keep the proposed
    // replacement available and let explicit choices teach the reverse.
    // Keep the raw key fixed across repetitions so touch calibration
    // cannot turn the G into an F before the spelling model runs.
    func nearBoundary(_ raw:String, _ alternative:String) {
        editor.endSession()
        text = "a "
        editor.refresh()
        for (c,other) in zip(raw,alternative) {
            let a = Layout.centers[c]!, b = Layout.centers[other]!
            editor.tap(String(c),at:Point(a.x + 0.46*(b.x-a.x),a.y + 0.46*(b.y-a.y)),fixedTarget:true)
        }
    }
    expect(!bundled.preservesNeighbor("fearless",against:"gearless",after:"a"),"directed vocabulary evidence")
    expect(bundled.preservesNeighbor("cardies",against:"carries",after:""),"an attested plural can be intentional")
    expect(!bundled.preservesNeighbor("cardies",against:"carries",after:"She"),"strong context retains a repair")
    nearBoundary("gearless","fearless")
    expect(text == "a gearless" && editor.highlightedOption == nil,"avoid a misleading neighbor highlight")
    expect(editor.displayedOptions.dropFirst().first == "fearless","retain the alternative in the middle")
    editor.tap(" ")
    expect(text == "a gearless ","preserve the intended word near a boundary")
    editor.resetPreferences()
    for _ in 0..<2 {
        nearBoundary("gearless","fearless")
        editor.choose("fearless")
        expect(text == "a fearless ","honor an explicit neighbor choice")
    }
    nearBoundary("gearless","fearless")
    expect(text == "a gearless" && editor.highlightedOption == "fearless","preview the learned change before Space")
    editor.tap(" ")
    expect(text == "a fearless ","repeated picks take priority over the secondary dictionary")
    editor.backspace()
    expect(text == "a gearless","undo restores the uncommon word")
    nearBoundary("gearless","fearless")
    editor.tap(" ")
    expect(text == "a gearless ","declining the repair blocks a learned neighbor preference")
    editor.resetPreferences()
    for (left,word,alternative) in [("the","asturian","austrian"),("also","scheerer","scherer"),
                                     ("the","dilatant","distant"),("the","inexcitable","inevitable")] {
        typeAfter(left,word)
        expect(editor.displayedOptions.contains(alternative),"keep the competing suggestion for "+word)
        if word == "asturian" || word == "scheerer" {
            expect(editor.highlightedOption == nil,"avoid highlighting a competing uncommon name")
        }
        editor.tap(" ")
        expect(text == left+" "+word+" ","preserve extended spelling "+word)
    }
    typeAfter("the","asturian")
    editor.choose("austrian")
    expect(text == "the austrian ","allow intentional replacement of an extended spelling")
    editor.backspace()
    expect(text == "the asturian","undo a deliberate replacement of an extended spelling")
    editor.resetPreferences()
    var settings = Preferences()
    settings.learnFromTyping = false
    editor.apply(settings)
    typeAfter("the","asturian")
    editor.choose("austrian")
    editor.backspace()
    expect(text == "the asturian","undo an explicit spelling pick without learning")
    editor.apply(Preferences())
    typeAfter("have","recieved")
    expect(editor.highlightedOption == "received","keep highlighting a common transposition")
    editor.tap(" ")
    expect(text == "have received ","an extended entry can still be a common typo")
    editor.resetPreferences()
    for _ in 0..<2 {
        typeAfter("The","exercices")
        expect(editor.displayedOptions.contains("exercise"),"offer an alternative for an attested spelling")
        editor.choose("exercise")
    }
    typeAfter("The","exercices")
    editor.tap(" ")
    expect(text == "The exercise ","two deliberate choices outweigh an ambiguous print match")
    editor.backspace()
    expect(text == "The exercices","undo a learned correction of a printed spelling")
    typeAfter("The","exercices")
    editor.tap(" ")
    expect(text == "The exercices ","rejection takes priority over a learned repair")
    editor.resetPreferences()
}
do {
    let editor = fresh()
    tapMessage(editor,"im")
    expect(editor.highlightedOption == "I'm" && editor.displayedOptions.first == "im",
           "offer the first-person contraction beside the literal")
    editor.choose("I'm")
    expect(text == "I'm ","choose apostrophe")
    editor.backspace()
    expect(text == "im","Delete restores optional contraction without the trailing space")
    tapMessage(editor,"Im")
    expect(!editor.displayedOptions.contains("I'm"),"respect a declined optional contraction")
    editor.resetPreferences()
    for (raw,form) in [("ill","I'll"),("its","it's"),("whats","what's"),("Ive","I've"),("well","we'll")] {
        tapMessage(editor,raw)
        expect(editor.displayedOptions.contains(form),"show "+form)
        editor.tap(" ")
        expect(text == raw+" ","a choice never forces a replacement of "+raw)
    }
    tapMessage(editor,"theres")
    expect(editor.displayedOptions.contains("there's") && editor.displayedOptions.contains("theresa"),
           "keep a matching name beside the contraction")
    tapMessage(editor,"the shell")
    expect(!editor.displayedOptions.contains("she'll"),"noun after a determiner")
    tapMessage(editor,"they were")
    expect(!editor.displayedOptions.contains("we're"),"context vetoes an unlikely contraction")
    tapMessage(editor,"IM")
    expect(editor.displayedOptions == ["IM"],"preserve uppercase shorthand")
    var saved = Preferences()
    saved.words = ["Im"]
    editor.apply(saved)
    tapMessage(editor,"im")
    expect(!editor.displayedOptions.contains("I'm"),"personal spelling overrides the contraction")
    editor.apply(Preferences())
    for _ in 0..<2 {
        tapMessage(editor,"well")
        expect(editor.displayedOptions.contains("we'll"),"optional form remains available")
        editor.choose("we'll")
    }
    let again = fresh()
    tapMessage(again,"well")
    expect(again.highlightedOption == "we'll","repeat choices move the contraction to the center")
    again.tap(" ")
    expect(text == "well ","learned preference does not change a real word on Space")
    var paused = Preferences()
    paused.learnFromTyping = false
    again.apply(paused)
    tapMessage(again,"well")
    expect(again.highlightedOption != "we'll","pausing typing habits disables contraction promotion")
    again.apply(Preferences())
    tapMessage(again,"well")
    again.choose("we'll")
    again.backspace()
    tapMessage(again,"well")
    expect(!again.displayedOptions.contains("we'll"),"rejection beats a learned preference")
    again.resetPreferences()
    tapMessage(again,"enviornment ")
    expect(text == "environment ","recover an internal swap with familiar letter groups")
    again.backspace()
    expect(text == "enviornment","undo a longer swap")
    tapMessage(again,"fuschia")
    expect(again.displayedOptions.contains("fuchsia"),"offer a three-letter rotation")
    again.tap(" ")
    expect(text == "fuschia ","rotation alone never authorizes a silent edit")
    tapMessage(again,"reciever")
    expect(again.highlightedOption == "receiver","prefer a full repair over a longer completion")
    again.resetPreferences()
    prefs.removePersistentDomain(forName:suite)
}
do {
    let editor = fresh()
    editor.resetPreferences()
    tapMessage(editor,"depends in")
    expect(editor.displayedOptions.first == "in" && editor.displayedOptions.contains("on") &&
           editor.displayedOptions.contains("into"),"keep the literal, completion and contextual neighbor")
    editor.tap(" ")
    expect(text == "depends in ","a neighboring real word needs an explicit choice")
    for _ in 0..<2 {
        tapMessage(editor,"depends in")
        editor.choose("on")
        expect(text == "depends on ","accept a two-letter neighbor")
    }
    let again = fresh()
    tapMessage(again,"depends in")
    expect(again.highlightedOption == "on","two explicit picks teach a contextual preference")
    again.tap(" ")
    expect(text == "depends in ","learned preference cannot trigger automatic replacement")
    tapMessage(again,"working in")
    expect(again.highlightedOption != "on","keep two-letter preferences local to a phrase")
    var settings = Preferences()
    settings.learnFromTyping = false
    again.apply(settings)
    tapMessage(again,"depends in")
    expect(again.highlightedOption != "on","pausing learning disables promotion")
    settings.learnFromTyping = true
    again.apply(settings)
    tapMessage(again,"depends in")
    again.choose("on")
    again.backspace()
    expect(text == "depends in","Delete undoes the pick without a trailing space")
    tapMessage(again,"depends in")
    expect(!again.displayedOptions.contains("on"),"undo vetoes a learned repair in the same phrase")
    tapMessage(again,"working in")
    expect(again.displayedOptions.contains("on"),"a rejection does not affect another phrase")
    tapMessage(again,"want ot")
    expect(again.displayedOptions.contains("to"),"offer a reversal")
    tapMessage(again,"let me kn")
    expect(again.displayedOptions[1] == "know","keep a strong phrase completion")
    for phrase in ["know if","lots of","depends IN","want ig","want idk"] {
        tapMessage(again,phrase)
        let word = String(phrase.split(separator:" ").last!)
        expect(again.displayedOptions.first == word,"keep the literal in "+phrase)
        again.tap(" ")
        expect(text == phrase+" ","keep the original on Space for "+phrase)
    }
    again.resetPreferences()
    prefs.removePersistentDomain(forName:suite)
}
do {
    let editor = fresh()
    editor.capitalize = true
    func opening(_ raw:String, prefix:String = "", manual:Bool = false) {
        editor.endSession()
        text = prefix
        editor.refresh()
        if manual { editor.toggleShift() }
        for c in raw { editor.tap(String(c),at:Layout.centers[Character(c.lowercased())]) }
    }
    func edgeContact(_ raw:String, _ target:String, drift:Double, second:Bool = false) -> Bool {
        let taps = zip(raw,target).enumerated().map { i,pair in
            let from = Layout.centers[pair.0]!, to = Layout.centers[pair.1]!
            let x = from.x + drift*(to.x-from.x) + (second && i == 0 ? 0.48 : 0)
            return TouchProfile.Tap(point:Point(x,from.y + drift*(to.y-from.y)),fast:true)
        }
        return bundled.keySlipCandidate(raw,preview:target,taps:taps,profile:TouchProfile(),acceptsTitle:{ false })
    }
    expect(!bundled.keySlipCandidate("businessx",preview:"business",taps:[],profile:TouchProfile(),
                                    acceptsTitle:{ false }),"ignore an unmatched final tap")
    expect(!bundled.keySlipCandidate("whencever",preview:"whenever",taps:[],profile:TouchProfile(),
                                    acceptsTitle:{ false }),"do not delete an internal letter from a plausible rare spelling")
    expect(edgeContact("glorikus","glorious",drift:0.44),"a single contact toward the missing vowel")
    expect(!edgeContact("glorikus","glorious",drift:0),"a centered press keeps the weaker spelling")
    expect(!edgeContact("glorikus","glorious",drift:0.44,second:true),"multiple off-center taps weaken the repair")
    expect(!edgeContact("fractyres","fractures",drift:0.44),"a competing ending survives edge evidence")
    expect(!edgeContact("yeoling","yelling",drift:0.44),"an alternate initial survives edge evidence")
    expect(!edgeContact("druvers","drivers",drift:0.44),"preserve an equally close rival")
    let accepted = Set(["tomorrow","separate","occurred","definitely","something","recommend",
                        "experience","suspicious","hopefully","expected","carrying",
                        "movement","purposes","overdue","formal","minister",
                        "competitive","beautiful","separately","religion","spacecraft","articles",
                        "surprised","immediately","information","returning","interest","surprising",
                        "probably","security","someday","happiness","generous","interesting",
                        "business","living","beware","tonight","anniversary","president","goodbye",
                        "familiar","correct","decision","check","opposition","doubt"])
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    for (prefix,raw,word) in [("is ","expexted","expected"), ("","tommorow","Tomorrow"), ("please ","seperate","separate"),
                              ("that ","occured","occurred"), ("will ","definately","definitely"),
                              ("","hopefylly","Hopefully"), ("were ","expecred","expected"),
                              ("be ","carryibg","carrying"), ("be ","competitve","competitive"),
                              ("so ","beatiful","beautiful"), ("reported ","separatly","separately"),
                              ("am ","suprised","surprised"), ("come ","immediatly","immediately"),
                              ("What ","infomation","information"),
                              ("will ","pribably","probably"), ("the ","securitt","security"),
                              ("on ","bussiness","business"), ("is ","probalbly","probably"),
                              ("or ","tonnight","tonight"), ("my ","anniverssary","anniversary"),
                              ("is ","problably","probably"),
                              ("public ","spmeday","someday"), ("","intetesting","Interesting"),
                              ("","goodbey","Goodbye"), ("the ","presidetn","president"),
                              ("is ","familliar","familiar"), ("the ","corect","correct"),
                              ("key ","decission","decision"), ("","oppossition","Opposition"),
                              ("to ","checj","check"), ("i ","doibt","doubt")] {
        opening(raw,prefix:prefix)
        let original = text
        expect(editor.displayedOptions.dropFirst().first == word,"show system checked spelling "+raw)
        editor.tap(" ")
        expect(text == prefix+word+" ","system spelling agreement "+raw)
        editor.backspace()
        expect(text == original,"restore original after system spelling agreement")
        editor.tap(" ")
        expect(text == original+" ","respect rejected system spelling")
        opening(raw,prefix:prefix)
        editor.tap(" ")
        expect(text == original+" ","retain spelling after rejection across sessions")
        editor.resetPreferences()
    }
    for (left,raw,choice) in [("","checj","check"),("just","fixsd","fixed"),
                              ("the","firring","firing"),("foreign","studdent","student"),
                              ("will","figgt","fight"),("","desserve","deserve"),
                              ("to","repplaced","replaced"),("a","famiiliar","familiar"),
                              ("is","famillliar","familiar"),("the","deciission","decision"),
                              ("the","correct","corrects"),("the","possible","possibl")] {
        expect(!bundled.highlightedSlip(raw,preview:choice,previous:left),
               "protect ambiguous spelling, emphasis or completion "+raw)
    }
    editor.systemRecognizes = { accepted.contains($0.lowercased()) || $0 == "Familliar" }
    opening("familliar",prefix:"is ")
    editor.tap(" ")
    expect(text == "is familliar ","keep a name even when a repeated consonant looks accidental")
    editor.systemRecognizes = { accepted.contains($0.lowercased()) || $0 == "Expexted" }
    opening("expexted",prefix:"is ")
    editor.tap(" ")
    expect(text == "is expexted ","a recognized name wins over contextual evidence")
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    opening("expexted",prefix:"is ")
    editor.choose("expexted")
    opening("expexted",prefix:"is ")
    editor.tap(" ")
    expect(text == "is expexted ","explicitly retained contextual spelling")
    editor.resetPreferences()
    for (prefix,raw,stem) in [("flat ","mifror","mirror"),("other ","prkduct","product"),("their ","effott","effort")] {
        editor.systemRecognizes = { $0.lowercased() == stem }
        opening(raw,prefix:prefix)
        editor.tap(" ")
        expect(text == prefix+raw+" ","a plausible lost plural should block a silent change to "+stem)
    }
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    // The same spelling must have positive support from its context.
    expect(bundled.highlightedSlip("expexted",preview:"expected",previous:"is") &&
           !bundled.highlightedSlip("expexted",preview:"expected",previous:"under"),
           "use the preceding grammatical class for an ambiguous repair")
    for (left,raw,choice) in [("are","desvribe","describe"),("pays","proplse","propose"),
                              ("he","releaed","released"),("the","spaecraft","spacecraft")] {
        expect(!bundled.highlightedSlip(raw,preview:choice,previous:left),
               "skip a competing compound or rare spelling "+raw)
    }
    // An extra contact can coincide with a valid name, an intentional
    // repeat, or one of several plausible targets. Leave those literal.
    for raw in ["beeware","livinng","businesss","bussinesss","BUSSINESS","buSsiness"] {
        opening(raw,prefix:"on ")
        editor.tap(" ")
        expect(text == "on "+raw+" ","protect ambiguous or expressive spelling "+raw)
    }
    editor.systemRecognizes = { accepted.contains($0.lowercased()) || $0 == "Bussiness" }
    opening("bussiness",prefix:"on ")
    editor.tap(" ")
    expect(text == "on bussiness ","a system-recognized name vetoes the extra contact repair")
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    opening("bussiness",prefix:"on ")
    editor.choose("bussiness")
    opening("bussiness",prefix:"on ")
    editor.tap(" ")
    expect(text == "on bussiness ","an explicit keep vetoes extra contact repair")
    editor.resetPreferences()
    opening("seperate",prefix:"please ")
    editor.choose("seperate")
    opening("seperate",prefix:"please ")
    editor.tap(" ")
    expect(text == "please seperate ","honor explicit choice of quoted spelling")
    editor.resetPreferences()
    for raw in ["recommand","someting","SEPERATE","ToMMorow","definite","tomorrow",
                "experince","supicious","exprience","movemdnt","purpoees","overdye","fotmal","minidter",
                "reigion","spaecraft","COMPETITVE","CompetitVE","competit","suprising","intrest","SUPRISED",
                "orobably","yappiness","genetous","SECURITT","Securitt"] {
        opening(raw,prefix:"try ")
        editor.tap(" ")
        expect(text == "try "+raw+" ","keep protected system input "+raw)
    }
    opening("artcles",prefix:"an ")
    expect(editor.highlightedOption == "articles","show the plural candidate")
    editor.tap(" ")
    expect(text == "an artcles ","keep the literal when a singular ending competes")
    opening("artcles",prefix:"try ")
    editor.tap(" ")
    expect(text == "try articles ","retain an existing contextual plural repair")
    editor.resetPreferences()
    opening("competitve",prefix:"be ")
    expect(editor.highlightedOption == "competitive","highlight the missing vowel")
    editor.choose("competitve")
    opening("competitve",prefix:"be ")
    editor.tap(" ")
    expect(text == "be competitve ","keep an explicitly chosen spelling after a missed key")
    editor.resetPreferences()
    opening("expecred",prefix:"were ")
    editor.choose("expecred")
    opening("expecred",prefix:"were ")
    editor.tap(" ")
    expect(text == "were expecred ","respect literal choice for a neighboring-key typo")
    editor.resetPreferences()
    opening("suprised",prefix:"am ")
    editor.choose("suprised")
    opening("suprised",prefix:"am ")
    editor.tap(" ")
    expect(text == "am suprised ","respect a quoted rare spelling across sessions")
    editor.resetPreferences()
    editor.systemRecognizes = { accepted.contains($0.lowercased()) || $0 == "Suprised" || $0 == "Securitt" }
    opening("securitt",prefix:"the ")
    editor.tap(" ")
    expect(text == "the securitt ","recognize a title-cased name before changing the last key")
    opening("suprised",prefix:"am ")
    editor.tap(" ")
    expect(text == "am suprised ","keep a lowercase spelling recognized as a name")
    editor.systemRecognizes = { _ in true }
    opening("retuning",prefix:"the ")
    editor.tap(" ")
    expect(text == "the retuning ","respect a valid alternative to returning")
    opening("competitve",prefix:"be ")
    editor.tap(" ")
    expect(text == "be competitve ","preserve a learned missing-vowel spelling")
    opening("expecred",prefix:"were ")
    editor.tap(" ")
    expect(text == "were expecred ","respect a system spelling despite the neighbor match")
    opening("seperate",prefix:"please ")
    editor.tap(" ")
    expect(text == "please seperate ","system accepts both spellings")
    editor.systemRecognizes = { _ in false }
    opening("seperate",prefix:"please ")
    editor.tap(" ")
    expect(text == "please seperate ","no system dictionary means no override")
    editor.systemRecognizes = { accepted.contains($0.lowercased()) }
    editor.capitalize = false
    opening("tommorow",manual:true)
    editor.tap(" ")
    expect(text == "Tommorow ","manual Shift protects uncommon spelling")
    var overrides = Preferences()
    overrides.words = ["seperate","competitve","suprised"]
    editor.apply(overrides)
    opening("suprised",prefix:"am ")
    editor.tap(" ")
    expect(text == "am suprised ","respect personal spelling even with a highlighted alternative")
    opening("competitve",prefix:"be ")
    editor.tap(" ")
    expect(text == "be competitve ","personal spelling wins over a missing-vowel match")
    opening("seperate",prefix:"please ")
    editor.tap(" ")
    expect(text == "please seperate ","personal spelling wins over system agreement")
    editor.apply(Preferences())
    editor.systemRecognizes = { _ in false }
    editor.capitalize = true
    for (prefix,raw,word) in [("","diffferent","Different"), ("a ","posssible","possible"),
                              ("","suposed","Supposed"), ("was ","chalenge","challenge")] {
        opening(raw,prefix:prefix)
        let original = text
        expect(editor.highlightedOption == word,"show double consonant repair "+raw)
        editor.tap(" ")
        expect(text == prefix+word+" ","fix double consonant "+raw)
        editor.backspace()
        expect(text == original,"restore exact double consonant input "+raw)
        editor.tap(" ")
        expect(text == original+" ","do not insist on a rejected double consonant repair")
        editor.resetPreferences()
    }
    editor.capitalize = false
    opening("commmittee",manual:true)
    editor.tap(" ")
    expect(text == "Commmittee ","manual capital protects repeated key")
    for raw in ["heyyy","yesss","sooooner","excellllent","reallyyy","reallly","droPing",
                "droping","robbber","DIFFFERENT","posSsible"] {
        opening(raw,prefix:"try ")
        editor.tap(" ")
        expect(text == "try "+raw+" ","keep expressive, ambiguous or intentionally cased spelling "+raw)
    }
    var repeated = Preferences()
    repeated.words = ["diffferent"]
    editor.apply(repeated)
    opening("diffferent",prefix:"very ")
    editor.tap(" ")
    expect(text == "very diffferent ","personal spelling protects a repeat")
    editor.apply(Preferences())
    editor.systemRecognizes = { $0 == "posssible" }
    opening("posssible",prefix:"if ")
    editor.tap(" ")
    expect(text == "if posssible ","host recognizes repeated spelling")
    editor.systemRecognizes = { _ in false }
    editor.capitalize = true
    for (prefix,raw,word) in [("","hcildrren","Children"),
                              ("and ","bloockign","blocking"),
                              ("for ","exxampl","example")] {
        opening(raw,prefix:prefix)
        let original = text
        expect(editor.highlightedOption == word,"preview an endpoint repair "+raw)
        editor.tap(" ")
        expect(text == prefix+word+" ","apply two errors at either end "+raw)
        editor.backspace()
        expect(text == original,"restore the exact endpoint error "+raw)
        editor.tap(" ")
        expect(text == original+" ","respect the declined endpoint edit "+raw)
        editor.resetPreferences()
    }
    editor.capitalize = false
    for raw in ["minytee","beauyifull","stduie","luggnagg","HCILDRREN","hCildrren"] {
        opening(raw)
        editor.tap(" ")
        expect(text == raw+" ","protect ambiguous word or explicit casing "+raw)
    }
    opening("hcildrren",manual:true)
    editor.tap(" ")
    expect(text == "Hcildrren ","protect a manual Shift at the first letter")
    editor.systemRecognizes = { $0 == "bloockign" }
    opening("bloockign",prefix:"and ")
    editor.tap(" ")
    expect(text == "and bloockign ","host spelling vetoes an endpoint edit")
    editor.systemRecognizes = { _ in false }
    var custom = Preferences()
    custom.words = ["bloockign"]
    editor.apply(custom)
    opening("bloockign",prefix:"and ")
    editor.tap(" ")
    expect(text == "and bloockign ","personal spelling vetoes an endpoint edit")
    editor.capitalize = true
    custom.words = ["hcildren"]
    editor.apply(custom)
    opening("hcildrren")
    editor.tap(" ")
    expect(text == "Hcildrren ","nearby personal entry vetoes a competing endpoint edit")
    editor.apply(Preferences())
    for prefix in ["","Next. ","A new line\n"] {
        opening("tehcnolpgy",prefix:prefix)
        expect(editor.highlightedOption == "Technology" && editor.literal == "Tehcnolpgy",
               "preview a sentence-initial repair beside the actual spelling")
        editor.tap(" ")
        expect(text == prefix+"Technology ","automatic Shift permits a sentence-opening repair")
        editor.backspace()
        expect(text == prefix+"Tehcnolpgy","restore exact initial capitalization")
        editor.tap(" ")
        expect(text == prefix+"Tehcnolpgy ","keep the declined opening after Space")
        editor.resetPreferences()
    }
    editor.capitalize = false
    opening("tehcnolpgy",manual:true)
    editor.tap(" ")
    expect(text == "Tehcnolpgy ","manual Shift does not authorize the opening repair")
    editor.capitalize = true
    for raw in ["colymbus","dotless","onservqtion","artjsst","exlpodes","grudyge","idk","tehcNolpgy","TEHCNOLPGY"] {
        opening(raw)
        editor.tap(" ")
        expect(text == raw.prefix(1).uppercased()+raw.dropFirst()+" ","leave an uncertain opening intact "+raw)
    }
    editor.systemRecognizes = { $0.lowercased() == "tehcnolpgy" }
    opening("tehcnolpgy")
    editor.tap(" ")
    expect(text == "Tehcnolpgy ","system names veto sentence-opening repairs")
    editor.systemRecognizes = { _ in false }
    var settings = Preferences()
    settings.words = ["Tehcnolpgy"]
    editor.apply(settings)
    opening("tehcnolpgy")
    editor.tap(" ")
    expect(text == "Tehcnolpgy ","user spellings veto sentence-opening repairs")
    prefs.removePersistentDomain(forName:suite)
}
do {
    let editor = fresh()
    func center(_ raw:String) {
        editor.endSession()
        text = ""
        editor.refresh()
        for c in raw { editor.tap(String(c),at:Layout.centers[Character(c.lowercased())]) }
    }
    for (raw,word) in [("tehcnolpgy","technology"),("confidebxe","confidence"),
                       ("envuroment","environment"),("chidlrrn","children")] {
        center(raw)
        expect(editor.displayedOptions.first == raw && editor.highlightedOption == word,
               "preview a two-error repair for "+raw)
        editor.tap(" ")
        expect(text == word+" ","repair both errors on Space "+raw)
        editor.backspace()
        expect(text == raw,"Delete restores both errors "+raw)
        editor.tap(" ")
        expect(text == raw+" ","do not repeat a rejected repair "+raw)
    }
    editor.resetPreferences()
    center("of manind")
    expect(editor.highlightedOption == "mankind" && editor.displayedOptions.contains("maninder"),
           "retain an uncommon completion beside the proposed repair")
    for raw in ["artjsst","sciemtisst","merccifull","rxperiencs","wxpectes","panicful",
                "crowdweed","frowziness","TEHCNOLPGY","tehcNolpgy","tehhhnology"] {
        center(raw+" ")
        expect(text == raw+" ","preserve a competing spelling, casing or repeat "+raw)
    }
    editor.systemRecognizes = { $0 == "chidlrrn" }
    center("chidlrrn ")
    expect(text == "chidlrrn ","respect the host's vocabulary on compound errors")
    editor.systemRecognizes = { _ in false }
    var settings = Preferences()
    settings.words = ["chidlrrn"]
    editor.apply(settings)
    center("chidlrrn ")
    expect(text == "chidlrrn ","respect the user's spelling on compound errors")
    prefs.removePersistentDomain(forName:suite)
}
do {
    let editor = fresh()
    func typeCentered(_ raw:String) {
        editor.endSession()
        text = ""
        editor.refresh()
        for c in raw { editor.tap(String(c),at:Layout.centers[c]) }
    }
    typeCentered("if theu")
    expect(editor.highlightedOption == "they" && editor.displayedOptions.first == "theu",
           "short correction preview agrees with the intended pronoun")
    editor.tap(" ")
    expect(text == "if they ","context supports a neighboring letter over a deletion")
    editor.backspace()
    expect(text == "if theu","Delete restores the short spelling")
    typeCentered("if theu ")
    expect(text == "if theu ","rejection prevents another automatic repair")
    editor.resetPreferences()
    typeCentered("on theu ")
    expect(text == "on the ","same taps allow a different repair after a preposition")
    for phrase in ["next werk ", "if ig ", "if idk ", "if THEU ", "if tHeu "] {
        typeCentered(phrase)
        expect(text == phrase,"preserve optional spelling "+phrase)
    }
    editor.systemRecognizes = { $0 == "theu" }
    typeCentered("if theu ")
    expect(text == "if theu ","system spelling vetoes the short repair")
    editor.systemRecognizes = { _ in false }
    var settings = Preferences()
    settings.words = ["theu"]
    editor.apply(settings)
    typeCentered("if theu ")
    expect(text == "if theu ","a saved spelling vetoes the short repair")
    prefs.removePersistentDomain(forName:suite)
}
// Swiping the ambiguous turn and tapping the next word should get
// the same optional repair. Capture no text from an earlier document.
do {
    let editor = fresh()
    func type(_ letters:String) {
        for c in letters { editor.tap(String(c)) }
    }
    func start(_ ending:String, authored:Bool = true) {
        if authored { tapMessage(editor,"we ") }
        else {
            editor.endSession()
            text = "we "
            editor.refresh(external:true)
        }
        editor.swipe(clippedTurn,fallback:"a")
        type(ending)
    }
    editor.resetPreferences()
    editor.resetTypingHabits()
    start("dinner")
    expect(text == "we are dinner" && editor.displayedOptions.prefix(2).elementsEqual(["dinner","ate dinner"]),
           "keep literal and highlight the mixed repair before space")
    expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"a preview cannot train a swipe")
    editor.choose("ate dinner")
    expect(text == "we ate dinner ","accepting the preview adds one space")
    let prior = EditMemory(prefs)
    let matches = prior.matchingSwipes(Predictor.sample(clippedTurn),prefix:["we"])
    expect(matches[prior.swipeID("ate")]?.precise == true,"teach only the original authored swipe")
    expect(editor.undoLast() && text == "we are dinner" && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "restore literal and withdraw the mixed lesson")
    start("dinner ")
    expect(!editor.options.contains("ate dinner"),"respect an undone mixed repair")
    editor.resetPreferences()
    start("dinner ")
    expect(text == "we are dinner " && editor.options.first == "ate dinner","offer after space without applying")
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && editor.undoLast() && text == "we are dinner ","restore separator on undo")
    editor.resetPreferences()
    start("dinner!",authored:false)
    editor.choose("ate dinner")
    expect(text == "we ate dinner!" && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "retain punctuation and never train an external prefix")
    start("dinner")
    editor.canReplace = { false }
    editor.choose("ate dinner")
    expect(text == "we are dinner","selection blocks mixed correction")
    editor.canReplace = { true }
    start("dinner")
    text = "unrelated are dinner"
    editor.choose("ate dinner")
    expect(text == "unrelated are dinner","verify full snapshot before editing a matching suffix")
    start("dinner")
    type("s")
    editor.choose("ate dinner")
    expect(text == "we are dinners","continuing a word invalidates the old label")
    start("din")
    editor.moveCursor(-1)
    type("ner ")
    expect(!editor.options.contains("ate dinner"),"cursor move breaks the mixed candidate")
    start("din")
    editor.backspace()
    type("nner ")
    expect(!editor.options.contains("ate dinner"),"delete breaks the mixed candidate")
    start("din")
    editor.insertVerbatim("ner ")
    expect(!editor.options.contains("ate dinner"),"paste cannot complete a mixed repair")
    start("ready ")
    expect(text == "we are ready " && !editor.options.contains("ate ready"),"preserve an appropriate reading")
    start("dinner\n")
    expect(!editor.options.contains("ate dinner"),"do not carry a repair across a new line")
    var settings = Preferences()
    settings.learnSwipes = false
    editor.apply(settings)
    start("dinner")
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "accept without learning when paused")
    settings.add("Dinner")
    editor.apply(settings)
    start("dinner ")
    expect(!editor.options.contains("ate dinner"),"leave personal dictionary words alone")
    editor.apply(Preferences())
    editor.predictions = false
    start("dinner ")
    expect(!editor.options.contains("ate dinner"),"no mixed repair in a field without predictions")
    editor.predictions = true
    editor.field = .credential
    start("dinner ")
    expect(!editor.options.contains("ate dinner"),"no mixed repair for credentials")
    editor.field = .normal
    editor.resetTypingHabits()
    editor.resetPreferences()
}

// Insertions use one existing word on the right, without rewriting it
// or saving it in the local correction history.
do {
    let editor = fresh()
    editor.resetPreferences()
    editor.resetTypingHabits()
    var suffix = "", reads = 0
    editor.afterCursor = { reads += 1; return suffix }
    func place(_ left:String, _ right:String, _ path:[Point] = Layout.path("to")) {
        text = left
        suffix = right
        editor.endSession()
        editor.refresh()
        editor.swipe(path,fallback:"t")
    }
    place("go ","far")
    expect(text == "go too " && editor.options.first == "too" && editor.options.contains("to"),"read the following word for a repeated letter")
    editor.choose("to")
    expect(text == "go to ","keep the initial spelling reachable")
    place("go ","work")
    expect(text == "go to ","the same swipe can be an infinitive")
    place("go"," far")
    expect(text+suffix == "go too far","supply a leading space but reuse the following space")
    editor.choose("to")
    expect(text+suffix == "go to far","alternate preserves the existing space")
    editor.tap("a")
    expect(text+suffix == "go to a far","typing after a swipe adds only the internal space")
    place("go "," far")
    editor.choose("too")
    editor.swipe(Layout.path("very"),fallback:"v")
    expect(text+suffix == "go too very far","a second swipe keeps the host space")
    place("we ","dinner",clippedTurn)
    expect(text == "we ate " && editor.options.contains("are"),"use the following noun for an ambiguous swipe")
    place("we ","ready",clippedTurn)
    expect(text == "we are ","same clipped motion before an adjective")
    place("go ",". far")
    expect(text+suffix == "go to. far","never borrow a cue across a period")
    place("go ","\nfar")
    expect(text+suffix == "go to\nfar","never borrow a cue across a line")
    for name in ["FAR", "far@example.com", "far.net", "far_away", "far2"] {
        place("go ",name)
        expect(text == "go to ","ignore identifiers, addresses and acronyms")
    }
    place("say ",", please",Layout.path("hi"))
    expect(text+suffix == "say hi, please","no space before punctuation")
    if let emoji = editor.emojiSuggestion {
        editor.chooseEmoji(emoji)
        expect(text+suffix == "say 👋, please","emoji inherits the same insertion boundary")
    } else { expect(false,"insertion allows an emoji") }
    var custom = Preferences()
    custom.words = ["to"]
    editor.apply(custom)
    place("go ","far")
    expect(text == "go to ","preserve personal dictionary entries")
    editor.apply(Preferences())
    reads = 0
    editor.predictions = false
    place("go ","far")
    editor.predictions = true
    for field in [Field.credential,.email,.url,.number,.decimal] {
        editor.field = field
        place("go ","far")
    }
    editor.field = .normal
    editor.context = { nil }
    place("","far")
    expect(reads == 0,"do not fetch following text in literal fields, selections or when predictions are off")
    editor.resetPreferences()
}

// Repeated letters share a path. Do not teach a different gesture for
// the exact same stroke, and never use an unverified earlier sentence.
do {
    let editor = fresh()
    editor.resetPreferences()
    func toPhrase(_ cue:String, _ right:String, swipe:Bool = false) {
        tapMessage(editor,cue+" ")
        editor.swipe(Layout.path("to"),fallback:"t")
        if swipe { editor.swipe(Layout.path(right),fallback:"x") }
        else { for letter in right+" " { editor.tap(String(letter)) } }
    }
    tapMessage(editor,"go ")
    editor.swipe(Layout.path("to"),fallback:"t")
    for c in "far" { editor.tap(String(c)) }
    expect(text == "go to far" && editor.displayedOptions.prefix(2).elementsEqual(["far","too far"]),
           "preview a likely double before pressing Space")
    for c in "mers" { editor.tap(String(c)) }
    editor.choose("too far")
    expect(text == "go to farmers","drop a short preview as soon as the word grows")
    toPhrase("go","far")
    expect(text == "go to far " && editor.options.first == "too far","offer too far on an exact path")
    editor.choose("too far")
    expect(text == "go too far " && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "a double letter does not change motion learning")
    expect(editor.undoLast() && text == "go to far ","undo exact-path repair")
    toPhrase("go","far",swipe:true)
    expect(!editor.options.contains("too far"),"respect a rejected double across input modes")
    editor.resetPreferences()
    toPhrase("go","far",swipe:true)
    expect(text == "go to far " && editor.options.first == "too far","two-swipe continuation")
    toPhrase("go","work")
    expect(text == "go to work " && !editor.options.contains("too work"),"keep infinitive")
    toPhrase("from light","heavy")
    expect(!editor.options.contains("too heavy"),"protect a range after two words")
    tapMessage(editor,"did you ")
    editor.swipe(Layout.path("meet"),fallback:"m")
    for c in "yesterday " { editor.tap(String(c)) }
    expect(text == "did you meet yesterday " && !editor.options.contains("met yesterday"),
           "keep the auxiliary from two words back")
    var settings = Preferences()
    settings.add("Too")
    editor.apply(settings)
    toPhrase("go","far")
    expect(!editor.options.contains("too far"),"respect a personal spelling")
    editor.apply(Preferences())
    editor.resetTypingHabits()
    editor.resetPreferences()
    func double(_ word:String,_ following:String, after cue:String = "") -> String? {
        expanded.reconsider(Layout.path(word.lowercased()),alternatives:[word,"other"],
                            next:following,previous:cue)
    }
    expect(double("Were","invited") == "We're","recognize a participle without a memorized pair")
    expect(double("were","invited",after:"guests") == nil,"keep plural subjects before participles")
    expect(double("Well","discuss") == "We'll","use a modal verb construction")
    expect(double("well","discuss",after:"very") == nil,"left context can veto a learned role")
    expect(double("well","RESPOND") == nil,"role comparisons preserve acronyms")
    expect(double("its","only") == nil,"a possessive modifier does not identify a contraction")
    expect(expanded.reconsider(Layout.path("well"),alternatives:["well","other"],next:"decide",input:.typing) == nil,
           "wait for a word boundary when inferring the role")
    let lets = expanded.swipe(Layout.path("lets"),after:"site",phrasePrefix:["the","site"])
    expect(lets.first == "lets","a determiner and a singular subject select the verb lets")
    expect(double("Were","ready") == "We're","keep sentence case on contractions")
    expect(double("Well","meet") == "We'll","distinguish identical well and we'll paths")
    expect(double("Its","time") == "It's","offer contracted pronoun at sentence start")
    expect(double("ill","bring") == "I'll","capitalize the first person")
    expect(double("were","working",after:"they") == nil,"keep explicit subject")
    expect(double("were","working",after:"drivers") == nil,"respect an unfamiliar plural subject")
    expect(double("its","way",after:"on") == nil,"keep possessive determiner")
    expect(double("WERE","ready") == nil,"preserve uppercase acronyms")
    expect(expanded.reconsider(Layout.path("well"),alternatives:["well","other"],next:"play",input:.typing) == nil,
           "wait for play or played")
    expect(double("To","much") == "Too","keep sentence capitalization")
    expect(double("TO","much") == nil && double("to","FAR") == nil,"protect capitalized acronyms")
    expect(double("feel","asleep",after:"i") == "fell","resolve past tense")
    expect(double("fell","better",after:"we") == "feel","resolve present tense")
    expect(double("feel","asleep",after:"can") == nil,"respect a modal verb")
    expect(double("met","tomorrow",after:"never") == nil,"respect a participle cue")
    expect(double("to","early",after:"according") == nil,"keep fixed prepositions")
    expect(double("good","knows") == "god","distinguish identical good and god paths")
    expect(double("of","topic") == "off","resolve a repeated final key")
}

// A correction selected after the second swipe must train the first
// gesture only. An immediate Undo must also roll back that observation.
do {
    let editor = fresh()
    editor.resetPreferences()
    editor.resetTypingHabits()
    func offerMeal(_ t:Typing) {
        tapMessage(t,"we ")
        t.swipe(clippedTurn,fallback:"a")
        t.swipe(Layout.path("dinner"),fallback:"d")
        expect(text == "we are dinner " && t.options.first == "ate dinner","offer meal repair from authored taps")
    }
    offerMeal(editor)
    expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"showing a repair must not train it")
    editor.choose("ate dinner")
    let memory = EditMemory(prefs)
    let trace = Predictor.sample(clippedTurn)
    expect(memory.matchingSwipes(trace,prefix:["we"])[memory.swipeID("ate")]?.precise == true,
           "phrase selection remembers original gesture")
    expect(memory.matchingSwipes(trace,prefix:["how"]).isEmpty,"do not teach another phrase")
    expect(memory.matchingSwipes(Predictor.sample(Layout.path("dinner")),prefix:["we","are"]).isEmpty,
           "do not teach the second gesture")
    let resumed = fresh()
    tapMessage(resumed,"we ")
    resumed.swipe(clippedTurn,fallback:"a")
    expect(text == "we ate ","replay accepted phrase after relaunch")
    text = "we ate dinner "
    expect(editor.undoLast() && text == "we are dinner ","undo accepted meal")
    expect(prefs.data(forKey:"ducking.swipeExamples.v1") == nil,"undo withdraws the lesson")
    tapMessage(editor,"we ")
    editor.swipe(clippedTurn,fallback:"a")
    expect(text == "we are ","undo also rolls back the active swipe model")
    editor.resetPreferences()
    var settings = Preferences()
    settings.learnSwipes = false
    editor.apply(settings)
    offerMeal(editor)
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "accept phrase with learning off")
    editor.apply(Preferences())
    text = "we "
    editor.refresh(external:true)
    editor.swipe(clippedTurn,fallback:"a")
    editor.swipe(Layout.path("dinner"),fallback:"d")
    editor.choose("ate dinner")
    expect(text == "we ate dinner " && prefs.data(forKey:"ducking.swipeExamples.v1") == nil,
           "external text cannot create a phrase lesson")
    editor.resetTypingHabits()
}

do {
    var learned = EditMemory(prefs)
    learned.clear()
    let userTurn = Predictor.sample([Point(1.1,1.45),Point(4.22,0.62),Point(2.4,0.57)])
    let control = Predictor.sample([Point(1,1.5),Point(3.34,0.52),Point(2.5,0.5)])
    func boundary(_ m:EditMemory) -> Double? {
        m.turns(rejecting:m.swipeID("are"),prefix:["we"])[m.swipeID("ate")]?.threshold
    }
    for _ in 0..<3 { learned.teachSwipe(userTurn,from:"are",to:"ate",prefix:["we"]) }
    expect(boundary(learned) == nil,"corrections alone cannot move the turn boundary")
    expect(expanded.confirms("are",over:"ate",previous:"we",next:"ready"),"strong confirming context")
    expect(!expanded.confirms("are",over:"ate",previous:"we",next:"dinner"),"contradictory continuation")
    for _ in 0..<4 {
        learned.confirmSwipe(control,winner:"are",alternatives:["ate"],prefix:["they"]) { _ in true }
        learned.confirmSwipe(control,winner:"are",alternatives:["ate"],prefix:["we"]) { _ in false }
    }
    expect(boundary(learned) == nil,"weak or unrelated context cannot advance calibration")
    for _ in 0..<4 {
        learned.confirmSwipe(control,winner:"are",alternatives:["ate"],prefix:["we"]) { _ in true }
    }
    let stored = EditMemory(prefs)
    expect(boundary(stored) != nil,"learn separate turn profiles after confirmation")
    expect(expanded.swipe(Layout.path("are"),after:"we",memory:stored,phrasePrefix:["we"]).first == "are",
           "clear original survives gesture calibration")
    expect(stored.turns(rejecting:stored.swipeID("are"),prefix:["they"]).isEmpty,"turn profile stays scoped")
    learned.teachSwipe(control,from:"ate",to:"are",prefix:["we"])
    expect(boundary(learned) == nil,"a reverse correction retires the prior comparison")
    learned.clear()
    expect(!EditMemory(prefs).hasTurns,"reset forgets calibrated turns")
}
// Same imperfect lift can mean different words in different phrases.
do {
    func diagonal(_ end:Double) -> [Point] {
        (0...20).map { i in
            let t = Double(i)/20
            return Point(7.5+(end-7.5)*t,0.5+t)
        }
    }
    // Same motion, different sentence. Both choices stay in reach.
    for (cue,preferred,other) in [("yeah","ig","if"),("what","if","ig"),("even","if","ig")] {
        let guesses = expanded.swipe(diagonal(4.5),after:cue,phrasePrefix:[cue])
        expect(guesses.first == preferred && guesses.contains(other),"boundary after \(cue): \(guesses)")
    }
    expect(expanded.swipe(diagonal(5),after:"what",phrasePrefix:["what"]).first == "ig","clean ig beats a conditional cue")
    expect(expanded.swipe(diagonal(4),after:"yeah",phrasePrefix:["yeah"]).first == "if","clean if beats shorthand")
    // Different thumb offsets, both ending beyond the intended key.
    let driftG = [Point(8.02276,0.86366),Point(7.87199,0.94874),Point(7.78724,0.92972),
                  Point(7.58455,1.04312),Point(6.92305,1.25813),Point(5.83412,1.63987),
                  Point(5.12904,1.81601),Point(4.86507,1.89960),Point(4.80684,2.01243),Point(4.66695,2.04061)]
    let driftF = [Point(7.77926,0.72942),Point(7.74389,0.74505),Point(7.68276,0.67750),
                  Point(7.31292,0.78109),Point(6.36948,0.99922),Point(4.59582,1.33214),
                  Point(3.58304,1.50809),Point(3.40569,1.56325),Point(3.40657,1.56338)]
    expect(expanded.swipe(driftG).first == "ig","offset ig over of")
    expect(expanded.swipe(driftF).first == "if","overshot if over I'd")
    let path = diagonal(4.38)
    let similar = diagonal(4.44)
    let learner = fresh()
    learner.resetPreferences()
    learner.resetTypingHabits()
    tapMessage(learner,"yeah ")
    learner.swipe(path,fallback:"i")
    expect(text == "yeah if " && learner.options.contains("ig"),"close alternatives for ig: \(text) \(learner.options)")
    if learner.options.contains("ig") { learner.choose("ig") }
    expect(text == "yeah ig ","select ig")
    let reloaded = fresh()
    tapMessage(reloaded,"yeah ")
    reloaded.swipe(similar,fallback:"i")
    expect(text == "yeah ig ","learn similar lift in the same phrase: \(text)")
    tapMessage(reloaded,"yeah ")
    reloaded.swipe(diagonal(4),fallback:"i")
    expect(text == "yeah if ","keep clean if after learning ig")
    tapMessage(reloaded,"what ")
    reloaded.swipe(path,fallback:"i")
    expect(text == "what if ","leave an unrelated phrase alone")
    tapMessage(reloaded,"")
    reloaded.swipe(Layout.path("yeah"),fallback:"y")
    reloaded.swipe(similar,fallback:"i")
    expect(text == "yeah ig ","match a swiped cue after a tapped cue")
    let memory = EditMemory(prefs)
    let trail = Predictor.sample(path)
    let hit = memory.matchingSwipes(trail,prefix:["yeah"])[memory.swipeID("ig")]
    expect(hit?.precise == true && hit?.rejected == memory.swipeID("if"),"remember the rejected candidate")
    expect(memory.matchingSwipes(trail,prefix:["what"]).isEmpty,"limit correction to the typed cue")
    expect(memory.matchingSwipes(trail,prefix:["oh","yeah"]).count == 1,"match a one-word cue after another word")
    reloaded.resetPreferences()
    tapMessage(reloaded,"yeah ")
    reloaded.swipe(path,fallback:"i")
    reloaded.backspace()
    expect(text == "yeah ","one Delete preserves the swipe cue")
    for c in "ig " { reloaded.tap(String(c)) }
    let afterRetype = EditMemory(prefs)
    expect(afterRetype.matchingSwipes(trail,prefix:["yeah"])[afterRetype.swipeID("ig")] != nil,"retype keeps the original cue")
    expect(afterRetype.matchingSwipes(trail,prefix:["what"]).isEmpty,"retype stays in context")
    reloaded.resetPreferences()
    reloaded.resetTypingHabits()
    tapMessage(reloaded,"")
    text = "yeah "
    reloaded.refresh(external:true)
    reloaded.swipe(path,fallback:"i")
    if reloaded.options.contains("ig") { reloaded.choose("ig") }
    let stored = prefs.data(forKey:"ducking.swipeExamples.v1") ?? Data()
    let json = (try? JSONSerialization.jsonObject(with:stored)) as? [[String:Any]]
    expect(json?.count == 1 && json?.first?["scope"] == nil,"external text cannot seed a context preference")
    if let old = json?.first?.filter({ ["word","cells","count"].contains($0.key) }),
       let legacy = try? JSONSerialization.data(withJSONObject:[old]) {
        prefs.set(legacy,forKey:"ducking.swipeExamples.v1")
        let upgraded = EditMemory(prefs)
        expect(upgraded.swipeBoost("ig",trail:trail) > 0,"legacy swipe samples remain readable")
        expect(upgraded.matchingSwipes(trail,prefix:[])[upgraded.swipeID("ig")]?.precise == false,"legacy shapes have no precise match")
    }
    reloaded.resetPreferences()
    expect(EditMemory(prefs).matchingSwipes(trail,prefix:[]).isEmpty,"clear legacy swipe samples")
    reloaded.resetTypingHabits()
    var spellings = EditMemory(nil)
    spellings.rememberSwipe("meet",as:"met",prefix:["when","we"])
    expect(spellings.preferredSwipe("meet",among:["meet","met"],prefix:["when","we"]) == 1,"scoped shared-path preference")
    expect(spellings.preferredSwipe("meet",among:["meet","met"],prefix:["can","we"]) == nil,"no cross-phrase spelling leak")
}
tapMessage(habitual,"really good ")
expect(TypingHabits(prefs).bonus("good",after:["really"]) == 0,"one occurrence has no influence")
for _ in 0..<5 { tapMessage(habitual,"sounds really good ") }
let learned = TypingHabits(prefs)
do {
    var restored = learned
    let group = 6*26+3 // g … d
    expect(restored.needsCandidates && restored.frequent("good"),"use stored counts while the index loads")
    restored.finishIndex(restored.frequentWords(in:["good","bad"]))
    expect(!restored.needsCandidates && restored.frequent("good") && !restored.frequent("bad"),"index repeated words only")
    expect(restored.mayContain(bucket:group) && !restored.mayContain(bucket:0),"skip unrelated endpoint groups")
    expect(restored.preference("GOOD",over:"food",after:["sounds","really"]) > 0,"match a repeated cue ignoring case")

    var profile = TypingHabits(nil)
    for _ in 0..<2 { profile.record(["hope","he"]) }
    expect(profile.preference("he",over:"be",after:["hope"]) == 0,"two uses cannot trigger the extra phrase boost")
    for _ in 0..<3 { profile.record(["hope","he"]) }
    // A slightly low start between H and B on a short swipe.
    let stroke = [Point(6.18725,2.09046),Point(6.12410,2.05948),Point(6.10093,2.05226),
                  Point(5.79012,1.95055),Point(4.98355,1.44025),Point(3.67173,0.82015),
                  Point(2.87461,0.41262),Point(2.47928,0.21246),Point(2.42417,0.18659),
                  Point(2.34955,0.14896),Point(2.36363,0.06422)]
    expect(expanded.swipe(stroke,after:"hope",phrasePrefix:["hope"]).first == "be","unpersonalized reading")
    expect(expanded.swipe(stroke,after:"hope",habits:profile,phrasePrefix:["hope"]).first == "he","motion supports the habitual ending")
    expect(expanded.swipe(Layout.path("be"),after:"hope",habits:profile,phrasePrefix:["hope"]).first == "be","respect an exact change of intent")
    for _ in 0..<3 {
        profile.record(["i","hope","he"])
        profile.record(["i","hope","be"])
    }
    expect(profile.preference("he",over:"be",after:["i","hope"]) == 0,"tied specific cue overrides broader habit")
    profile.clear()
    profile.finishIndex(["he"])
    expect(!profile.frequent("he") && !profile.hasHistory,"late index cannot restore cleared habits")
    for _ in 0..<2 { profile.record(["good"]) }
    for _ in 0..<511 { profile.record(["more"]) }
    expect(!profile.frequent("good") && !profile.mayContain(bucket:group),"decay evicts obsolete endpoint groups")
}
let single = learned.bonus("good",after:[])
let pair = learned.bonus("good",after:["really"])
let triple = learned.bonus("good",after:["sounds","really"])
expect(single > 0 && pair > single && triple > pair,"phrase context outweighs simple frequency")
expect(learned.bonus("GOOD",after:["SOUNDS","REALLY"]) == triple,"usage ignores case")
let returning = fresh()
returning.swipe(ambiguous,fallback:"f")
expect(text == "good ","normal typing promotes good after relaunch, got "+text)
tapMessage(returning,"sounds really ")
returning.swipe(ambiguous,fallback:"f")
expect(text == "sounds really good ","context used when swiping, got "+text)
tapMessage(returning,"sounds really ")
returning.swipe(Layout.path("food"),fallback:"f")
expect(text == "sounds really food ","precise path wins against a learned phrase")
var pausedHabits = Preferences()
pausedHabits.learnFromTyping = false
returning.apply(pausedHabits)
tapMessage(returning,"")
returning.swipe(ambiguous,fallback:"f")
expect(text == "food ","pausing usage disables the boost")
returning.resetTypingHabits()
for _ in 0..<4 { tapMessage(returning,"sounds really good ") }
expect(TypingHabits(prefs).bonus("good",after:[]) == 0,"pausing and reset block learning")
returning.apply(Preferences())
returning.field = .email
for _ in 0..<4 { tapMessage(returning,"good ") }
returning.field = .normal
returning.predictions = false
for _ in 0..<4 { tapMessage(returning,"good ") }
returning.predictions = true
expect(TypingHabits(prefs).bonus("good",after:[]) == 0,"literal fields and disabled predictions excluded")
for _ in 0..<5 {
    tapMessage(returning,"")
    text = "sounds really "
    returning.refresh(external:true)
    for c in "good " { returning.tap(String(c)) }
}
let externalHabits = TypingHabits(prefs)
expect(externalHabits.bonus("good",after:["sounds","really"]) == externalHabits.bonus("good",after:[]),"pasted context is not learned")
returning.resetTypingHabits()
for _ in 0..<4 {
    tapMessage(returning,"")
    returning.swipe(Layout.path("good"),fallback:"g")
}
expect(TypingHabits(prefs).bonus("good",after:[]) == 0,"swipes do not teach their own results")
expect(prefs.object(forKey:"ducking.typingHabits.v1") == nil,"separate usage reset")
// Learn suggestions from verified taps. No changes to the host until selection.
do {
    let editor = fresh()
    editor.resetTypingHabits()
    tapMessage(editor,"daily ")
    let baseline = editor.options
    expect(!baseline.contains("build link"),"no custom ending on a clean profile")
    editor.resetTypingHabits()
    for _ in 0..<2 { tapMessage(editor,"daily build link ") }
    tapMessage(editor,"daily ")
    expect(editor.options == baseline,"two examples cannot change suggestions")
    // Two unfinished cues also count as exposures. Six of eight must
    // still support this continuation for the partial-word trial.
    for _ in 0..<4 { tapMessage(editor,"daily build link ") }
    tapMessage(editor,"daily ")
    expect(text == "daily " && editor.options.prefix(2) == ["build","build link"],"single and full learned ending: \(editor.options)")
    editor.choose("build link")
    expect(text == "daily build link " && editor.undoLast() && text == "daily ","accept and undo a personal phrase")
    tapMessage(editor,"daily bu")
    expect(editor.options.first == "build" && editor.displayedOptions.first == "bu","complete the matching partial and preserve literal: \(editor.displayedOptions)")
    editor.choose("build")
    expect(text == "daily build ","complete only the partial")
    tapMessage(editor,"daily xy")
    expect(!editor.options.contains("build"),"stop promoting on a conflicting letter")
    tapMessage(editor,"daily build ")
    expect(editor.options.first == "link","use both words as context")
    for _ in 0..<5 { tapMessage(editor,"nightly build report ") }
    tapMessage(editor,"nightly build ")
    expect(editor.options.first == "report","different cue with the same final word")
    tapMessage(editor,"daily build ")
    expect(editor.options.first == "link","more specific cue survives a tie on the last word")
    tapMessage(editor,"")
    editor.insertVerbatim("daily ")
    expect(editor.options == baseline,"paste cannot summon a learned ending")
    editor.field = .email
    tapMessage(editor,"daily ")
    expect(editor.options == baseline,"no personal phrase in literal fields")
    editor.field = .normal
    var paused = Preferences()
    paused.learnFromTyping = false
    editor.apply(paused)
    tapMessage(editor,"daily ")
    expect(editor.options == baseline,"paused suggestions")
    let relaunched = fresh()
    // Preparation runs at utility priority. Distinguish a slow worker
    // under parallel builds from an incorrect prediction after restore.
    let deadline = Date().addingTimeInterval(10)
    while relaunched.vocabulary != .ready && Date() < deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.05))
    }
    expect(relaunched.vocabulary == .ready,"vocabulary did not finish preparing after relaunch")
    tapMessage(relaunched,"daily build ")
    expect(relaunched.options.first == "link","restore predictions from aggregate counts")
    relaunched.resetTypingHabits()
    expect(relaunched.options == expanded.suggest("",after:"build",phrasePrefix:["daily","build"]),"reset immediately removes a pending suggestion")
    tapMessage(relaunched,"daily ")
    expect(relaunched.options == baseline,"reset clears recurring endings")
    for _ in 0..<4 { tapMessage(relaunched,"check api ") }
    tapMessage(relaunched,"check ")
    expect(relaunched.options.first == "API","learned technical terms keep their canonical case")
    for _ in 0..<4 { tapMessage(relaunched,"yeah ig ") }
    tapMessage(relaunched,"yeah ")
    expect(relaunched.options.first == "ig","learn a shorthand ending")
    tapMessage(relaunched,"yeah if")
    expect(text == "yeah if" && relaunched.displayedOptions.first == "if","typed if beats a learned alternative")
    var custom = Preferences()
    custom.words = ["ZyxQuack"]
    relaunched.apply(custom)
    for _ in 0..<4 { tapMessage(relaunched,"check zyxquack ") }
    tapMessage(relaunched,"check ")
    expect(relaunched.options.first != "ZyxQuack","a tied phrase cannot take over")
    for _ in 0..<4 { tapMessage(relaunched,"open zyxquack ") }
    tapMessage(relaunched,"open ")
    expect(relaunched.options.first == "ZyxQuack","personal spelling in learned suggestions")
    relaunched.apply(Preferences())
    tapMessage(relaunched,"open ")
    expect(!relaunched.options.contains("ZyxQuack"),"do not suggest a removed personal word")
    relaunched.resetTypingHabits()
    var weak = TypingHabits(nil)
    for _ in 0..<5 { weak.record(["daily"]); weak.record(["daily","build"]) }
    weak.record(["daily"])
    expect(weak.ending(after:["daily"])?.word == "build","five of six is dominant")
    weak.record(["daily"])
    expect(weak.ending(after:["daily"]) == nil,"five of seven no longer dominates")
    var contested = TypingHabits(nil)
    for _ in 0..<5 {
        for word in ["standup","build"] { contested.record(["daily"]); contested.record(["daily",word]) }
    }
    expect(contested.ending(after:["daily"]) == nil,"no winner on conflicting habits")
    for _ in 0..<6 { contested.record(["build","report"]) }
    expect(contested.ending(after:["daily","build"]) == nil,"never join separate pairs")
    var fading = TypingHabits(nil)
    for _ in 0..<4 { fading.record(["daily"]); fading.record(["daily","build"]) }
    expect(fading.ending(after:["daily"])?.word == "build","repeated cue is active")
    for i in 0..<1200 { fading.record(["old","phrase",String(i)]) }
    expect(fading.ending(after:["daily"]) == nil,"expired phrases disappear")
}
// Hold overall counts equal. The preceding word alone must now tip
// the same gesture either way, independently of the base language model.
var equalUse = TypingHabits(nil)
for _ in 0..<6 {
    equalUse.record(["sounds","good"])
    equalUse.record(["order","food"])
}
expect(expanded.swipe(ambiguous,habits:equalUse,phrasePrefix:["sounds"]).first == "good","sounds good")
expect(expanded.swipe(ambiguous,habits:equalUse,phrasePrefix:["order"]).first == "food","order food")
var boundedHabits = TypingHabits(nil)
for _ in 0..<5 { boundedHabits.record(["forgotten"]) }
expect(boundedHabits.bonus("forgotten",after:[]) > 0,"habit initially active")
for i in 0..<1200 { boundedHabits.record(["old","phrase",String(i)]) }
expect(boundedHabits.bonus("forgotten",after:[]) == 0,"old habits fade")
// Gesture thresholds use points. Deletion and cursor counts use graphemes.
expect(Editing.cursorSteps(-6.9) == 0 && Editing.cursorSteps(-14) == -2 && Editing.cursorSteps(21) == 3,"cursor steps")
expect([21,22,63,64,106].map(Editing.deleteSteps) == [0,1,1,2,3],"word thresholds")
expect(Editing.alternatives("e",shifted:true).prefix(2) == ["3","É"],"uppercase accents")
expect(Editing.alternatives("$",shifted:false).contains("₹"),"currency menu")
expect(Editing.deletionCount("") == 0 && Editing.deletionCount("a\n") == 1,"line boundary")
expect(Editing.deletionCount("👨‍👩‍👦 ") == 2 && Editing.deletionCount("we don’t  ") == 7,"delete composed characters")
_ = typeLine("we chillin ")
typing.deleteWord()
expect(text == "we " && typing.canUndo,"delete whole word")
expect(typing.undoLast() && text == "we chillin ","undo whole word")
typing.deleteWord()
typing.deleteWord(continuing:true)
expect(text.isEmpty && typing.undoLast() && text == "we chillin ","undo multi-word drag")
typing.deleteWord()
text += "other"
expect(!typing.undoLast() && text == "we other","ignore stale restore")
do {
    let editor = Typing(url:nil,defaults:nil)
    let original = "one two three four five six seven eight nine ten eleven twelve abcdefghijklm"
    var contents = original, pulses = 0, clicks = 0
    editor.context = { String(contents.suffix(96)) }
    editor.insert = { contents += $0 }
    editor.erase = { if !contents.isEmpty { contents.removeLast() } }
    editor.deleteFeedback = { pulses += 1 }
    editor.playClick = { clicks += 1 }
    editor.refresh()
    editor.beginDelete()
    expect(contents == original.dropLast() && pulses == 0,"immediate Delete with no duplicate touch pulse")
    expect(clicks == 1,"immediate Delete gets one system click request")
    var elapsed = editor.preferences.deleteDelay
    for i in 0..<12 {
        elapsed += editor.repeatDelete() ?? 0
        expect(contents == original.dropLast(i+2) && pulses == i+1,"single repeat \(i)")
    }
    expect(elapsed == 1875,"word acceleration delay")
    for _ in 0..<7 { elapsed += editor.repeatDelete() ?? 0 }
    expect(contents == "one two three four five " && elapsed == 4395 && pulses == 19,"one word per tick")
    expect(editor.repeatDelete() == 360 && contents == "one two three " && pulses == 20,"two words per tick")
    editor.endDelete()
    expect(editor.repeatDelete() == nil && pulses == 20,"lift stops repeat")
    expect(clicks == 21,"one click per delete step, including two-word batches")
    expect(editor.undoLast() && contents == original,"one undo restores entire hold")
    expect(clicks == 21,"restoring a long selection does not simulate key clicks")
    contents = "keep a"
    editor.beginDelete()
    editor.dragDelete(steps:1)
    expect(contents == "keep ","drag doesn't cross a single-letter word")
    editor.dragDelete(steps:2)
    editor.endDelete()
    expect(contents.isEmpty && editor.undoLast() && contents == "keep a","undo drag including first tap")
    contents = "abc👩🏾‍💻"
    editor.beginDelete()
    editor.endDelete()
    expect(contents == "abc","composed emoji is one deletion")
    editor.beginDelete()
    contents = "other document"
    expect(editor.repeatDelete() == nil && contents == "other document","foreign text stops repeat")
    editor.beginDelete()
    editor.endSession()
    expect(editor.repeatDelete() == nil && contents == "other documen","cancel on field change")
    var settings = Preferences()
    settings.haptics = false
    editor.apply(settings)
    let prior = pulses
    let priorClicks = clicks
    contents = "ab"
    editor.beginDelete()
    _ = editor.repeatDelete()
    expect(editor.repeatDelete() == nil && pulses == prior && contents.isEmpty,"silent and stop at start")
    expect(clicks == priorClicks+2,"haptic preference does not mute system click requests")
    editor.tap("a")
    editor.tap(" ",now:4)
    editor.tap(" ",now:4.2)
    expect(clicks == priorClicks+5,"double-space punctuation gets just one click per tap")
    editor.configureField(.email,capitalization:.none,autoFill:.emailLogin,predictions:false)
    let session = editor.addressSession
    editor.addressKey(.com,session:session)
    expect(clicks == priorClicks+6 && contents.hasSuffix(".com"),"one click for the entire domain suffix")
    editor.addressKey(.com,session:session &+ 1)
    expect(clicks == priorClicks+6,"a stale key does not click")
    expect(Editing.repeatCount("word\nnext ",words:2) == 5,"do not skip paragraph breaks")
    expect(Editing.repeatCount(String(repeating:"a",count:80),words:2) == 24,"bound a batch")
    expect(Editing.deleteRepeat(50,literal:true).words == 0,"numeric fields stay precise")
}
do {
    _ = typeLine("",prefix:"hello ")
    typing.swipe(Layout.path("world"),fallback:"w")
    let swipe = text
    typing.beginDelete()
    expect(text == "hello ","remove only the latest swipe")
    _ = typing.repeatDelete()
    typing.endDelete()
    expect(text == "hello" && typing.undoLast() && text == swipe,"hold continues by character and Undo restores both steps")
    typing.backspace()
    expect(text == "hello world","Undo does not rearm swipe removal")
    _ = typeLine("",prefix:"hello ")
    typing.swipe(Layout.path("world"),fallback:"w")
    text += "!"
    typing.backspace()
    expect(text == swipe,"external text cancels whole-swipe deletion")
    _ = typeLine("",prefix:"hello ")
    typing.afterCursor = { " today" }
    typing.swipe(Layout.path("world"),fallback:"w")
    expect(text == "hello world","swipe before existing separator")
    typing.backspace()
    expect(text == "hello ","remove only the inserted swipe")
    typing.afterCursor = { "" }
    for input in ["","good ","vibe cdoi","let me k","were ready "] {
        _ = typeLine(input)
        let words = typing.displayedOptions
        if let best = typing.highlightedOption, words.count > 1 {
            expect(words[1] == best,"center highest suggestion for "+input)
        }
    }
}
_ = typeLine("thnaks ")
typing.beginDelete()
typing.endDelete()
expect(text == "thnaks","Delete reverts the last autocorrection")
typing.tap(" ")
expect(text == "thnaks ","Space leaves the rejected spelling alone")
typing.backspace()
expect(text == "thnaks","plain typed word loses just its space")
var delta = 0
typing.move = { delta += $0 }
_ = typeLine("teh ")
typing.moveCursor(-2)
expect(delta == -2 && !typing.canUndo,"cursor invalidates pending change")
_ = typeLine("hey")
typing.tap(" ",now:10)
typing.tap(" ",now:10.3)
expect(text == "hey. " && typing.undoLast() && text == "hey ","period and undo")
typing.tap(" ",now:12)
typing.tap(" ",now:13)
expect(text == "hey   ","slow spaces")
for field in [Field.url,.email,.decimal,.number] {
    typing.field = field
    _ = typeLine("abc  ")
    expect(text == "abc  " && !typing.canReview,"literal field")
}
typing.field = .normal
for (letter,point) in Layout.centers {
    expect(grid.resolve(point) == .key(letter),"key center "+String(letter))
    for dx in [-0.49,0.49] {
        for dy in [-0.49,0.49] {
            expect(grid.resolve(Point(point.x+dx,point.y+dy)) == .key(letter),"key corner "+String(letter))
        }
    }
}
expect(grid.resolve(Point(-0.09,-0.07)) == .key("q"),"extended left and top margin")
expect(grid.resolve(Point(10.09,0.4)) == .key("p"),"extended right margin")
expect(grid.resolve(Point(0.01,1.4)) == .key("a") && grid.resolve(Point(9.99,1.9)) == .key("l"),"second row edges")
expect(grid.resolve(Point(1.4,2.25)) == .key("z") && grid.resolve(Point(8.59,2.85)) == .key("m"),"wider Z and M targets")
expect(grid.resolve(Point(1.25,2.3)) == .shift && grid.resolve(Point(8.75,2.4)) == .delete,"retain shift and delete")
expect(SuggestionBar.height == 44 && SuggestionBar.portraitReserve == 48 &&
       SuggestionBar.keyboardHeight(compact:false,width:440) == 272 &&
       SuggestionBar.keyboardHeight(compact:true,width:874) == 210, "reserve a full prediction strip and four 56 pt key rows")
do {
    typing.deferSwipeSpace = true
    func to() { typing.swipe(Layout.path("to"),fallback:"t") }
    _ = typeLine("")
    to()
    expect(text == "to","no trailing space after QuickPath")
    typing.tap(" ")
    expect(text == "to ","explicit Space after a swipe adds one separator")
    _ = typeLine("")
    to()
    to()
    expect(text == "to to","automatic separator between swipes")
    typing.backspace()
    expect(text == "to ","remove one complete swipe and preserve the preceding delimiter")
    _ = typeLine("")
    to()
    typing.tap(".")
    expect(text == "to.","place punctuation against a swipe")
    _ = typeLine("go ")
    to()
    for c in "far" { typing.tap(String(c)) }
    expect(text == "go to far" && typing.highlightedOption == "too far","deferred spacing preserves mixed repairs")
    typing.deferSwipeSpace = false
}
let portraitTop = 874 - 75 - SuggestionBar.keyboardHeight(compact:false,width:402)
expect(portraitTop == 546,"match native Notes keyboard edge on a 402 pt phone")
for (row,y) in [1794,1956,2118,2280].enumerated() {
    let top = portraitTop + SuggestionBar.portraitReserve + Double(row)*SuggestionBar.regularPitch + TapGrid.vertical
    expect(Int((top*3).rounded()) == y,"match native keycap top in row "+String(row))
}
expect(abs(SuggestionBar.portraitReserve+TapGrid.vertical-52) < 0.2,"native top edge to first keycap")
expect(ToolLink.make("https://example.org/?q={query}",query:"a&b #") == "https://example.org/?q=a%26b%20%23","escape quicklink parameters")
expect(ToolLink.make("https://{query}/",query:"example.org") == nil &&
       ToolLink.make("https://joe:abc@example.org/",query:"") == nil &&
       ToolLink.make("javascript:{query}",query:"test") == nil,"quicklinks require fixed HTTPS hosts")
do {
    let us = Locale(identifier:"en_US")
    expect(CurrencyQuery("25 usd eur")?.converted(at:Decimal(string:"0.93545")!,locale:us) == "23.39 EUR","ordinary exchange estimates use currency precision")
    expect(CurrencyQuery("1 USD JPY")?.converted(at:150.4,locale:us) == "150 JPY","yen amounts use whole units")
    expect(CurrencyQuery("1 USD KWD")?.converted(at:0.3083,locale:us) == "0.308 KWD","dinar amounts retain three places")
    expect(CurrencyQuery("1 JPY USD")?.converted(at:0.000123,locale:us) == "0.000123 USD","tiny conversions remain nonzero")
}
for text in ["25 USD EUR","25usd to eur","25.0000 usd  eUr"] {
    let pair = CurrencyQuery(text)
    expect(pair?.amount == 25 && pair?.base == "USD" && pair?.quote == "EUR","recognize only explicit currency pairs")
}
for text in ["USD EUR","25 usd usd","25 to usd to eur","1.23456 GBP EUR","25 USD to EUR please","12 USD &q=ABC","25 CAD 123","Paris"] {
    expect(CurrencyQuery(text) == nil,"keep unrelated input out of rate requests")
}
func visibleShortcut(_ choice:SuggestionBar.Shortcut, paste:Bool = false, snippets:Bool = false,
                     undo:Bool = false) -> SuggestionBar.Action? {
    choice.visible(pasteEnabled:paste,hasSnippets:snippets,canUndo:undo)
}
expect(SuggestionBar.Shortcut.quickFix.visible(pasteEnabled:false,hasSnippets:false,canUndo:false,canReview:true) == .quickFix &&
       visibleShortcut(.quickFix,undo:true) == .undo && visibleShortcut(.quickFix) == nil,"quick fix only when applicable, with undo priority")
expect(visibleShortcut(.automatic,paste:true,undo:true) == .undo, "undo after an edit")
expect(visibleShortcut(.automatic,paste:true,snippets:true) == nil && visibleShortcut(.automatic) == nil,
       "only the tools button by default, even with Full Access")
expect(SuggestionBar.Shortcut(rawValue:"review") == nil, "old wand pin cannot restore the wand")
expect(visibleShortcut(.snippets,snippets:true,undo:true) == .snippets &&
       visibleShortcut(.paste,paste:true) == .paste, "manual shortcuts remain available")
expect(visibleShortcut(.paste) == nil && visibleShortcut(.snippets) == nil, "unavailable shortcuts stay hidden")
expect(visibleShortcut(.hidden,paste:true,snippets:true,undo:true) == nil, "hide all shortcuts")
expect(SuggestionBar.widths(available:390,ideal:[52,65,41]) == [52,65,41].map { $0 + 232.0/3 },
       "equal space beside each label, including short words")
expect(SuggestionBar.widths(available:300,ideal:[140,66,34]) == [159,85,56],
       "reserve the smallest tap target before sharing the remaining space")
expect(SuggestionBar.widths(available:390,ideal:[42,142]) == [145,245],"size a pair by its rendered widths")
expect(SuggestionBar.widths(available:250,ideal:[180,110,30]) == [180,110,56],"allow full labels to scroll")
do {
    // At 360 points, the former all-or-nothing right slot disappeared
    // between a 119 and 121 point literal next to a 120 point completion.
    for width in [240.0, 320, 360, 396, 712] {
        var lastCenter:Double?
        for literal in 20...250 {
            let labels = [Double(literal),120]
            let pair = SuggestionBar.columnWidths(available:width,ideal:labels)
            let center = pair[0]+pair[1]/2
            let required = SuggestionBar.requiredWidth(ideal:labels)
            expect(pair.count == 2 && pair[0] >= max(56,labels[0]) && pair[1] >= labels[1] &&
                   pair[0]+pair[1] <= max(width,required)+0.001,"keep both labels and touch targets")
            if let lastCenter { expect(abs(center-lastCenter) <= 1.001,"no abrupt jump at the two-word cutoff") }
            if width >= required + max(56,labels[0]) + 30 {
                expect(abs(center-width/2) < 0.001,"center the winner when both side slots fit")
            }
            lastCenter = center
        }
    }
}
for width in [240.0,313.0,393.0,852.0] {
    for ideal in [[],[400.0,300,42],[80.0,180,25],[280.0,270,260],[200.0],[50.0,220],[25.0,35,196],[20.0,23,30]] {
        let columns = SuggestionBar.widths(available:width,ideal:ideal)
        let required = SuggestionBar.requiredWidth(ideal:ideal)
        let expected = ideal.isEmpty ? 0 : max(width,required)
        expect(abs(columns.reduce(0,+)-expected) < 0.001 &&
               zip(columns,ideal).allSatisfy { $0 >= max($1,56) },"fit labels and full touch targets")
        let gaps = zip(columns,ideal).compactMap { $0 > 56 ? ($0-$1)/2 : nil }
        expect(gaps.allSatisfy { abs($0-gaps[0]) < 0.001 },"match the space on both sides of each divider")
    }
}
// Sample the complete surface, including outer margins and row intersections.
for screenWidth in [320.0,393.0,402.0,430.0,852.0] {
    let w = (screenWidth-2*TapGrid.outerInset)/10
    let h = screenWidth > 500 ? 41.5 : 55
    var surface = TapGrid(width:w,height:h)
    let margin = surface.sideMargin(row:1)
    expect(margin.active == w/2 + 6.5 && margin.blank == margin.active,"guide spans the entire A/L margin")
    for distance in [0.0,0.5,2,6,12,margin.active-0.1] {
        let left = Point((distance-TapGrid.outerInset)/w,1.5)
        let right = Point((screenWidth-distance-TapGrid.outerInset)/w,1.5)
        _ = typeLine("")
        for point in [left,right] {
            if case .key(let key) = surface.resolve(point) {
                typing.tap(String(key),at:point,fixedTarget:surface.inGap(point,for:key))
            }
        }
        expect(text == "al","side margins insert A and L at distance "+String(distance))
    }
    var missed = 0
    for x in 0...Int(screenWidth) {
        for y in -4..<Int(h*3) {
            if surface.resolve(Point((Double(x)-TapGrid.outerInset)/w,Double(y)/h)) == .ignored { missed += 1 }
        }
    }
    expect(missed == 0,"default full coverage at "+String(screenWidth))
    for share in [0,25,50,75,100] {
        surface.areas = TapAreas(leftShare:share,upperShare:share,edgeReach:share,letterShare:share)
        let fraction = Double(share)/100
        for (row,keys) in Layout.rows.enumerated() {
            for (column,key) in keys.enumerated() {
                let frame = surface.keyFrame(row:row,column:column,top:4)
                for x in [frame.minX+0.01,frame.maxX-0.01] {
                    for y in [frame.minY+0.01,frame.maxY-0.01] {
                        let hit = surface.resolve(Point((x-TapGrid.outerInset)/w,(y-4)/h))
                        expect(hit == .key(key),"native target matches cutoff for "+String(key))
                    }
                }
            }
        }
        let guide = surface.sideMargin(row:1)
        expect(abs(guide.active - margin.blank*fraction) < 0.001,"side guide tracks cutoff")
        let split = 1 + (6*fraction-3)/w
        expect(surface.resolve(Point(split-0.001,0.5)) == .key("q") &&
               surface.resolve(Point(split+0.001,0.5)) == .key("w"),"letter gap cutoff")
        let line = 1 + (8.2*fraction-4.1)/h
        expect(surface.resolve(Point(0.75,line-0.001)) == .key("q") &&
               surface.resolve(Point(0.75,line+0.001)) == .key("a"),"row gap cutoff")
        let z = 1.5 + 3/w - fraction*(0.2+6/w)
        expect(surface.resolve(Point(z-0.001,2.5)) == .shift &&
               surface.resolve(Point(z+0.001,2.5)) == .key("z"),"shift gap cutoff")
        expect(surface.resolve(Point(10-z+0.001,2.5)) == .delete &&
               surface.resolve(Point(10-z-0.001,2.5)) == .key("m"),"delete gap cutoff")
        for row in 0...1 {
            let y = Double(row)+0.5
            let margin = Double(row)*0.5 + 3/w
            let edge = margin - fraction*(margin+3.5/w)
            expect(surface.resolve(Point(edge+0.001,y)) == .key(row == 0 ? "q":"a") &&
                   surface.resolve(Point(10-edge-0.001,y)) == .key(row == 0 ? "p":"l"),"both margins active")
            if share < 100 {
                expect(surface.resolve(Point(edge-0.001,y)) == .ignored &&
                       surface.resolve(Point(10-edge+0.001,y)) == .ignored,"edge exclusion is symmetric")
            }
        }
        for (letter,center) in Layout.centers {
            expect(surface.resolve(center) == .key(letter) && !surface.inGap(center,for:letter),"retain key centers")
        }
    }
}
// Simulate pad callbacks with duplicate deliveries and reversed lifts.
// Test on the actual horizontal and vertical cutoffs, including repeated keys.
for reverse in [true,false] {
    for interval in [0.0,0.015,0.045,0.095] {
        var roll = ThumbRoll<Int>()
        _ = typeLine("")
        for pair in 0..<16 {
            let time = 200+Double(pair)*0.25
            let points = pair.isMultiple(of:2)
                ? [Point(1,0.5),Point(1,0.5)]
                : [Point(1,1),Point(1.5,1)]
            for id in [0,1] {
                let stamp = time+interval*Double(id)
                if let old = roll.pending {
                    guard case .key(let c) = grid.resolve(points[old]) else { fatalError() }
                    typing.tap(String(c),at:points[old],fixedTarget:true,now:time)
                    roll.committed()
                }
                let instant = roll.begin(id,time:stamp,letter:true)
                expect(instant == (id == 1),"commit second thumb immediately")
                if instant == true, case .key(let c) = grid.resolve(points[id]) {
                    typing.tap(String(c),at:points[id],fixedTarget:true,now:stamp)
                    roll.committed()
                }
                expect(roll.begin(id,time:stamp,letter:true) == nil,"ignore duplicate pad callback")
            }
            for id in reverse ? [1,0] : [0,1] {
                expect(!roll.lift(id),"no double insert on lift")
            }
        }
        expect(text == String(repeating:"wwas",count:8),"seam roll preserves repeated and staggered taps")
    }
}
var slowRoll = ThumbRoll<Int>()
expect(slowRoll.begin(0,time:1,letter:true) == false,"single press allows swipe and hold")
slowRoll.committed()
expect(slowRoll.begin(1,time:1.3,letter:true) == false,"long overlap allows swipe")
expect(!slowRoll.lift(0) && slowRoll.lift(1),"only pending contact finishes")
let drift = [Point(2,1),Point(2.12,1),Point(2.3,1),Point(2.94,1)]
let adjacent = [Point(2,1),Point(2.18,1),Point(2.5,1),Point(2.83,1),Point(3,1)]
let swipe = Predictor.sample(Layout.path("hello"))
expect(!SwipeSensitivity.balanced.accepts(adjacent,duration:0.12,midWord:false,rollover:true),"overlap protects adjacent taps")
expect(SwipeSensitivity.balanced.accepts(swipe,duration:0.24,midWord:false,rollover:true),"retain deliberate swipes across rollover")
for word in ["bookkeeper","mississippi","qazwsxedc","allllll","keyboard","successfully"] {
    _ = typeLine("")
    for (index,letter) in word.enumerated() {
        let center = Layout.centers[letter]!
        let point = Point(center.x + (index.isMultiple(of:2) ? 0.39 : -0.39),center.y+0.39)
        guard case .key(let hit) = grid.resolve(point) else { failed += 1; continue }
        typing.tap(String(hit),at:point,now:100+Double(index)*0.045)
    }
    expect(text == word,"rapid corner taps preserve "+word)
}
expect(!SwipeSensitivity.balanced.accepts(drift,duration:0.085,midWord:false),"ignore displaced lift")
expect(!SwipeSensitivity.balanced.accepts(adjacent,duration:0.04,midWord:false),"ignore fast flick")
expect(SwipeSensitivity.balanced.accepts(adjacent,duration:0.125,midWord:false),"deliberate adjacent swipe")
let smallSweep = (0...10).map { Point(1.65+Double($0)*0.07,0.5) }
expect(SwipeSensitivity.balanced.accepts(smallSweep,duration:0.19,midWord:false),"slow adjacent sweep")
expect(!SwipeSensitivity.balanced.accepts(smallSweep,duration:0.19,midWord:false,rollover:true),"two thumb overlap is a tap")
expect(!SwipeSensitivity.balanced.accepts(smallSweep,duration:0.1,midWord:false),"fast small slide is a tap")
expect(!SwipeSensitivity.balanced.accepts(Array(repeating:Point(1.65,0.5),count:10)+[Point(2.35,0.5)],duration:0.2,midWord:false),"last frame slip is a tap")
expect(!SwipeSensitivity.balanced.accepts(adjacent,duration:0.125,midWord:true),"protect tapped word")
expect(!SwipeSensitivity.low.accepts(adjacent,duration:0.125,midWord:false),"lower sensitivity")
expect(SwipeSensitivity.low.accepts(swipe,duration:0.29,midWord:false),"normal swipe retained")
expect(!SwipeSensitivity.off.accepts(swipe,duration:0.29,midWord:false),"disable swipe")
expect(SwipeSensitivity.high.accepts(drift,duration:0.04,midWord:false),"legacy sensitivity")
do {
    // A clipped W to E in 90 ms is too short for the distance check alone.
    let we = [1.675,1.740,1.8375,2.065,2.286,2.325].map { Point($0,0.5) }
    let times = [0.010,0.030,0.050,0.070]
    func contact(_ path:[Point],_ samples:[Double], mode:SwipeSensitivity = .balanced,
                 midWord:Bool = false, overlap:Bool = false, timed:Bool = true) -> Bool {
        var motion = SwipeMotion()
        for (point,t) in zip(path.dropFirst().dropLast(),samples) {
            motion.observe(start:path[0],point:point,at:t)
        }
        return mode.accepts(path,duration:0.090,midWord:midWord,rollover:overlap,
                            movingFor:motion.movingTime(until:0.090),times:timed ? motion.times : [])
    }
    expect(contact(we,times) && !contact(we,times,timed:false),"recover a short braking swipe using sample times")
    expect(expanded.swipe(we).first == "we","clipped W to E decodes to we")
    expect(!contact(we,times,midWord:true) && !contact(we,times,overlap:true),"keep tap protections during typing")
    expect(!contact(we,times,mode:.low) && !contact(we,times,mode:.off),"only Balanced rescues a short stroke")
    let slip = [1.5,1.56,1.5,1.9,2.3,2.7,3.1,3.5].map { Point($0,0.5) }
    let late = [0.030,0.040,0.050,0.060,0.070,0.080]
    expect(!contact(slip,late) && contact(slip,late,timed:false),"a W that slides to R at lift stays W")
    expect(contact(slip,late,mode:.high),"high sensitivity keeps its original threshold")
    for invalid in [[0.01,0.03], [0.01,0.03,0.03,0.07], [0.01,0.03,0.02,0.07],
                    [0.01,0.03,0.05,0.09], [0.01,0.03,Double.nan,0.07]] {
        expect(SwipeIntent.phases(we,times:invalid,duration:0.09) == nil,"ignore invalid sample times")
        expect(SwipeIntent.trajectory(we,times:invalid,duration:0.09,moving:0.06) == nil,"ignore invalid trajectory timestamps")
    }
    var bounded = SwipeMotion()
    for i in 1...500 { bounded.observe(start:we[0],point:we[2],at:Double(i)/1000) }
    expect(bounded.times.count == 40,"bound timing storage on long gestures")
}
do {
    // Two synthetic contacts after skipping sub-point motion. The return
    // toward the starting point is part of a word, the late slide is a tap.
    let turn = [Point(1.861,1.147),Point(1.882,1.128),Point(1.779,1.158),
                Point(1.562,1.258),Point(1.407,1.569),Point(1.252,1.622),
                Point(1.153,1.653),Point(1.130,1.671),Point(1.199,1.680),
                Point(1.641,1.680),Point(1.706,1.685),Point(1.750,1.690),
                Point(1.725,1.673)]
    let times = (1...11).map { 0.2367*Double($0)/14 }
    func curve(_ mode:SwipeSensitivity, mid:Bool = false, overlap:Bool = false) -> Bool {
        mode.accepts(turn,duration:0.2367,midWord:mid,rollover:overlap,
                     movingFor:0.2367-times[2],times:times)
    }
    expect(curve(.balanced) && expanded.swipe(turn,after:"that",phrasePrefix:["that"]).first == "was",
           "recover a compressed three-letter turn")
    expect(!curve(.low) && !curve(.off) && !curve(.balanced,mid:true) && !curve(.balanced,overlap:true),
           "keep compact turn recovery out of overlapping taps and low sensitivity")
    let lateSlide = [Point(5.948,1.547),Point(5.960,1.518),Point(5.961,1.540),
                     Point(5.955,1.554),Point(6.032,1.456),Point(6.209,1.229),
                     Point(6.479,0.979),Point(6.861,0.776),Point(7.292,0.561),Point(7.850,0.445)]
    let lateTimes = [1,2,3,5,6,7,8,9].map { 0.07017*Double($0)/10 }
    expect(!SwipeSensitivity.balanced.accepts(lateSlide,duration:0.07017,midWord:false,
            movingFor:0.07017-lateTimes[4],times:lateTimes),"late H release stays a tap")
}
do {
    // Same H and I, same 50 ms contact, different motion at lift.
    let sweep = [0.0,0.08,0.32,0.68,0.92,1.0].map { Point(6+1.5*$0,1.5-$0) }
    let slip = [0.0,0.02,0.04,0.10,0.40,1.0].map { Point(6+1.5*$0,1.5-$0) }
    func fast(_ path:[Point], duration:Double = 0.05, mode:SwipeSensitivity = .balanced,
              midWord:Bool = false, overlap:Bool = false) -> Bool {
        var motion = SwipeMotion()
        for i in 1..<(path.count-1) {
            motion.observe(start:path[0],point:path[i],at:duration*Double(i)/Double(path.count-1))
        }
        return mode.accepts(path,duration:duration,midWord:midWord,rollover:overlap,
                            movingFor:motion.movingTime(until:duration),times:motion.times)
    }
    expect(fast(sweep),"braking at I can complete a fast swipe")
    expect(expanded.swipe(sweep,after:"say",phrasePrefix:["say"]).first == "hi","fast H to I after say")
    expect(!fast(slip),"release slip from H stays a tap")
    let late = [Point(6.25,1.37),Point(6.19,1.34),Point(6.27,1.40),Point(6.41,1.31),
                Point(6.80,1.14),Point(7.30,0.84),Point(7.80,0.39)]
    expect(!fast(late,duration:0.106),"reject a late accelerating slip even if it crosses a full key")
    expect(!fast(sweep,midWord:true) && !fast(sweep,overlap:true),"protect typing and overlapping taps")
    expect(!fast(sweep,duration:0.039),"respect the minimum fast swipe duration")
    expect(!SwipeSensitivity.balanced.accepts(sweep,duration:0.05,midWord:false),"require observed motion")
    expect(!fast(sweep,mode:.low) && !fast(sweep,mode:.off),"fast override only in Balanced")
    expect(fast(slip,mode:.high),"preserve High sensitivity")
}
do {
    // Same 60 ms contact and endpoints. UIKit omitted idle events.
    // A late lift from T can travel all the way to O in three samples.
    func wide(_ xs:[Double], mode:SwipeSensitivity = .balanced) -> Bool {
        let path = xs.map { Point($0,0.5) }
        let times = [0.03,0.04,0.05]
        var motion = SwipeMotion()
        for i in times.indices { motion.observe(start:path[0],point:path[i+1],at:times[i]) }
        return mode.accepts(path,duration:0.06,midWord:false,
                            movingFor:motion.movingTime(until:0.06),times:motion.times)
    }
    let slip = [4.5,4.54,5.68,7.04,8.5]
    expect(!wide(slip),"late movement across four keys stays T")
    expect(wide([4.5,6.50,7.47,8.15,8.5]),"braking onto O still swipes to")
    expect(wide(slip,mode:.high),"high sensitivity keeps the wide drag")
}
do {
    // Use the same total press duration and geometry for a tap that
    // slipped at lift and a deliberate drag. Only the sample times vary.
    let points = (0...8).map { Point(1.5+Double($0)/8,0.5) }
    func timed(_ path:[Point],_ delay:Double, mode:SwipeSensitivity = .balanced) -> Bool {
        var motion = SwipeMotion()
        for i in 1..<(path.count-1) {
            let t = delay+(0.18-delay)*Double(i)/Double(path.count-1)
            motion.observe(start:path[0],point:path[i],at:t)
        }
        return mode.accepts(path,duration:0.18,midWord:false,movingFor:motion.movingTime(until:0.18),times:motion.times)
    }
    // The OS may withhold stationary samples before a release slip.
    // Moving for 48 ms cleared the legacy cutoff even after a long hold.
    let flick = [1.5,1.70,1.94,2.20,2.50].map { Point($0,0.5) }
    expect(!timed(flick,0.116),"accelerating release over E stays W")
    let release = [1.5,1.53,1.51,1.54,1.58,1.75,1.95,2.22,2.5].map { Point($0,0.5) }
    expect(!SwipeSensitivity.balanced.accepts(release,duration:0.13,midWord:false,movingFor:0.048),
           "avoid interpreting a slip after a short press as a swipe")
    expect(SwipeSensitivity.high.accepts(release,duration:0.13,midWord:false,movingFor:0.048),
           "high sensitivity still accepts the same slip")
    let clipped = [1.75,1.77,1.80,1.85,1.91,2.01,2.09,2.15,2.20,2.24,2.25].map { Point($0,0.5) }
    expect(timed(clipped,0),"braking into E after half a key width")
    expect(expanded.swipe(clipped).first == "we","decode the deliberate partial swipe")
    expect(!timed(clipped,0,mode:.low),"low sensitivity keeps the partial swipe a tap")
    expect(!SwipeSensitivity.balanced.accepts(clipped,duration:0.18,midWord:false,rollover:true,movingFor:0.09),
           "never rescue a partial swipe during thumb overlap")
    expect(!SwipeSensitivity.balanced.accepts(clipped,duration:0.18,midWord:true,movingFor:0.09),
           "never rescue a partial swipe in a tapped word")
    expect(timed(points,0),"steady W to E motion")
    expect(!timed(points,0.16),"delayed lift slip stays W")
    expect(!timed(points,0.16,mode:.low),"low sensitivity protects a delayed slip")
    expect(timed(points,0.16,mode:.high),"leave high sensitivity alone")
    expect(!timed(points,0,mode:.off),"off still means tap")
    let partial = (0...8).map { Point(1.7+Double($0)*0.08,0.5) }
    expect(SwipeSensitivity.balanced.accepts(partial,duration:0.125,midWord:false),"short W to E")
    expect(!SwipeSensitivity.balanced.accepts(partial,duration:0.125,midWord:true),"preserve typed prefix")
    let aside = (0...8).map { Point(1.5,0.2+Double($0)*0.08) }
    expect(!timed(aside,0),"small sideways drift on W stays a tap")
    let turn = [Point(1.55,0.70),Point(1.47,0.75),Point(1.28,0.86),Point(1.06,1.12),
                Point(0.98,1.21),Point(1.02,1.28),Point(1.25,1.34),Point(1.55,1.36),
                Point(1.77,1.38),Point(1.85,1.38)]
    expect(timed(turn,0),"compressed corner can finish near the starting key")
    let reversal = [9.5,9.47,9.34,9.03,8.75,8.66,8.73,8.96,9.2,9.42,9.49].map { Point($0,0.5) }
    expect(timed(reversal,0),"out and back P O P")
    expect(expanded.swipe(reversal).first == "pop","decode a compact reversal")
    expect(!timed(reversal.map { Point($0.x-5,$0.y) },0),"unrelated rocking stays a tap")
    expect(!timed(reversal,0.16),"late slip does not become a reversal")
    expect(!SwipeSensitivity.balanced.accepts(reversal,duration:0.2,midWord:false,rollover:true),
           "overlap still protects a tap on P")
    let stationary = [Point(1.5,0.5),Point(1.55,0.5),Point(1.62,0.5),Point(2.37,0.5)]
    expect(!timed(stationary,0),"no substantial movement before lift")
    expect(!SwipeSensitivity.balanced.accepts(points,duration:0.2,midWord:false,rollover:true),
           "lingering second thumb is still a tap")
    expect(SwipeSensitivity.balanced.accepts(swipe,duration:0.2,midWord:false,rollover:true,movingFor:0.14),
           "long overlapping swipe")
}
do {
    var h = Preferences()
    expect(h.keyImpact == 0.65,"default impact")
    h.hapticStrength = 150
    expect(h.keyImpact == 1,"cap key strength")
    h.hapticStrength = -5
    expect(h.keyImpact == 0.05,"minimum key strength")
    h.hapticStrength = 35
    h.haptics = false
    expect(h.keyImpact == nil,"mute independent of strength")
    let data = try JSONEncoder().encode(h)
    var restored = try JSONDecoder().decode(Preferences.self,from:data)
    restored.haptics = true
    expect(restored.keyImpact == 0.35,"remember key strength across mute and relaunch")
}
do {
    let keys = TapGrid(width:40,height:54)
    var ticks = SwipeTicks(start:Point(1.5,0.5),key:"w",time:0)
    expect(!ticks.crossed(Point(2.05,0.5),at:0.1,grid:keys),"ignore a tap drifting across an edge")
    expect(ticks.crossed(Point(2.5,0.5),at:0.12,grid:keys),"new letter on a swipe")
    expect(!ticks.crossed(Point(1.65,0.5),at:0.13,grid:keys),"no catch-up vibration")
    expect(!ticks.crossed(Point(2.51,0.5),at:0.18,grid:keys),"one tick per crossing")
    expect(!ticks.crossed(Point(0.5,2.5),at:0.22,grid:keys),"no swipe ticks over controls")
    expect(ticks.crossed(Point(1.5,0.5),at:0.23,grid:keys),"deliberate direction change")
    var prefs = Preferences()
    prefs.hapticStrength = 80
    prefs.trailColor = .hidden
    expect(prefs.swipeImpact == 0.12 && prefs.cursorImpact == 0.4,"gentle swipe and cursor impact with hidden trail")
    let typing = Typing(url:nil,defaults:nil)
    var clicks = 0, impacts:[CGFloat] = [], movements:[Int] = []
    typing.playClick = { clicks += 1 }
    typing.cursorFeedback = { impacts.append($0) }
    typing.context = { "a👨‍👩‍👧‍👦b" }
    typing.afterCursor = { "cd" }
    typing.move = { movements.append($0) }
    typing.apply(prefs)
    typing.moveCursor(-4,trackpad:true)
    expect(impacts == [0.4,0.4,0.4] && movements == [-4],"three characters, one coalesced movement")
    typing.moveCursor(3,trackpad:true)
    typing.moveCursor(0,trackpad:true)
    typing.moveCursor(-1)
    expect(impacts.count == 5 && clicks == 0,"right edge clamps ticks and no duplicate feedback for cursor tools")
    prefs.cursorHaptics = false
    prefs.keyboardSounds = false
    typing.apply(prefs)
    typing.moveCursor(-2,trackpad:true)
    typing.tap("a")
    typing.beginDelete()
    typing.endDelete()
    expect(impacts.count == 5 && clicks == 0 && prefs.swipeImpact != nil,"independent sounds and cursor mute")
    prefs.swipeHaptics = false
    let saved = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(prefs))
    expect(!saved.keyboardSounds && saved.swipeImpact == nil && saved.cursorImpact == nil && saved.keyImpact == 0.8,"persist feedback switches independently")
    prefs.cursorHaptics = true
    prefs.swipeHaptics = true
    prefs.swipeSensitivity = .off
    expect(prefs.swipeImpact == nil && prefs.cursorImpact != nil,"disable swipe ticks with swipe typing")
    prefs.swipeSensitivity = .balanced
    prefs.haptics = false
    expect(prefs.cursorImpact == nil && prefs.swipeImpact == nil,"master haptic mute")
}
let legacy = try JSONDecoder().decode(Preferences.self,from:Data(#"{"words":["Xcode"],"haptics":false,"previews":true,"doubleSpace":true}"#.utf8))
expect(legacy.keyboardSounds && legacy.swipeHaptics && legacy.cursorHaptics && legacy.swipeImpact == nil,"migrate feedback without overriding mute")
expect(legacy.suggestRecentPaste,"default paste shortcut on upgrade")
var pastePreferences = legacy
pastePreferences.suggestRecentPaste = false
let savedPaste = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(pastePreferences))
expect(!savedPaste.suggestRecentPaste,"persist opting out of paste shortcuts")
do {
    let now = Date()
    var window = PasteWindow(change:5,now:now)
    expect(window.available(5,now:now) && window.available(5,now:now.addingTimeInterval(59)),"new copy")
    expect(!window.available(5,now:now.addingTimeInterval(60)) && !window.available(6,now:now),"expired or replaced copy")
    expect(!window.available(5,now:now.addingTimeInterval(-1)),"clock moved back")
    window.dismiss()
    let restored = try JSONDecoder().decode(PasteWindow.self,from:JSONEncoder().encode(window))
    expect(!restored.available(5,now:now),"dismissal survives keyboard restart")
}
expect(legacy.learnFromTyping && legacy.learnSwipes && legacy.preferCommon,"swipe ranking defaults on upgrade")
expect(legacy.tapAreas == TapAreas() && legacy.tapAreas.adaptiveKeys,"older settings get full margin coverage")
expect(legacy.words == ["Xcode"] && !legacy.haptics && legacy.deleteDelay == 575 && legacy.swipeSensitivity == .balanced,"migrate gesture defaults")
var settings = Preferences()
settings.deleteDelay = 0
expect(settings.deleteDelay == 100,"bound minimum repeat delay")
settings.deleteDelay = 900
expect(settings.deleteDelay == 600,"bound maximum repeat delay")
settings.deleteDelay = 150
settings.swipeSensitivity = .low
settings.doubleSpace = false
settings.add("  zyxQuack ")
settings.add("ZyxQuack")
settings.add("wrold")
settings.add("GPT4o")
settings.add("two words")
expect(settings.words.count == 3,"unique valid words")
typing.apply(settings)
expect(typeLine("wrold  ") == "wrold  ","personal word veto and period setting")
_ = typeLine("zyx")
expect(typing.displayedOptions.contains("ZyxQuack"),"custom completion")
typing.choose("ZyxQuack")
expect(text == "ZyxQuack ","preserve saved case")
_ = typeLine("gpt4")
typing.choose("GPT4o")
expect(text == "GPT4o ","replace full alphanumeric token")
_ = typeLine("")
typing.swipe(Layout.path("zyxquack"),fallback:"z")
expect(text == "ZyxQuack ","swipe custom word")
settings.words.removeAll()
typing.apply(settings)
expect(typeLine("wrold ") == "world ","removing restores normal correction")
do {
    // From the first and last letter frames in the iOS 27.3 extension.
    // Check both axes including the region outside the app's safe area.
    func checkGrid(_ width:Double,_ height:Double,_ top:Double,_ side:Double,
                   compact:Bool,division:Bool,x:Double,y:Double) {
        let layout = CalibrationPlacement(safeWidth:width-side,safeHeight:height-top-34,
                                          top:top,leading:0,trailing:side,bottom:34,
                                          compact:compact,hasDivision:division)
        let board = SuggestionBar.keyboardHeight(compact:compact,width:layout.width)
        let row = height-34-layout.bottom-layout.footer-board+(compact ? 44 : 48)
        expect(layout.leading+TapGrid.outerInset == x && row == y,"first key matches live Duo frame")
        expect(layout.width + layout.leading + layout.trailing == width-side &&
               layout.leading == layout.trailing + side,"center Duo keys independently of status rail")
        expect(layout.inlineGlobe && layout.footer == 0,"Duo has a globe in its bottom row")
    }
    checkGrid(466,678,0,84,compact:false,division:false,x:10.5,y:422)
    checkGrid(951,669,0,84,compact:false,division:true,x:78.5,y:429)
    checkGrid(669,951,82,0,compact:false,division:true,x:10.5,y:657)
    checkGrid(678,466,0,84,compact:true,division:false,x:78.5,y:284)
    for (width,bottom,side,compact) in [(375.0,0.0,0.0,false),(402,34,0,false),(440,34,0,false),(750,21,62,true)] {
        let layout = CalibrationPlacement(safeWidth:width,safeHeight:622,top:0,leading:side,trailing:side,
                                          bottom:bottom,compact:compact,hasDivision:false)
        expect(!layout.inlineGlobe && layout.width == width && layout.footer == (bottom == 34 ? 41 : 0),
               "preserve standard phone and home-button keyboard dimensions")
    }
}
var calibration = Calibration()
calibration.accept(Point(9.5,2.5),now:0)
expect(calibration.count == 0 && calibration.retries == 1,"reject stray calibration tap")
for c in Calibration.text {
    let point = Layout.centers[c]!
    calibration.accept(Point(point.x+0.19,point.y),now:Double(calibration.count)*0.12)
}
expect(calibration.finished && calibration.target == nil && Set(Calibration.text).count == 26,"calibrate full keyboard")
expect(calibration.profile.center("q",fast:true)!.x > 0.55,"learn offset")
settings.calibrate(calibration.profile)
settings.tapAreas = TapAreas(leftShare:63,upperShare:45,edgeReach:88,letterShare:72)
settings.add("Aave")
// A controller can outlive edits from the companion app. Check equal-size
// atomic replacements and ensure unavailable files never reuse old imports.
do {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var reader = Preferences.SessionReader()
    var first = Preferences()
    first.imported = [AppleEntry("","Maple")!]
    var second = first
    second.imported = [AppleEntry("","Cedar")!]
    let a = try JSONEncoder().encode(first), b = try JSONEncoder().encode(second)
    precondition(a.count == b.count)
    try a.write(to:url,options:.atomic)
    var copy = reader.load(from:url)
    copy.imported = []
    expect(reader.load(from:url).imported == first.imported,"cached settings stay independent of the caller")
    try b.write(to:url,options:.atomic)
    expect(reader.load(from:url).imported == second.imported,"same-size replacement refreshes imported entries")
    try Data("invalid".utf8).write(to:url,options:.atomic)
    expect(reader.load(from:url).imported.isEmpty,"invalid settings discard old entries")
    try a.write(to:url,options:.atomic)
    expect(reader.load(from:url).imported == first.imported,"restored settings load again")
    try FileManager.default.removeItem(at:url)
    expect(reader.load(from:url).imported.isEmpty,"removed settings discard old entries")
}
let settingsFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try settings.save(to:settingsFile)
let saved = Preferences.load(from:settingsFile)
expect(saved.tapAreas == settings.tapAreas,"tap area settings persist")
expect(saved.swipeSensitivity == .low && saved.deleteDelay == 150,"gesture settings persist")
try FileManager.default.removeItem(at:settingsFile)
expect(saved.calibrationID == settings.calibrationID && saved.words == ["Aave"] && !saved.doubleSpace,"load shared settings")
let seeded = fresh()
seeded.apply(saved)
let touchKey = "ducking.touch.v1"
let profile = try JSONDecoder().decode(TouchProfile.self,from:prefs.data(forKey:touchKey)!)
expect(profile.center("q",fast:true)!.x > 0.55,"apply calibration")
seeded.resetTouchLearning()
seeded.apply(saved)
expect(prefs.data(forKey:touchKey) == nil,"no reapplication after reset")
settings.calibrate(nil)
seeded.apply(settings)
let neutral = try JSONDecoder().decode(TouchProfile.self,from:prefs.data(forKey:touchKey)!)
expect(neutral.center("q",fast:true) == Layout.centers["q"],"clear profile")
expect(SentenceReview.questionPunctuation("Hi how are you",dictionary:[]) == "Hi, how are you?","local question review")
expect(SentenceReview.questionPunctuation("Can you call NASA",dictionary:[]) == "Can you call NASA?","question preserves acronym")
for source in ["Hi, how are you?", "where we went", "Hi there", "We are going home", "Do it now"] {
    expect(SentenceReview.questionPunctuation(source,dictionary:[]) == nil,"no speculative punctuation "+source)
}
expect(SentenceReview.snippet("Done. idk wrold!  ") == "idk wrold!","sentence boundary")
expect(SentenceReview.snippet("mail@host.com") == nil,"exclude addresses")
expect(SentenceReview.checked("idk world",source:"idk wrold",dictionary:[]) == "idk world","small review edit")
expect(SentenceReview.checked("if world",source:"ig world",dictionary:[]) == nil,"no shorthand edit")
expect(SentenceReview.checked("Ask NAZA",source:"Ask NASA",dictionary:[]) == nil,"no acronym edit")
expect(SentenceReview.checked("world",source:"wrold",dictionary:["wrold"]) == nil,"no personal edit")
expect(expanded.continuation(after:"Hi how ") == "are you","finish a greeting after two words")
expect(expanded.continuation(after:"as soon ") == "as possible","short phrase completion")
expect(expanded.continuation(after:"as. soon ") == nil,"completion respects sentence breaks")
expect(expanded.continuation(after:"let me ") == nil,"avoid ambiguous phrase completion")
expect(!expanded.swipe([Point(6.06,1.69),Point(7.85,0.33)]).contains("BOGO"),"no unrelated acronym")
text = "as soon "
typing.endSession()
typing.field = .normal
typing.predictions = true
typing.refresh()
expect(typing.options.first == "as possible","offer phrase without editing")
typing.choose("as possible")
expect(text == "as soon as possible " && typing.undoLast() && text == "as soon ","accept and undo completion")
var extras = Preferences()
expect(legacy.colors == KeyboardColors() && legacy.giphyKey == nil,"old preferences retain default colors and no provider")
var palette = legacy
palette.colors.suggestion = .init(red:204,green:21,blue:55)
palette.colors.keys = .init(red:65,green:22,blue:113)
palette.colors.action = .init(red:255,green:255,blue:51)
let colorCopy = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(palette))
expect(colorCopy.colors == palette.colors && colorCopy.trailColor == legacy.trailColor,"three independent keyboard colors survive save")
expect(colorCopy.colors.action?.darkText == true && colorCopy.colors.keys?.darkText == false,"choose legible label colors")
palette.colors = KeyboardColors()
expect(palette.colors == legacy.colors && palette.words == legacy.words,"reset palette preserves words")
expect(extras.trailWidth == 6 && extras.trailColor == .blue && extras.snippets.isEmpty,"defaults on upgrade")
extras.trailWidth = 40
extras.trailColor = .mint
expect(extras.saveSnippet("Hello 👋") && !extras.saveSnippet(" Hello 👋 "),"save snippet once")
expect(extras.saveSnippet("Bye!",replacing:"Hello 👋"),"edit snippet")
expect(!extras.saveSnippet(String(repeating:"a",count:1025)),"snippet size bound")
let loadedExtras = try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(extras))
expect(loadedExtras.trailColor == .mint && loadedExtras.trailWidth == 10 && loadedExtras.snippets == ["Bye!"],"preferences round trip")
extras.removeSnippet("Bye!")
expect(extras.snippets.isEmpty,"delete snippet")
text = ""
typing.endSession()
typing.field = .normal
typing.insertVerbatim("ig IDK 👋\nhttps://example.org")
expect(text == "ig IDK 👋\nhttps://example.org","paste verbatim")
typing.field = .credential
typing.predictions = false
typing.refresh()
typing.insertVerbatim("SECRET")
expect(!text.contains("SECRET") && typing.options.isEmpty && !typing.canReview,"no custom tools on credentials")
typing.field = .number
typing.insertVerbatim("OTP")
expect(!text.contains("OTP"),"numeric fields decline snippets and paste")
typing.field = .normal
typing.predictions = true
text = ""
typing.endSession()
typing.refresh()
typing.swipe(Layout.path("hi"),fallback:"h")
let beforeConfirm = text
var editsOnConfirm = 0
typing.insert = { text += $0; editsOnConfirm += 1 }
typing.erase = { if !text.isEmpty { text.removeLast() }; editsOnConfirm += 1 }
typing.choose(typing.options.first ?? "")
expect(editsOnConfirm == 0 && text == beforeConfirm,"confirming winner leaves host text alone")
text = "Hi how are you"
typing.refresh()
typing.proofread(useSystemModel:false)
text = "Another field"
typing.acceptReview()
expect(text == "Another field" && typing.review == nil,"do not apply stale review")
prefs.removePersistentDomain(forName:suite)
print("P0–P2 checks, including",Predictor.shorthand.count,"texting terms. Failures:",failed)
exit(failed == 0 ? 0 : 1)
