import XCTest
#if canImport(AppIntentsTesting) && targetEnvironment(simulator)
import AppIntentsTesting
#endif

// Use a disposable simulator with Ducking already enabled and selected.
// The coordinates are measured on a 440 × 956 point portrait iPhone.
final class KeyboardUITests: XCTestCase {
    private func captureScreen(_ name:String) {
        let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    // Run only on the disposable English fixture with the iOS "omw"
    // shortcut. This exercises the actual UIKit lexicon without injection.
    func testSystemShortcut() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        let field = app.textFields["sample"]
        tap(373,684)
        tap(351,797)
        tap(67,684)
        XCTAssertEqual((field.value as? String)?.lowercased(),"omw")
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "System expansion"
        shot.lifetime = .keepAlways
        add(shot)
        tap(240,634)
        XCTAssertEqual(field.value as? String,"On my way! ")
        tap(23,634)
        XCTAssertEqual(field.value as? String,"Omw")
        tap(222,852)
        XCTAssertEqual(field.value as? String,"Omw ")
    }

    func testNewVerb() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        let field = app.textFields["sample"]
        for (x,y) in [(67.0,684.0),(111,684),(394,740),(394,740),(222,852),
                      (133,740),(111,684),(176,797),(328,684),(133,740),(111,684),(222,852)] {
            tap(x,y)
        }
        XCTAssertEqual((field.value as? String)?.lowercased(),"well decide ")
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "New verb offer"
        shot.lifetime = .keepAlways
        add(shot)
        // The best phrase occupies the middle slot.
        tap(198,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"we'll decide ")
    }

    func testContraction() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        let field = app.textFields["sample"]
        let keys = [(67.0,684.0),(111,684),(155,684),(111,684),(222,852),
                    (155,684),(111,684),(46,740),(133,740),(242,684),(222,852)]
        for (x,y) in keys { tap(x,y) }
        XCTAssertEqual((field.value as? String)?.lowercased(),"were ready ")
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Contraction offer"
        shot.lifetime = .keepAlways
        add(shot)
        tap(198,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"we're ready ")
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"were ready ")
    }

    private func typingFixture(_ scenario:String? = nil, measure:Bool = false) throws -> (XCUIApplication, (String) -> Void, (Double, Double) -> Void) {
        let app = XCUIApplication()
        if let scenario { app.launchArguments = ["--field="+scenario] }
        if measure { app.launchArguments.append("--measure-switching") }
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        XCTAssertFalse(app.keys["shift"].exists, "Select Ducking on a fresh fixture")
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        func enter(_ keys:String) {
            for c in keys {
                if c == " " { tap(222,852); continue }
                for (row,letters) in ["qwertyuiop","asdfghjkl","zxcvbnm"].enumerated() {
                    if let col = Array(letters).firstIndex(of:c) {
                        // The 440 pt fixture has a 3.5 pt inset at each
                        // edge. Full-width steps drift toward the edges,
                        // especially on O and P, changing touch evidence.
                        let pitch = (440.0 - 2 * 3.5) / 10
                        let offset = Double(col) - Double(letters.count - 1) / 2
                        tap(220 + pitch * offset,[684,740,797][row])
                    }
                }
            }
        }
        return (app,enter,tap)
    }

    // A repeatable screen recording for the outer columns, a middle key,
    // re-pressing a key and sliding from a held key into the accent strip.
    func testKeyPreviews() throws {
        let (app,_,_) = try typingFixture()
        let field = app.textFields["sample"]
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
        }
        for (x,y) in [(24.0,684.0),(416,684),(220,740),(220,740),(263,797)] {
            point(x,y).press(forDuration:0.20)
        }
        XCTAssertEqual((field.value as? String)?.lowercased(),"qpggb")
        app.buttons["Clear"].tap()
        point(111,684).press(forDuration:0.56,thenDragTo:point(155,684),
                             withVelocity:XCUIGestureVelocity(rawValue:330),thenHoldForDuration:0.15)
        XCTAssertEqual((field.value as? String)?.lowercased(),"é")
        point(416,684).tap()
        XCTAssertEqual((field.value as? String)?.lowercased(),"ép")
    }

    func testAdaptiveBoundary() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        // 328.25 pt is the center of the N/M gap. Stay just on M's side.
        enter("good mor")
        tap(330.5,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"good morm")
        app.buttons["Clear"].tap()
        for _ in 0..<4 {
            enter("good morning ")
            XCTAssertEqual((field.value as? String)?.lowercased(),"good morning ")
            app.buttons["Clear"].tap()
        }
        enter("good mor")
        tap(330.5,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"good morn")
        app.buttons["Clear"].tap()
        enter("good mor")
        tap(350,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"good morm")
    }

    func testCompletionBesideContraction() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("theres")
        tap(308,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"theresa ")
    }

    func testPhraseAppend() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hello")
        let phrase = app.buttons["Hello, how are you?"]
        guard phrase.waitForExistence(timeout:4) else {
            captureScreen("MissingPhrase")
            return XCTFail("Missing greeting")
        }
        XCTAssertTrue(phrase.isSelected)
        XCTAssertFalse(app.buttons["Hullo"].exists)
        XCTAssertFalse(app.buttons["Hella"].exists)
        captureScreen("Greeting")
        let wave = app.buttons.matching(NSPredicate(format:"label CONTAINS '👋'")).firstMatch
        XCTAssertTrue(wave.exists)
        if wave.exists {
            XCTAssertGreaterThanOrEqual(wave.frame.width,56)
            XCTAssertEqual(wave.frame.minX,phrase.frame.maxX,accuracy:1)
        }
        phrase.tap()
        expectText(field,"Hello, how are you? ")
        captureScreen("Completed")
        tap(408,797)
        expectText(field,"Hello")
        tap(220,852)
        expectText(field,"Hello ")
        app.buttons["Clear"].tap()
        enter("happy")
        let birthday = app.buttons["Happy birthday"]
        XCTAssertTrue(birthday.waitForExistence(timeout:4))
        captureScreen("Birthday")
        tap(220,852)
        expectText(field,"Happy ")
        app.buttons["Clear"].tap()
        enter("let me")
        let know = app.buttons["Let me know"]
        XCTAssertTrue(know.waitForExistence(timeout:4))
        captureScreen("TwoWords")
        know.tap()
        expectText(field,"Let me know ")
        app.buttons["Clear"].tap()
        enter("hello")
        wave.tap()
        expectText(field,"👋")
    }

    func testSuggestionTransitions() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("reciever")
        tap(198,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"receiver ")
        app.buttons["Clear"].tap()
        enter("enviornment")
        tap(198,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"environment ")
    }

    // Run on a fresh fixture. Undo below teaches a persistent rejection.
    func testSuggestedContraction() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("im")
        let contraction = app.buttons.matching(NSPredicate(format:"label IN %@",["I'm","I’m"])).firstMatch
        captureScreen("Contraction")
        guard contraction.waitForExistence(timeout:3) else {
            return XCTFail("Expected I'm on a fresh keyboard without an earlier Undo")
        }
        XCTAssertTrue(contraction.isSelected)
        tap(198,634)
        let accepted = (field.value as? String)?.replacingOccurrences(of:"’",with:"'")
        XCTAssertEqual(accepted,"I'm ")
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"im")
        enter(" ill were ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"im ill were ")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        enter("im")
        captureScreen("AfterUndo")
        XCTAssertFalse(contraction.exists)
        tap(220,852)
        expectText(field,"im ",ignoreCase:true)
    }

    func testTwoKeyChoice() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("depends in")
        tap(310,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"depends on ")
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"depends in")
        enter(" ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"depends in ")
    }

    func testShortContext() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("if theu ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"if they ")
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"if theu")
        enter(" ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"if theu ")
    }

    // The extension and this host run in separate processes. A tap can
    // return before the host publishes its new accessibility value.
    private func expectText(_ field:XCUIElement, _ expected:String, ignoreCase:Bool = false,
                            file:StaticString = #filePath, line:UInt = #line) {
        let predicate = NSPredicate(format:ignoreCase ? "value ==[c] %@" : "value == %@",expected)
        let update = XCTNSPredicateExpectation(predicate:predicate,object:field)
        let result = XCTWaiter.wait(for:[update],timeout:5)
        XCTAssertEqual(result,.completed,"Expected \(expected.debugDescription), got \(String(describing:field.value))",
                       file:file,line:line)
    }

    func testExtendedSpelling() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("the asturian ")
        expectText(field,"the asturian ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("the asturian")
        tap(220,634)
        expectText(field,"the austrian ",ignoreCase:true)
        tap(408,797)
        expectText(field,"the asturian",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("have recieved ")
        expectText(field,"have received ",ignoreCase:true)
    }

    func testExtendedPractice() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        for _ in 0..<2 {
            enter("the exercices")
            tap(220,634)
            expectText(field,"the exercise ",ignoreCase:true)
            app.buttons["Clear"].tap()
        }
        enter("the exercices ")
        expectText(field,"the exercise ",ignoreCase:true)
        tap(408,797)
        expectText(field,"the exercices",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("the exercices ")
        expectText(field,"the exercices ",ignoreCase:true)
    }

    func testValidNeighbor() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        func typeNearF() {
            enter("a ")
            // G is centered at 220, F at 176.7. Stay on the G side.
            tap(200,740)
            enter("earless")
        }
        typeNearF()
        expectText(field,"a gearless",ignoreCase:true)
        enter(" ")
        expectText(field,"a gearless ",ignoreCase:true)
        app.buttons["Clear"].tap()
        typeNearF()
        tap(220,634)
        expectText(field,"a fearless ",ignoreCase:true)
        tap(408,797)
        expectText(field,"a gearless",ignoreCase:true)
        enter(" ")
        expectText(field,"a gearless ",ignoreCase:true)
    }

    func testAdaptiveDuplicate() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("for conne")
        tap(199,797) // Just inside V, where an expected C can take the tap.
        enter("cting")
        expectText(field,"for conneccting",ignoreCase:true)
        enter(" ")
        expectText(field,"for connecting ",ignoreCase:true)
        tap(408,797)
        expectText(field,"for conneccting",ignoreCase:true)
        enter(" ")
        expectText(field,"for conneccting ",ignoreCase:true)
    }

    func testExtraContacts() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("on bussiness")
        expectText(field,"on bussiness",ignoreCase:true)
        enter(" ")
        expectText(field,"on business ",ignoreCase:true)
        tap(408,797)
        expectText(field,"on bussiness",ignoreCase:true)
        enter(" ")
        expectText(field,"on bussiness ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("is probalbly ")
        expectText(field,"is probably ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("on beeware ")
        expectText(field,"on beeware ",ignoreCase:true)
    }

    func testFieldCapitalization() throws {
        for (kind,expected) in [("lower","ada lee"), ("words","Ada Lee"), ("upper","ADA LEE"),
                                ("search","Ada lee"), ("name","Teh Lee ")] {
            let (app,enter,_) = try typingFixture(kind)
            enter(expected.lowercased())
            expectText(app.textFields["sample"],expected)
            app.terminate()
        }
    }

    #if canImport(AppIntentsTesting) && targetEnvironment(simulator)
    @MainActor func testPunctuationCodeOffer() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("punctuationcode")
        let field = app.textFields["sample"]
        let offer = app.buttons["Insert code ending in 36"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"004 136").run()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("No code on 123 layout") }
        captureScreen("PunctuationOffer")
        let codeHelp = app.buttons["Verification code help"]
        XCTAssertEqual(codeHelp.frame.height,44,accuracy:0.5)
        XCTAssertFalse(codeHelp.frame.intersects(offer.frame))
        XCTAssertTrue(codeHelp.isHittable)
        XCTAssertEqual(field.value as? String,"Write here")
        offer.tap()
        expectText(field,"004136")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        app.buttons["Clear"].tap()
        XCTAssertFalse(offer.exists)
        tap(25,684)
        expectText(field,"1")
    }

    @MainActor func testMixedCodeOnABC() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (host,_,tap) = try typingFixture("punctuationcode")
        let field = host.textFields["sample"]
        let bundle = "com.yajasmalhotra.ducking"
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        let guide = XCUIApplication(bundleIdentifier:bundle)
        let offer = host.buttons["Insert code ending in A7"]
        let reveal = host.buttons["Show code on ABC"]
        let help = host.buttons["Verification code help"]
        tap(25,684)
        expectText(field,"1")
        // Bring a different app forward while the code field is occupied.
        // Offer a replacement there, just as a user could from Shortcuts.
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        guard guide.navigationBars["AutoFill"].waitForExistence(timeout:6) else {
            return XCTFail("Could not leave the form")
        }
        try await actions["OfferCodeIntent"].makeIntent(code:"001921").run()
        XCTAssertTrue(guide.buttons["Discard code ending in 21"].waitForExistence(timeout:5))
        try await actions["OfferCodeIntent"].makeIntent(code:"00m4A7").run()
        XCTAssertTrue(guide.buttons["Discard code ending in A7"].waitForExistence(timeout:5))
        XCTAssertFalse(guide.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Show code on ABC'")).firstMatch.exists)
        captureScreen("MixedGuide")
        host.activate()
        if !help.waitForExistence(timeout:3) { field.tap() }
        guard help.waitForExistence(timeout:5) else { return XCTFail("Keyboard did not return") }
        expectText(field,"1")
        XCTAssertFalse(offer.exists)
        XCTAssertFalse(reveal.exists)
        XCTAssertFalse(host.buttons["Insert code ending in 21"].exists)
        captureScreen("Partial")
        host.buttons["Clear"].tap()
        XCTAssertEqual(field.value as? String,"Write here")
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Missing mixed code on 123") }
        XCTAssertTrue(help.isHittable)
        XCTAssertFalse(help.frame.intersects(offer.frame))
        XCTAssertGreaterThanOrEqual(offer.frame.height,44)
        XCTAssertFalse(reveal.exists)
        captureScreen("MixedOn123")
        offer.tap()
        expectText(field,"00m4A7")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        host.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:1))
        // Choosing another page must never consume or reissue a code.
        try await actions["OfferCodeIntent"].makeIntent(code:"00k9A7").run()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Missing second mixed code") }
        tap(26,852) // ABC
        guard offer.waitForExistence(timeout:4) else {
            captureScreen("MissingMixed")
            return XCTFail("Mixed code unavailable on ABC")
        }
        tap(26,852) // 123 again
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        tap(30,797) // #+=
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Mixed code unavailable on #+=") }
        XCTAssertFalse(reveal.exists)
        captureScreen("MixedOnSymbols")
        XCTAssertFalse(host.buttons["Keyboard tools"].exists)
        XCTAssertEqual(field.value as? String,"Write here")
        offer.tap()
        expectText(field,"00k9A7")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        host.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:1))
        XCTAssertFalse(reveal.exists)
    }

    @MainActor func testMixedCodeDeadline() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (host,_,tap) = try typingFixture("punctuationcode")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let offer = host.buttons["Insert code ending in 78"]
        try await actions["OfferCodeIntent"].makeIntent(code:"00bA78").run()
        let clock = ContinuousClock()
        let start = clock.now
        guard offer.waitForExistence(timeout:5) else { return XCTFail("Missing mixed code on 123") }
        // Change pages late enough that a fresh timer would be unmistakable.
        try await clock.sleep(until:start.advanced(by:.seconds(45)),tolerance:.zero)
        captureScreen("BeforeABC")
        tap(26,852) // ABC
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Offer expired early") }
        captureScreen("AfterABC")
        XCTAssertTrue(offer.waitForNonExistence(timeout:18))
        XCTAssertLessThan(clock.now,start.advanced(by:.seconds(66)))
        XCTAssertTrue(host.buttons["Verification code help"].isHittable)
        tap(26,852)
        XCTAssertFalse(offer.waitForExistence(timeout:2))
        XCTAssertEqual(host.textFields["sample"].value as? String,"Write here")
    }

    @MainActor func testMixedCodeFields() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let app = XCUIApplication()
        app.launchArguments = ["--field=webcode"]
        app.launch()
        let fields = app.webViews.textFields
        let text = fields["Text code"].firstMatch
        let numeric = fields["Numeric code"].firstMatch
        let firstBox = fields["Digit 1"].firstMatch
        let offer = app.buttons["Insert code ending in Q7"]
        let codeHelp = app.buttons["Verification code help"]
        guard text.waitForExistence(timeout:6) else { return XCTFail("No web input") }
        text.tap()
        XCTAssertTrue(codeHelp.waitForExistence(timeout:5))
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"0b4AQ7").run()
        XCTAssertTrue(offer.waitForExistence(timeout:5))
        captureScreen("MixedOffer")
        for input in [numeric,firstBox] {
            input.tap()
            XCTAssertTrue(offer.waitForNonExistence(timeout:4))
            XCTAssertTrue(codeHelp.waitForExistence(timeout:4))
            XCTAssertFalse(app.buttons["Show code on ABC"].exists)
            XCTAssertFalse(app.buttons["Discard code"].exists)
            text.tap()
            XCTAssertTrue(offer.waitForExistence(timeout:5))
        }
        // The replacement looks identical when masked. The case and
        // leading zero must survive the page's uppercase keyboard trait.
        try await actions["OfferCodeIntent"].makeIntent(code:"01xVr9Q7").run()
        try await Task.sleep(for:.milliseconds(500))
        offer.tap()
        expectText(text,"01xVr9Q7")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        XCTAssertFalse(app.buttons["Keyboard tools"].exists)
        captureScreen("MixedFilled")
        numeric.tap()
        XCTAssertFalse(offer.exists)
        XCTAssertEqual(numeric.value as? String,"Numeric code")
    }

    @MainActor func testReplacingPressedOffer() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,_) = try typingFixture("code")
        let sample = app.textFields["sample"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"001931").run()
        let old = app.buttons["Insert code ending in 31"]
        guard old.waitForExistence(timeout:5) else { return XCTFail("No initial offer") }
        let latest = app.buttons["Insert code ending in 62"]
        let change = Task.detached {
            try await Task.sleep(for:.milliseconds(700))
            let intents = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
            try await intents["OfferCodeIntent"].makeIntent(code:"006962").run()
            return ContinuousClock.now
        }
        old.press(forDuration:2.5)
        let released = ContinuousClock.now
        let replaced = try await change.value
        XCTAssertLessThan(replaced,released,"Replacement must finish before the press ends")
        guard latest.waitForExistence(timeout:4) else { return XCTFail("New code consumed by a stale press") }
        XCTAssertEqual(sample.value as? String,"Write here")
        XCTAssertFalse(old.exists)
        latest.tap()
        expectText(sample,"006962")
    }

    @MainActor func testConcurrentCodeOffers() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,_) = try typingFixture("code")
        let sample = app.textFields["sample"]
        let anyOffer = app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Insert code ending in'")).firstMatch
        let inputs = ["003451","006942","017138","081371"]
        for _ in 0..<3 {
            try await withThrowingTaskGroup(of:Void.self) { group in
                for value in inputs {
                    group.addTask {
                        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
                        try await actions["OfferCodeIntent"].makeIntent(code:value).run()
                    }
                }
                try await group.waitForAll()
            }
            guard anyOffer.waitForExistence(timeout:5) else { return XCTFail("No surviving offer") }
            let ending = String(anyOffer.label.suffix(2))
            anyOffer.tap()
            guard let expected = inputs.first(where:{ $0.hasSuffix(ending) }) else { return XCTFail("Unexpected code") }
            expectText(sample,expected)
            app.buttons["Clear"].tap()
            XCTAssertTrue(app.buttons["Verification code help"].waitForExistence(timeout:5))
            guard !anyOffer.waitForExistence(timeout:1.5) else { return XCTFail("A superseded offer reappeared") }
        }
    }

    @MainActor func testWebMarkedCodeBoxes() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let app = XCUIApplication()
        app.launchArguments = ["--field=webBoxes"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let fields = app.webViews.textFields
        let first = fields["Digit 1"].firstMatch
        guard first.waitForExistence(timeout:6) else { return XCTFail("No web input") }
        first.tap()
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"005843").run()
        let offer = app.buttons["Insert code ending in 43"]
        guard offer.waitForExistence(timeout:5) else { return XCTFail("No first box offer") }
        for (index,x) in [74.0,220].enumerated() {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:684.0/956)).tap()
            expectText(fields["Digit \(index+1)"].firstMatch,String(index+1))
            captureScreen("WebBox\(index+2)")
            XCTAssertFalse(offer.exists)
            XCTAssertTrue(app.buttons["Verification code help"].isHittable)
        }
        fields["Note"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Keyboard tools"].waitForExistence(timeout:4))
        let numeric = fields["Numeric code"].firstMatch
        numeric.tap()
        guard offer.waitForExistence(timeout:5) else { return XCTFail("Offer missing in new form") }
        offer.tap()
        expectText(numeric,"005843")
    }

    @MainActor func testWebCode() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let app = XCUIApplication()
        app.launchArguments = ["--field=webcode"]
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let fields = app.webViews.textFields
        let note = fields["Note"].firstMatch
        let quantity = fields["Quantity"].firstMatch
        let numeric = fields["Numeric code"].firstMatch
        let text = fields["Text code"].firstMatch
        let offer = app.buttons["Insert code ending in 42"]
        let codeHelp = app.buttons["Verification code help"]
        guard note.waitForExistence(timeout:6) else { return XCTFail("No web input") }
        note.tap()
        XCTAssertTrue(app.buttons["Keyboard tools"].waitForExistence(timeout:5))
        try await actions["OfferCodeIntent"].makeIntent(code:"003 842").run()
        XCTAssertFalse(offer.exists)
        numeric.tap()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Missing numeric offer") }
        XCTAssertTrue(codeHelp.isHittable)
        captureScreen("WebNumeric")
        quantity.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        XCTAssertFalse(codeHelp.exists)
        captureScreen("WebQuantity")
        numeric.tap()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        offer.tap()
        expectText(numeric,"003842")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        text.tap()
        XCTAssertFalse(offer.exists)
        try await actions["OfferCodeIntent"].makeIntent(code:"001942").run()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        captureScreen("WebText")
        offer.tap()
        expectText(text,"001942")
        try await actions["OfferCodeIntent"].makeIntent(code:"004742").run()
        XCTAssertFalse(offer.exists)
        fields["Digit 1"].firstMatch.tap()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        offer.tap()
        for (i,digit) in "004742".enumerated() {
            expectText(fields["Digit \(i+1)"].firstMatch,String(digit))
        }
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        XCTAssertFalse(codeHelp.exists)
        captureScreen("WebFilled")
        note.tap()
        XCTAssertTrue(app.buttons["Keyboard tools"].waitForExistence(timeout:5))
        XCTAssertFalse(offer.exists)
    }

    @MainActor func testCheckoutFields() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,enter,tap) = try typingFixture("checkout")
        let switcher = app.buttons["Switch for AutoFill"]
        let tools = app.buttons["Keyboard tools"]
        let offer = app.buttons["Insert code ending in 62"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"005162").run()
        func checkField(_ name:String) {
            if name != "phone" { app.textFields[name].tap() }
            // iOS 27 can reserve the card number for its own keypad.
            let native = name == "number" && app.keys["1"].waitForExistence(timeout:2)
            let ready = native || switcher.waitForExistence(timeout:3)
            captureScreen("Checkout" + name.capitalized)
            XCTAssertTrue(ready,name)
            XCTAssertFalse(tools.exists,name)
            XCTAssertFalse(offer.exists,name)
            XCTAssertFalse(app.buttons["Paste verification code"].exists,name)
        }
        checkField("phone")
        tap(25,684); tap(68,684); tap(222,852); tap(111,684)
        expectText(app.textFields["phone"],"12 3")
        checkField("holder")
        enter("teh lee")
        expectText(app.textFields["holder"],"Teh Lee")
        checkField("number")
        tap(74,684); tap(220,684)
        expectText(app.textFields["number"],"12")
        checkField("expiration")
        tap(25,684); tap(68,684); tap(68,740); tap(111,684)
        expectText(app.textFields["expiration"],"12/3")
        checkField("security")
        tap(364,684)
        expectText(app.textFields["security"],"3")
        app.textFields["notes"].tap()
        XCTAssertTrue(tools.waitForExistence(timeout:4))
        XCTAssertFalse(switcher.exists)
        enter("teh ")
        expectText(app.textFields["notes"],"The ")
        XCTAssertFalse(offer.exists)
        app.textFields["verification"].tap()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Offer lost during checkout") }
        offer.tap()
        expectText(app.textFields["verification"],"005162")
        XCTAssertFalse(offer.exists)
    }

    @MainActor func testSignInForm() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        try await exerciseSignIn(hasPassword:true)
    }
    @MainActor func testAccountForm() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        try await exerciseSignIn(hasPassword:false)
    }
    @available(iOS 27.0, *)
    @MainActor private func exerciseSignIn(hasPassword:Bool) async throws {
        let (app,enter,tap) = try typingFixture(hasPassword ? "signin" : "account")
        let account = app.textFields["account"]
        let member = app.textFields["member"]
        let code = app.textFields["verification"]
        let note = app.textFields["note"]
        let switchKey = app.buttons["Switch for AutoFill"]
        let offer = app.buttons["Insert code ending in 92"]
        func capture(_ name:String) {
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = (hasPassword ? "Mixed" : "Account") + name
            shot.lifetime = .keepAlways
            add(shot)
        }
        capture("Username")
        // iOS may reserve usernames for its own keyboard, especially
        // when the form also contains a secure field.
        if !app.keys["@"].exists { XCTAssertTrue(switchKey.waitForExistence(timeout:5)) }
        XCTAssertFalse(app.buttons["Keyboard tools"].exists)
        enter("teh")
        tap(262,852) // @ on an email keyboard
        enter("ig")
        tap(305,852) // .
        enter("io")
        capture("Address")
        expectText(account,"teh@ig.io")
        tap(385,852) // Next
        if hasPassword {
            XCTAssertTrue(app.keys.firstMatch.waitForExistence(timeout:6))
            XCTAssertFalse(switchKey.exists)
            capture("Secure")
            member.tap()
        }
        let native = app.keys["1"].waitForExistence(timeout:2)
        if !native { XCTAssertTrue(app.buttons["1"].firstMatch.waitForExistence(timeout:5)) }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"005992").run()
        capture("Member")
        if !native { XCTAssertTrue(switchKey.exists) }
        XCTAssertFalse(offer.exists)
        tap(74,684)
        expectText(member,"1")
        if native { code.tap() } else { tap(408,634) }
        // Some versions keep the system keyboard for the transition from
        // a username to a code field. Verify both paths through actual input.
        let systemPad = app.keys["1"].waitForExistence(timeout:2)
        capture("Code")
        XCTAssertEqual(code.value as? String,"Verification code")
        if systemPad {
            XCTAssertFalse(offer.exists)
            for key in "005992" { app.keys[String(key)].tap() }
        } else {
            guard offer.waitForExistence(timeout:5) else { return XCTFail("Missing Ducking code offer") }
            offer.tap()
            XCTAssertFalse(offer.exists)
        }
        expectText(code,"005992")
        if systemPad { note.tap() } else { tap(408,634) }
        XCTAssertFalse(offer.exists)
        XCTAssertTrue(app.buttons["Keyboard tools"].firstMatch.waitForExistence(timeout:5))
        XCTAssertFalse(switchKey.exists)
        enter("teh ")
        expectText(note,"The ")
        capture("Recovered")
        XCTAssertEqual(member.value as? String,"1")
        XCTAssertEqual(account.value as? String,"teh@ig.io")
    }

    @MainActor func testPracticeAutoFill() throws {
        let app = try launchPractice()
        let link = app.buttons["ducking.practiceAutoFill"].firstMatch
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        guard ready.waitForExistence(timeout:10) else { return XCTFail("Select Ducking") }
        XCTAssertFalse(link.exists)
        for c in "hello" { tapCalibrationKey(c,in:app) }
        guard link.waitForExistence(timeout:5) else { return XCTFail("No link on success") }
        XCTAssertTrue(link.isHittable)
        XCTAssertGreaterThanOrEqual(link.frame.height,43.99)
        captureScreen("FirstWord")
        link.tap()
        let guide = app.navigationBars["AutoFill"]
        XCTAssertTrue(guide.waitForExistence(timeout:5))
        captureScreen("FromPractice")
        guide.buttons["Done"].tap()
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hello")
        XCTAssertTrue(link.waitForExistence(timeout:5))
        tapCalibrationKey("s",in:app)
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hellos")
        XCTAssertTrue(link.waitForNonExistence(timeout:3))
    }

    @MainActor func testOfferGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OfferCodeIntent"].makeIntent(code:"005 771").run()
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        let old = app.buttons["Discard code ending in 71"]
        let latest = app.buttons["Discard code ending in 83"]
        guard old.waitForExistence(timeout:6) else { return XCTFail("Missing offer") }
        XCTAssertTrue(old.isHittable)
        captureScreen("OfferGuide")
        let title = app.descendants(matching:.any)["ducking.activeCode"].firstMatch
        let timer = app.descendants(matching:.any)["ducking.codeTime"].firstMatch
        XCTAssertTrue(title.exists)
        XCTAssertTrue(timer.exists)
        if title.exists && timer.exists {
            XCTAssertEqual(title.label,"Code ending in 71")
            XCTAssertGreaterThan(title.frame.width,title.frame.height)
            XCTAssertGreaterThan(timer.frame.width,timer.frame.height)
            XCTAssertFalse(title.frame.intersects(timer.frame))
        }
        try await actions["OfferCodeIntent"].makeIntent(code:"008983").run()
        XCTAssertTrue(latest.waitForExistence(timeout:5))
        XCTAssertFalse(old.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS '008983'")).firstMatch.exists)
        captureScreen("Replaced")
        latest.tap()
        XCTAssertTrue(latest.waitForNonExistence(timeout:3))
        XCTAssertFalse(old.exists)
        try reveal(app.buttons["ducking.providers"],in:app)
        app.navigationBars["AutoFill"].buttons["Done"].tap()
    }

    @MainActor func testOfferGuideExpiry() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:6))
        let discard = app.buttons["Discard code ending in 32"]
        try await actions["OfferCodeIntent"].makeIntent(code:"005032").run()
        guard discard.waitForExistence(timeout:5) else { return XCTFail("No live offer") }
        try await Task.sleep(for:.seconds(45))
        app.navigationBars["AutoFill"].buttons["Done"].tap()
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        XCTAssertTrue(discard.waitForExistence(timeout:5))
        captureScreen("Reopened")
        XCTAssertTrue(discard.waitForNonExistence(timeout:18))
        captureScreen("GuideExpired")
        try reveal(app.buttons["ducking.providers"],in:app)
    }

    // Run on the default install with Full Access off. The background
    // action must not bring Ducking forward or consult a pending offer.
    @MainActor func testInPlaceCodeHelp() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (host,_,_) = try typingFixture("textcode")
        let field = host.textFields["sample"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let codeHelp = host.buttons["Verification code help"]
        XCTAssertTrue(codeHelp.waitForExistence(timeout:5))
        XCTAssertFalse(host.buttons["Paste verification code"].exists,"Disable Full Access on the test copy")
        func help() async throws -> String {
            let result = try await actions["ExplainDuckingCodes"].makeIntent().run()
            let value:String = try result.value
            XCTAssertEqual(host.state,.runningForeground)
            XCTAssertTrue(codeHelp.exists)
            XCTAssertEqual(field.value as? String,"Write here")
            return value
        }
        let directions = try await help()
        XCTAssertTrue(directions.contains("Messages") && directions.contains("Mail"))
        try await actions["OfferCodeIntent"].makeIntent(code:"009341").run()
        let offer = host.buttons["Insert code ending in 41"]
        guard offer.waitForExistence(timeout:5) else { return XCTFail("Missing pending offer") }
        let withOffer = try await help()
        XCTAssertEqual(withOffer,directions)
        XCTAssertFalse(withOffer.contains(where: \.isNumber))
        let result = try await actions["ExplainDuckingCodeSetup"].makeIntent().run()
        let setup:String = try result.value
        XCTAssertTrue(setup.contains("Notification") && setup.contains("Body"))
        XCTAssertTrue(setup.contains("Message contains code") && setup.contains("Select Variable"))
        XCTAssertFalse(setup.contains(where:\.isNumber))
        XCTAssertEqual(host.state,.runningForeground)
        XCTAssertEqual(field.value as? String,"Write here")
        XCTAssertTrue(offer.isHittable)
        captureScreen("HelpReturned")
        offer.tap()
        expectText(field,"009341")
        XCTAssertFalse(offer.exists)
    }

    @MainActor func testSiriExamples() throws { try checkSiriExamples(large:false) }
    @MainActor func testSiriExamplesLarge() throws { try checkSiriExamples(large:true) }

    @MainActor private func checkSiriExamples(large:Bool) throws {
        let app = try launchPractice(largeGuide:large)
        let tip = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        guard tip.waitForExistence(timeout:10) else { return XCTFail("Select Ducking") }
        for c in "hello" { tapCalibrationKey(c,in:app) }
        let guide = app.buttons["ducking.practiceAutoFill"].firstMatch
        guard guide.waitForExistence(timeout:5) else { return XCTFail("Missing AutoFill guide") }
        guide.tap()
        let section = app.buttons["Siri & Shortcuts"].firstMatch
        try reveal(section,in:app)
        if large { XCTAssertGreaterThan(section.frame.height,65) }
        section.tap()
        let examples = [("how do I fill a code with Ducking","sign-in screen"),
                        ("show Ducking AutoFill help","Open this guide"),
                        ("explain code setup in Ducking","stay in Shortcuts")]
        for (i,(phrase,hint)) in examples.enumerated() {
            let example = app.descendants(matching:.any).matching(
                NSPredicate(format:"label CONTAINS[c] %@",phrase)).firstMatch
            // A clipped row can already be hittable. Scroll until its
            // full explanation clears the home indicator and navigation bar.
            let bar = app.navigationBars["AutoFill"]
            for _ in 0..<6 {
                if example.exists && example.frame.maxY <= app.frame.maxY-34 { break }
                let start = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.78))
                let end = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.56))
                start.press(forDuration:0.08,thenDragTo:end,withVelocity:.slow,thenHoldForDuration:0.2)
            }
            guard example.exists else { return XCTFail("Missing example") }
            XCTAssertTrue(example.label.contains(hint))
            XCTAssertGreaterThanOrEqual(example.frame.minY,bar.frame.maxY)
            XCTAssertLessThanOrEqual(example.frame.maxY,app.frame.maxY-34)
            XCTAssertTrue(app.frame.contains(example.frame))
            captureScreen("SiriExample"+String(i))
        }
        app.navigationBars["AutoFill"].buttons["Done"].tap()
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        XCTAssertEqual((field.value as? String)?.lowercased(),"hello")
        XCTAssertTrue(guide.waitForExistence(timeout:5))
    }

    @MainActor func testShortcutGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:6))
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Guide"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Done"].tap()
    }

    #if targetEnvironment(simulator)
    @MainActor private func openCodeAction(_ app:XCUIApplication, message:Bool = false,selection:Bool = false,field:String = "code",fixture:String? = nil,focusedOffer:String? = nil) throws {
        app.launchArguments = ["--field="+field,"--share-sample"] + (selection ? ["--select-digits"] : [])
        if let fixture { app.launchArguments.append("--share-"+fixture) }
        app.launch()
        if let focusedOffer {
            app.textFields["sample"].tap()
            guard app.buttons["Insert code ending in "+focusedOffer].waitForExistence(timeout:6) else {
                return XCTFail("Missing previous offer on focused keyboard")
            }
        }
        if selection {
            let source = app.textViews["sampleMessage"]
            source.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.40)).doubleTap()
            let share = app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH 'Share'")).firstMatch
            for page in 0..<3 {
                if share.waitForExistence(timeout:1) && share.isHittable { break }
                captureScreen("Selection"+String(page))
                let next = app.buttons["Next Page"]
                if next.exists { next.tap() } else { break }
            }
            guard share.waitForExistence(timeout:3) else {
                captureScreen("NoMenu")
                throw NSError(domain:"Share menu missing",code:1)
            }
            captureScreen("ShareText")
            share.tap()
        } else {
            app.buttons[message ? "shareMessage" : "shareSample"].tap()
        }
        let action = app.descendants(matching:.any)["Offer Code in Ducking"].firstMatch
        if !action.waitForExistence(timeout:3) || !action.isHittable { app.swipeUp() }
        captureScreen("Actions")
        guard action.waitForExistence(timeout:4) else {
            throw NSError(domain:"Ducking action missing",code:1)
        }
        // Aim at the icon in the upper half of the Share Sheet cell.
        action.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.35)).tap()
    }

    @MainActor func testDirectOffer() throws { try checkOffer(selection:false) }
    @MainActor func testSelectedDigits() throws { try checkOffer(selection:true) }
    @MainActor func testMixedSharedOffer() throws { try checkOffer(selection:false,layout:"textcode") }
    @MainActor func testMixedSharedOfferOnABC() throws { try checkOffer(selection:false,layout:"punctuationcode") }

    // Disposable simulator only. Writes synthetic messages to its local clipboard.
    @MainActor func testLabeledCodePaste() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let app = XCUIApplication()
        app.launchArguments = ["--field=textcode","--paste-samples"]
        app.launch()
        let paste = app.buttons["Paste verification code"].firstMatch
        guard paste.waitForExistence(timeout:7) else {
            captureScreen("NoPaste")
            throw XCTSkip("Requires Ducking with Full Access on a disposable simulator")
        }
        let field = app.textFields["sample"]
        func copyAndPaste(_ sample:String) throws {
            app.buttons[sample].firstMatch.tap()
            guard paste.wait(for:\.isEnabled,toEqual:true,timeout:4) else {
                captureScreen("DisabledPaste")
                throw NSError(domain:"Paste unavailable",code:1)
            }
            paste.tap()
        }
        let intents = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await intents["OfferCodeIntent"].makeIntent(code:"000981").run()
        let offer = app.buttons["Insert code ending in 81"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout:5))
        try copyAndPaste("Mail")
        let mixed = app.buttons["Paste code ending in 6B"].firstMatch
        guard mixed.waitForExistence(timeout:4) else {
            captureScreen("MissingPastePreview")
            return XCTFail("Expected a preview for a copied email line")
        }
        XCTAssertFalse(offer.exists)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("MailPaste")
        app.buttons["Cancel pasted code"].firstMatch.tap()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        try copyAndPaste("SMS")
        let sms = app.buttons["Paste code ending in 21"].firstMatch
        XCTAssertTrue(sms.waitForExistence(timeout:4))
        XCTAssertEqual(field.value as? String,"Write here")
        sms.tap()
        expectText(field,"001521")
        app.buttons["Clear"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        app.buttons["Discard code"].firstMatch.tap()
        try copyAndPaste("Two")
        XCTAssertTrue(app.staticTexts["Copy only the code"].firstMatch.waitForExistence(timeout:2))
        XCTAssertEqual(field.value as? String,"Write here")
        try copyAndPaste("Mail")
        XCTAssertTrue(mixed.waitForExistence(timeout:4))
        mixed.tap()
        expectText(field,"00rT6B")
        app.buttons["Clear"].tap()
        try copyAndPaste("Bare")
        expectText(field,"007341")
    }

    // Opt in to live queries only on a disposable 440 × 956 Full Access fixture.
    @MainActor func testLookupResults() throws {
        guard ProcessInfo.processInfo.environment["DUCKING_LOOKUP_FIXTURE"] == "1" else {
            throw XCTSkip("Requires the online lookup fixture")
        }
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        func press(_ label:String) throws {
            let button = app.buttons[label].firstMatch
            guard button.waitForExistence(timeout:5) else {
                captureScreen("MissingCommand")
                throw NSError(domain:"Missing "+label,code:1)
            }
            button.tap()
        }
        func search() throws {
            try press("Keyboard tools")
            try press("Search tools")
            try press("Search commands")
        }
        func result(_ name:String,_ source:String,_ screenshot:String) throws -> XCUIElement {
            try press(name)
            let first = app.buttons["ducking.result."+source].firstMatch
            guard first.waitForExistence(timeout:18) else {
                captureScreen("Missing"+screenshot)
                throw NSError(domain:"No "+source+" results",code:1)
            }
            XCTAssertFalse(first.label.contains("https://"))
            XCTAssertGreaterThanOrEqual(first.frame.height,44)
            XCTAssertEqual(field.value as? String,"Write here")
            captureScreen(screenshot)
            return first
        }
        try search()
        enter("paris")
        tap(388,850)
        let temperature = try result("Weather · Open-Meteo","Open-Meteo","Temperature")
        XCTAssertTrue(temperature.label.contains("°C"))
        try press("Back")
        let article = try result("Articles · Wikipedia","Wikipedia","Articles")
        XCTAssertTrue(article.label.localizedCaseInsensitiveContains("Paris"))
        try press("Back")
        let place = try result("Places · Apple Maps","Apple Maps","Place")
        XCTAssertTrue(place.label.localizedCaseInsensitiveContains("Paris"))
        place.tap()
        let link = NSPredicate(format:"value CONTAINS %@ AND value CONTAINS %@", "https://maps.apple.com/?ll=", "&q=")
        XCTAssertEqual(XCTWaiter.wait(for:[expectation(for:link,evaluatedWith:field)],timeout:4),.completed)
        app.buttons["Clear"].tap()
        try search()
        tap(30,852)
        tap(68,684)
        tap(198,684)
        enter(" usd to eur")
        tap(388,850)
        let rate = try result("Exchange · Frankfurter","Frankfurter","Rate")
        let preview = rate.label
        let amount = try XCTUnwrap(preview.firstMatch(of:#/[0-9]+\.[0-9]{2} EUR/#))
        let date = try XCTUnwrap(preview.firstMatch(of:#/[0-9]{4}-[0-9]{2}-[0-9]{2}/#))
        XCTAssertTrue(preview.contains("25 USD"))
        rate.tap()
        expectText(field,"25 USD ≈ \(amount.output) · \(date.output)")
        captureScreen("InsertedRate")
    }

    // Disposable 440 pt simulator with Full Access. Each copy originates in
    // the host while Ducking is visible. Never inject text into the field.
    @MainActor func testRecentPaste() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--recent-paste"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        let field = app.textFields["sample"]
        let dismiss = app.buttons["Dismiss paste suggestion"].firstMatch
        for (source,kind,expected) in [
            ("URL","link","https://example.org/A%20B?q=12#part"),
            ("link","link","https://example.org/Case?a=b&c=d"),
            ("text","text","teh  iOS!")
        ] {
            app.buttons["Copy "+source].firstMatch.tap()
            let paste = app.buttons["Paste "+kind].firstMatch
            guard paste.waitForExistence(timeout:5), paste.wait(for:\.isEnabled,toEqual:true,timeout:3) else {
                captureScreen("MissingRecent"+source)
                return XCTFail("Missing recent "+source+" in Ducking with Full Access")
            }
            XCTAssertTrue(app.staticTexts[kind.capitalized+" copied"].firstMatch.exists)
            expectText(field,"Write here")
            captureScreen("Recent"+source)
            paste.tap()
            expectText(field,expected)
            XCTAssertTrue(dismiss.waitForNonExistence(timeout:3))
            app.buttons["Clear"].tap()
            XCTAssertFalse(dismiss.exists)
        }
        app.buttons["Copy PNG"].tap()
        let hint = app.descendants(matching:.any)["Image copied. Touch and hold the field and choose Paste."].firstMatch
        guard hint.waitForExistence(timeout:5) else {
            captureScreen("MissingRecentImage")
            return XCTFail("Expected image paste instructions")
        }
        captureScreen("RecentImage")
        dismiss.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout:3))
        expectText(field,"Write here")
        app.buttons["Copy link"].tap()
        XCTAssertTrue(dismiss.waitForExistence(timeout:5))
        app.coordinate(withNormalizedOffset:CGVector(dx:25.0/440,dy:684.0/956)).tap()
        expectText(field,"q",ignoreCase:true)
        XCTAssertTrue(dismiss.waitForNonExistence(timeout:3))
    }

    @MainActor func testRecentPasteOnFocus() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--recent-paste","--wait-for-code","--measure-switching"]
        app.launch()
        let field = app.textFields["sample"]
        XCTAssertTrue(field.waitForExistence(timeout:5))
        XCTAssertFalse(app.staticTexts["keyboardShown"].exists)
        app.buttons["Copy link"].tap()
        field.tap()
        let paste = app.buttons["Paste link"].firstMatch
        guard paste.waitForExistence(timeout:6) else {
            captureScreen("NoLinkOnFocus")
            return XCTFail("A new link should be offered on focus")
        }
        captureScreen("LinkOnFocus")
        app.buttons["Dismiss paste suggestion"].tap()
        app.buttons["End editing"].tap()
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForNonExistence(timeout:4))
        field.tap()
        XCTAssertTrue(app.buttons["Keyboard tools"].firstMatch.waitForExistence(timeout:6))
        XCTAssertFalse(paste.waitForExistence(timeout:2))
    }

    @MainActor func testRecentPasteProtectedFields() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--field=account","--recent-paste"]
        app.launch()
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        for (name,control) in [("account","Switch for AutoFill"),("verification","Verification code help")] {
            app.textFields[name].tap()
            let native = app.keys[name == "account" ? "@" : "1"].waitForExistence(timeout:2)
            if !native { XCTAssertTrue(app.buttons[control].firstMatch.waitForExistence(timeout:5),"Select Ducking for "+name) }
            app.buttons["Copy URL"].tap()
            XCTAssertFalse(app.buttons["Dismiss paste suggestion"].waitForExistence(timeout:2))
            XCTAssertFalse(app.buttons["Paste link"].exists)
            captureScreen("NoRecentPaste"+name)
        }
        // iOS can take both fields above. Also exercise Ducking's own
        // protected strip, using the text variant of a verification field.
        app.launchArguments = ["--field=textcode","--recent-paste"]
        app.launch()
        XCTAssertTrue(app.buttons["Verification code help"].waitForExistence(timeout:6))
        app.buttons["Copy link"].tap()
        XCTAssertFalse(app.buttons["Dismiss paste suggestion"].waitForExistence(timeout:2))
        XCTAssertFalse(app.buttons["Paste link"].exists)
    }

    @MainActor func testSmartPasteReference() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--paste-samples"]
        app.launch()
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        app.buttons["Trip"].firstMatch.tap()
        app.buttons["Keyboard tools"].firstMatch.tap()
        app.buttons["Search tools"].firstMatch.tap()
        let paste = app.buttons["Smart Paste"].firstMatch
        guard paste.waitForExistence(timeout:4) else {
            captureScreen("NoSmartPaste")
            throw XCTSkip("Requires Full Access on a disposable simulator")
        }
        paste.tap()
        let field = app.textFields["sample"]
        let reference = app.buttons["AB01234"].firstMatch
        guard reference.waitForExistence(timeout:4) else {
            captureScreen("NoReference")
            return XCTFail("Missing the synthetic booking ID")
        }
        captureScreen("SmartPaste")
        XCTAssertEqual(field.value as? String,"Write here")
        reference.tap()
        expectText(field,"AB01234")
    }

    @MainActor func testCodePasteLifetime() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--field=code","--paste-samples"]
        app.launch()
        let paste = app.buttons["Paste verification code"].firstMatch
        guard paste.waitForExistence(timeout:7) else {
            throw XCTSkip("Requires Ducking with Full Access on a disposable simulator")
        }
        let field = app.textFields["sample"]
        let preview = app.buttons["Paste code ending in 21"].firstMatch
        func present() throws {
            app.buttons["SMS"].firstMatch.tap()
            XCTAssertTrue(paste.wait(for:\.isEnabled,toEqual:true,timeout:4))
            paste.tap()
            guard preview.waitForExistence(timeout:4) else {
                captureScreen("MissingSMS")
                throw NSError(domain:"No SMS preview",code:1)
            }
        }
        try present()
        captureScreen("SMSPreview")
        app.coordinate(withNormalizedOffset:CGVector(dx:0.17,dy:684.0/956)).tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout:4))
        expectText(field,"1")
        app.buttons["Clear"].tap()
        XCTAssertTrue(paste.waitForExistence(timeout:4))
        XCTAssertFalse(preview.exists)
        try present()
        let clock = ContinuousClock()
        let start = clock.now
        XCTAssertTrue(preview.waitForNonExistence(timeout:66))
        XCTAssertGreaterThan(start.duration(to:clock.now),.seconds(52))
        XCTAssertTrue(paste.isHittable)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("AfterExpiry")
    }

    @MainActor func testSharedMailLine() throws { try checkSharedLine("mail",expected:"00rT6B") }
    @MainActor func testSharedSignInPrompt() throws { try checkSharedLine("prompt",expected:"00xT7Q") }
    @MainActor func testSharedMailExpiry() throws { try checkSharedLine("expiry",expected:"00aB07") }
    @MainActor func testSharedSMSLine() throws { try checkSharedLine("sms",expected:"001521") }

    @MainActor func testInterruptedShare() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let host = XCUIApplication()
        try await actions["OfferCodeIntent"].makeIntent(code:"005742").run()
        try openCodeAction(host,field:"textcode",fixture:"wrapped")
        let confirm = host.buttons["ducking.confirmOffer"]
        guard confirm.waitForExistence(timeout:6) else { return XCTFail("Missing Share confirmation") }
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(host.wait(for:.runningBackground,timeout:6))
        host.activate()
        XCTAssertTrue(confirm.waitForNonExistence(timeout:4))
        XCTAssertFalse(host.staticTexts["Code ending in 6B"].exists)
        let (fieldApp,_,_) = try typingFixture("textcode")
        let offer = fieldApp.buttons["Insert code ending in 42"]
        XCTAssertTrue(offer.waitForExistence(timeout:6))
        offer.tap()
        expectText(fieldApp.textFields["sample"],"005742")
    }

    @MainActor func testStaleSharedCode() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let host = XCUIApplication()
        try await actions["OfferCodeIntent"].makeIntent(code:"000742").run()
        try openCodeAction(host,field:"textcode",fixture:"wrapped")
        let confirm = host.buttons["ducking.confirmOffer"]
        guard confirm.waitForExistence(timeout:6) else { return XCTFail("Missing Share confirmation") }
        try await actions["OfferCodeIntent"].makeIntent(code:"005142").run()
        confirm.tap()
        XCTAssertTrue(host.staticTexts["Pending code changed"].waitForExistence(timeout:4))
        captureScreen("StaleShare")
        host.buttons["ducking.cancelOffer"].tap()
        let (fieldApp,_,_) = try typingFixture("textcode")
        let offer = fieldApp.buttons["Insert code ending in 42"]
        XCTAssertTrue(offer.waitForExistence(timeout:6))
        offer.tap()
        expectText(fieldApp.textFields["sample"],"005142")
    }

    @MainActor func testWrappedMailWhileFocused() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let app = XCUIApplication()
        try await actions["OfferCodeIntent"].makeIntent(code:"001234").run()
        try openCodeAction(app,field:"textcode",fixture:"wrapped",focusedOffer:"34")
        let confirm = app.buttons["ducking.confirmOffer"]
        guard confirm.waitForExistence(timeout:6) else {
            captureScreen("WrappedSelection")
            return XCTFail("Missing review for the code below its label")
        }
        XCTAssertTrue(app.staticTexts["Code ending in 6B"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["ducking.reviewDeadline"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS '00rT6B'")).firstMatch.exists)
        captureScreen("WrappedReview")
        confirm.tap()
        // The host field is still focused. Never re-tap or reactivate it.
        let field = app.textFields["sample"]
        let offer = app.buttons["Insert code ending in 6B"]
        guard offer.waitForExistence(timeout:6) else {
            captureScreen("MissingReplacement")
            return XCTFail("Focused keyboard did not refresh after sharing")
        }
        XCTAssertFalse(app.buttons["Insert code ending in 34"].exists)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("FocusedReplacement")
        offer.tap()
        expectText(field,"00rT6B")
        app.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:1))
        XCTAssertFalse(app.buttons["Insert code ending in 34"].exists)
    }

    @MainActor private func checkSharedLine(_ fixture:String,expected:String) throws {
        let app = XCUIApplication()
        try openCodeAction(app,field:fixture == "sms" ? "code" : "textcode",fixture:fixture)
        let confirm = app.buttons["ducking.confirmOffer"]
        guard confirm.waitForExistence(timeout:6) else {
            captureScreen("Missing"+fixture)
            return XCTFail("No confirmation for " + fixture)
        }
        let ending = String(expected.suffix(2))
        XCTAssertTrue(app.staticTexts["From your selection"].exists)
        XCTAssertTrue(app.staticTexts["Code ending in "+ending].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@",expected)).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Example verification'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Example Mail'")).firstMatch.exists)
        XCTAssertTrue(confirm.isHittable)
        captureScreen("Review"+fixture)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout:5))
        let field = app.textFields["sample"]
        field.tap()
        let offer = app.buttons["Insert code ending in "+ending]
        guard offer.waitForExistence(timeout:6) else { return XCTFail("No matching keyboard offer") }
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("Ready"+fixture)
        offer.tap()
        expectText(field,expected)
        app.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:1))
    }

    @MainActor func testCancelledSharedLine() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let app = XCUIApplication()
        try await actions["OfferCodeIntent"].makeIntent(code:"001234").run()
        try openCodeAction(app,fixture:"sms")
        XCTAssertTrue(app.staticTexts["From your selection"].waitForExistence(timeout:6))
        app.buttons["ducking.cancelOffer"].tap()
        app.terminate()
        try openCodeAction(app,fixture:"two")
        XCTAssertTrue(app.staticTexts["Select just the code"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["ducking.confirmOffer"].exists)
        app.buttons["ducking.cancelOffer"].tap()
        app.terminate()
        let (host,_,_) = try typingFixture("code")
        let old = host.buttons["Insert code ending in 34"]
        guard old.waitForExistence(timeout:5) else { return XCTFail("Prior offer lost after Cancel") }
        old.tap()
        expectText(host.textFields["sample"],"001234")
    }

    @MainActor func testUnconfirmedSelectionExpires() async throws {
        let app = XCUIApplication()
        try openCodeAction(app)
        let confirm = app.buttons["ducking.confirmOffer"]
        guard confirm.waitForExistence(timeout:5) else { return XCTFail("No shared selection") }
        let timer = app.descendants(matching:.any)["ducking.reviewDeadline"].firstMatch
        XCTAssertTrue(timer.exists)
        try await Task.sleep(for:.seconds(57))
        XCTAssertTrue(app.staticTexts["Selection expired"].waitForExistence(timeout:10))
        XCTAssertFalse(timer.exists)
        XCTAssertFalse(confirm.exists)
        captureScreen("ExpiredSelection")
        app.buttons["ducking.cancelOffer"].tap()
        app.terminate()
        let (host,_,_) = try typingFixture("code")
        XCTAssertTrue(host.buttons["Verification code help"].waitForExistence(timeout:5))
        XCTAssertFalse(host.buttons["Insert code ending in 41"].exists)
    }

    @MainActor private func checkOffer(selection:Bool,layout:String = "code") throws {
        let app = XCUIApplication()
        try openCodeAction(app,selection:selection,field:layout)
        let mixed = layout == "textcode" || layout == "punctuationcode"
        let expected = mixed ? "09rB3z" : selection ? "005612" : "007341"
        let ending = String(expected.suffix(2))
        let confirm = app.buttons["ducking.confirmOffer"]
        let ready = confirm.waitForExistence(timeout:6)
        captureScreen("Confirm")
        guard ready else { return XCTFail("Missing confirmation") }
        XCTAssertTrue(app.staticTexts["Code ending in "+ending].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Show code on ABC'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@",expected)).firstMatch.exists)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout:5))
        let field = app.textFields["sample"]
        field.tap()
        let offer = app.buttons["Insert code ending in "+ending]
        guard offer.waitForExistence(timeout:6) else { return XCTFail("No offer in keyboard") }
        XCTAssertFalse(app.buttons["Show code on ABC"].exists)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("DirectOffer")
        offer.tap()
        expectText(field,expected)
        app.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:2))
    }

    @MainActor func testDeclineOffer() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"001234").run()
        let app = XCUIApplication()
        for message in [false,true] {
            try openCodeAction(app,message:message)
            if message {
                XCTAssertTrue(app.staticTexts["Select just the code"].waitForExistence(timeout:5))
                XCTAssertFalse(app.buttons["ducking.confirmOffer"].exists)
                captureScreen("Invalid")
            } else {
                XCTAssertTrue(app.buttons["ducking.confirmOffer"].waitForExistence(timeout:5))
            }
            app.buttons["ducking.cancelOffer"].tap()
            app.terminate()
        }
        let (host,_,_) = try typingFixture("code")
        let previous = host.buttons["Insert code ending in 34"]
        guard previous.waitForExistence(timeout:5) else { return XCTFail("Previous offer lost") }
        previous.tap()
        expectText(host.textFields["sample"],"001234")
    }
    #endif

    // Opt in only on a disposable fixture whose sole shortcut is the
    // text-only Offer Verification Code action from the setup guide.
    @MainActor func testShareSheetCode() throws { try shareSheetCode(focused:false) }
    @MainActor func testShareAfterFocus() throws { try shareSheetCode(focused:true) }

    @MainActor private func shareSheetCode(focused:Bool) throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["DUCKING_SHARE_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a dedicated local Shortcuts fixture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--field=code","--share-sample"]
        app.launch()
        let offer = app.buttons["Insert code ending in 41"]
        let field = app.textFields["sample"]
        let keyboard = app.staticTexts["keyboardShown"]
        if focused {
            field.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout:8))
        }
        XCTAssertFalse(offer.exists)
        app.buttons["shareSample"].tap()
        let action = app.descendants(matching:.any)["Offer Verification Code"].firstMatch
        guard action.waitForExistence(timeout:6) else { return XCTFail("Shortcut unavailable") }
        if !action.isHittable { app.swipeUp() }
        captureScreen("ShareSheet")
        action.tap()
        XCTAssertTrue(action.waitForNonExistence(timeout:8))
        // The host can resign first responder when presenting Share.
        // A keyboard extension cannot refocus the host's text field.
        if !focused || !keyboard.waitForExistence(timeout:2) { field.tap() }
        XCTAssertTrue(keyboard.waitForExistence(timeout:8))
        guard offer.waitForExistence(timeout:15) else {
            captureScreen("MissingOffer")
            return XCTFail("No local code after sharing")
        }
        captureScreen("SharedOffer")
        XCTAssertEqual(field.value as? String,"Write here")
        offer.tap()
        expectText(field,"007341")
        captureScreen("Inserted")
        app.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:2))
        #else
        throw XCTSkip("Simulator only")
        #endif
    }

    @MainActor private func reveal(_ button:XCUIElement,in app:XCUIApplication) throws {
        // List creates offscreen rows lazily, especially with larger text.
        for _ in 0..<4 {
            if button.exists && button.isHittable { return }
            app.swipeUp()
        }
        guard button.exists && button.isHittable else {
            throw NSError(domain:"Could not reveal setup button",code:1)
        }
    }

    @MainActor private func showCodeGuide(_ app:XCUIApplication) throws {
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:6))
        let guide = app.buttons["ducking.codeGuide"]
        try reveal(guide,in:app)
        guide.tap()
        XCTAssertTrue(app.navigationBars["Share a code"].waitForExistence(timeout:5))
    }

    // The test host writes a synthetic, short-lived local pasteboard item.
    // Use a disposable simulator with the keyboard's Full Access disabled.
    @MainActor private func copiedLine(_ sample:String) async throws -> (XCUIApplication,XCUIApplication) {
        #if targetEnvironment(simulator)
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let host = XCUIApplication()
        host.launchArguments = ["--field=textcode","--paste-samples"]
        host.launch()
        XCTAssertTrue(host.buttons["Verification code help"].waitForExistence(timeout:6))
        XCTAssertFalse(host.buttons["Paste verification code"].exists)
        host.buttons[sample].firstMatch.tap()
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        try await IntentDefinitions(bundleIdentifier:bundle).intents["OpenDuckingAutoFill"].makeIntent().run()
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:6))
        return (app,host)
        #else
        throw XCTSkip("Simulator only")
        #endif
    }

    @MainActor private func pasteInGuide(_ app:XCUIApplication) throws {
        let paste = app.buttons["ducking.pasteCode"].firstMatch
        guard paste.waitForExistence(timeout:5), paste.wait(for:\.isEnabled,toEqual:true,timeout:4) else {
            captureScreen("PasteMissing")
            throw NSError(domain:"Paste unavailable in guide",code:1)
        }
        paste.tap()
    }

    @MainActor func testCopiedMailInGuide() async throws {
        let (app,host) = try await copiedLine("Mail")
        let confirm = app.buttons["ducking.offerPaste"]
        let preview = app.descendants(matching:.any)["ducking.copiedPreview"].firstMatch
        XCTAssertFalse(confirm.exists)
        captureScreen("GuideBeforePaste")
        try pasteInGuide(app)
        guard confirm.waitForExistence(timeout:4) else {
            captureScreen("ReviewMissing")
            return XCTFail("Missing review")
        }
        XCTAssertTrue(preview.label.contains("6B"))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS '00rT6B'")).firstMatch.exists)
        captureScreen("CopiedMail")
        confirm.tap()
        XCTAssertTrue(app.buttons["Discard code ending in 6B"].waitForExistence(timeout:5))
        captureScreen("ReadyMail")
        host.activate()
        let offer = host.buttons["Insert code ending in 6B"]
        XCTAssertTrue(offer.waitForExistence(timeout:6))
        offer.tap()
        expectText(host.textFields["sample"],"00rT6B")
        host.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:2))
    }

    @MainActor func testCopiedSMSInGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,host) = try await copiedLine("SMS")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"008992").run()
        let live = app.buttons["Discard code ending in 92"]
        XCTAssertTrue(live.waitForExistence(timeout:5))
        let confirm = app.buttons["ducking.offerPaste"]
        try pasteInGuide(app)
        XCTAssertTrue(confirm.waitForExistence(timeout:4))
        app.buttons["Cancel copied code"].tap()
        XCTAssertTrue(live.exists)
        try pasteInGuide(app)
        XCTAssertTrue(confirm.waitForExistence(timeout:4))
        // A newer pending code with the same masked ending must win.
        try await actions["OfferCodeIntent"].makeIntent(code:"007592").run()
        confirm.tap()
        XCTAssertTrue(app.staticTexts["ducking.codePasteProblem"].waitForExistence(timeout:4))
        XCTAssertTrue(live.exists)
        try pasteInGuide(app)
        XCTAssertTrue(confirm.waitForExistence(timeout:4))
        captureScreen("ReplacePending")
        confirm.tap()
        XCTAssertTrue(app.buttons["Discard code ending in 21"].waitForExistence(timeout:4))
        XCTAssertFalse(live.exists)
        host.activate()
        let offer = host.buttons["Insert code ending in 21"]
        XCTAssertTrue(offer.waitForExistence(timeout:6))
        offer.tap()
        expectText(host.textFields["sample"],"001521")
    }

    @MainActor func testCopiedCodePrivacy() async throws {
        let (app,host) = try await copiedLine("Bare")
        let confirm = app.buttons["ducking.offerPaste"]
        try pasteInGuide(app)
        XCTAssertTrue(confirm.waitForExistence(timeout:4))
        host.activate()
        XCTAssertFalse(host.buttons["Insert code ending in 41"].exists)
        app.activate()
        XCTAssertTrue(app.buttons["ducking.pasteCode"].waitForExistence(timeout:5))
        XCTAssertFalse(confirm.exists)
        try pasteInGuide(app)
        XCTAssertTrue(confirm.waitForExistence(timeout:4))
        XCTAssertTrue(confirm.waitForNonExistence(timeout:65))
        XCTAssertTrue(app.staticTexts["ducking.codePasteProblem"].exists)
        XCTAssertFalse(app.buttons["Discard code ending in 41"].exists)
    }

    @MainActor func testCopiedAmbiguousGuide() async throws {
        let (app,_) = try await copiedLine("Two")
        try pasteInGuide(app)
        XCTAssertTrue(app.staticTexts["ducking.codePasteProblem"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["ducking.offerPaste"].exists)
        XCTAssertFalse(app.descendants(matching:.any)["ducking.copiedPreview"].firstMatch.exists)
    }

    @MainActor func testCreateCodeShortcut() async throws {
        guard #available(iOS 27.0, *),
              ProcessInfo.processInfo.environment["DUCKING_SHARE_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a dedicated local Shortcuts fixture")
        }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        try showCodeGuide(app)
        let create = app.buttons["ducking.createCodeShortcut"]
        try reveal(create,in:app)
        captureScreen("CreateLink")
        create.tap()
        let shortcuts = XCUIApplication(bundleIdentifier:"com.apple.shortcuts")
        XCTAssertTrue(shortcuts.wait(for:.runningForeground,timeout:6))
        let editor = shortcuts.navigationBars.matching(NSPredicate(format:"identifier CONTAINS %@", "New Shortcut")).firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout:8))
        captureScreen("NewShortcut")
        app.activate()
        XCTAssertTrue(create.waitForExistence(timeout:5))
    }

    @MainActor func testTypeSampleCode() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        try showCodeGuide(app)
        let boxes = app.textFields["ducking.sampleBoxes"]
        let demo = app.buttons["ducking.codeDemo"]
        guard boxes.waitForExistence(timeout:5) else { return XCTFail("No sample field") }
        boxes.tap()
        guard app.buttons["ducking.sampleKey"].waitForExistence(timeout:5) else { return XCTFail("Start with Ducking") }
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        tap(74,684) // A wrong first digit must not remain in the editor.
        let hint = app.staticTexts["ducking.codeHint"]
        XCTAssertTrue(hint.wait(for:\.label,toEqual:"Use only the sample digits 031 459.",timeout:3))
        captureScreen("SampleRetry")
        tap(220,852)
        tap(366,684)
        expectText(boxes,"03")
        tap(366,852)
        expectText(boxes,"0")
        captureScreen("SampleBackspace")
        tap(366,684)
        tap(74,684)
        tap(74,740)
        tap(220,740)
        tap(366,797)
        XCTAssertTrue(demo.wait(for:\.label,toEqual:"Sample filled. Try again",timeout:4))
        captureScreen("SampleTyped")
    }

    @MainActor func testPracticeCodeOnKeyboard() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        app.launch()
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        try showCodeGuide(app)
        let boxes = app.descendants(matching:.any)["ducking.sampleBoxes"].firstMatch
        let key = app.buttons["ducking.sampleKey"].firstMatch
        let demo = app.buttons["ducking.codeDemo"].firstMatch
        let live = app.buttons["Insert code ending in 76"]
        guard boxes.waitForExistence(timeout:5) else { return XCTFail("No sample boxes") }
        try await actions["OfferCodeIntent"].makeIntent(code:"004-276").run()
        boxes.tap()
        guard key.waitForExistence(timeout:6) else {
            captureScreen("SampleMissing")
            return XCTFail("No practice offer on Ducking")
        }
        captureScreen("SampleKeyboard")
        XCTAssertTrue(key.isHittable)
        XCTAssertFalse(live.exists || app.buttons["Paste verification code"].exists)
        XCTAssertFalse(app.buttons["Switch for AutoFill"].exists)
        key.tap()
        XCTAssertTrue(demo.wait(for:\.label,toEqual:"Sample filled. Try again",timeout:4))
        XCTAssertTrue(key.waitForNonExistence(timeout:4))
        captureScreen("FilledFromKeyboard")
        demo.tap()
        boxes.tap()
        XCTAssertTrue(key.waitForExistence(timeout:5))
        XCTAssertFalse(live.exists)
        demo.tap()
        XCTAssertTrue(key.waitForNonExistence(timeout:4))
        XCTAssertEqual(demo.label,"Fill sample code ending in 59")
        let (host,_,_) = try typingFixture("code")
        guard host.buttons["Insert code ending in 76"].waitForExistence(timeout:5) else { return XCTFail("Sample consumed a live offer") }
        host.buttons["Insert code ending in 76"].tap()
        expectText(host.textFields["sample"],"004276")
    }

    @MainActor func testSelectedCodeGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        app.launch()
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        try showCodeGuide(app)
        let demo = app.buttons["ducking.codeDemo"]
        guard demo.waitForExistence(timeout:4) else { return XCTFail("Missing sample") }
        XCTAssertEqual(demo.label,"Fill sample code ending in 59")
        captureScreen("ShareGuide")
        try await actions["OfferCodeIntent"].makeIntent(code:"004-276").run()
        demo.tap()
        XCTAssertEqual(demo.label,"Sample filled. Try again")
        captureScreen("SampleFilled")
        demo.tap()
        XCTAssertEqual(demo.label,"Fill sample code ending in 59")
        app.navigationBars["Share a code"].buttons.firstMatch.tap()
        app.navigationBars["AutoFill"].buttons["Done"].tap()
        // The demonstration must leave a live offer untouched.
        let (host,_,_) = try typingFixture("code")
        let offer = host.buttons["Insert code ending in 76"]
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        XCTAssertFalse(host.buttons["Insert code ending in 59"].exists)
        offer.tap()
        expectText(host.textFields["sample"],"004276")
    }

    @MainActor func testWritingSetupShortcut() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let app = try launchPractice()
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let personal = app.buttons["Personalize keyboard"]
        XCTAssertTrue(personal.waitForExistence(timeout:6))
        func open() async throws {
            try await actions["OpenDuckingWritingSetup"].makeIntent().run()
            let bar = app.navigationBars["AI agent"]
            guard bar.waitForExistence(timeout:6) else {
                captureScreen("MissingWritingSetup")
                return XCTFail("Writing shortcut must open the provider form")
            }
            XCTAssertTrue(app.secureTextFields["agentKey"].exists)
            XCTAssertFalse(app.buttons["Save connection"].isEnabled)
            captureScreen("WritingSetup")
            bar.buttons["Done"].tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout:4))
        }
        try await open()
        if app.buttons["Dismiss keyboard"].exists { app.buttons["Dismiss keyboard"].tap() }
        personal.tap()
        let settings = app.navigationBars["Personalize"]
        XCTAssertTrue(settings.waitForExistence(timeout:5))
        try await open()
        XCTAssertTrue(settings.waitForExistence(timeout:4))
    }

    @MainActor func testShortcutFromSettings() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let settings = app.buttons["Personalize keyboard"]
        XCTAssertTrue(settings.waitForExistence(timeout:5))
        settings.tap()
        let personalize = app.navigationBars["Personalize"]
        XCTAssertTrue(personalize.waitForExistence(timeout:4))
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        let guide = app.navigationBars["AutoFill"]
        guard guide.waitForExistence(timeout:5) else { return XCTFail("AutoFill guide hidden by Personalize") }
        app.swipeUp()
        let tip = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        tip.name = "PersonalizeGuide"
        tip.lifetime = .keepAlways
        add(tip)
        guide.buttons["Done"].tap()
        XCTAssertTrue(personalize.waitForExistence(timeout:5))
        XCTAssertFalse(guide.exists)
    }

    @MainActor func testProviderLinks() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        let link = app.buttons["ducking.providers"]
        guard link.waitForExistence(timeout:5) else { return XCTFail("Missing Settings button") }
        if !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:6))
        XCTAssertTrue(settings.navigationBars["AutoFill & Passwords"].waitForExistence(timeout:12))
        XCTAssertTrue(settings.staticTexts["Delete After Use"].firstMatch.waitForExistence(timeout:5))
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Providers"
        shot.lifetime = .keepAlways
        add(shot)
        app.activate()
        XCTAssertTrue(link.waitForExistence(timeout:5))
        app.terminate()
        app.launch()
        XCTAssertFalse(app.navigationBars["AutoFill"].waitForExistence(timeout:2))
    }

    // Use a disposable simulator with Ducking and English enabled, in that order.
    @MainActor func testCodeRoundTrip() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("textcode")
        let field = app.textFields["sample"]
        let codeHelp = app.buttons["Verification code help"]
        let apple = app.keys.matching(NSPredicate(format:"label ==[c] 'h'")).firstMatch
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let old = app.buttons["Insert code ending in 81"]
        let latest = app.buttons["Insert code ending in 42"]
        try await actions["OfferCodeIntent"].makeIntent(code:"000981").run()
        guard old.waitForExistence(timeout:5) else { return XCTFail("Missing first offer") }
        tap(46,912) // Explicitly use the system globe.
        guard apple.waitForExistence(timeout:5) else { return XCTFail("Expected Apple English") }
        try await actions["OfferCodeIntent"].makeIntent(code:"00A742").run()
        XCTAssertEqual(field.value as? String,"Write here")
        tap(46,912)
        guard latest.waitForExistence(timeout:6) else {
            captureScreen("Missing replacement")
            return XCTFail("Return to Ducking should show the new masked offer")
        }
        captureScreen("Returned offer")
        XCTAssertFalse(old.exists)
        XCTAssertEqual(field.value as? String,"Write here")
        latest.tap()
        expectText(field,"00A742")
        app.buttons["Clear"].tap()
        XCTAssertTrue(codeHelp.waitForExistence(timeout:4))
        XCTAssertFalse(latest.exists || old.exists)
        XCTAssertEqual(field.value as? String,"Write here")

        // A partial entry on Apple's keyboard must survive the switch
        // and suppress the offer until the user clears the field.
        tap(46,912) // Explicitly use the system globe.
        guard apple.waitForExistence(timeout:5) else { return XCTFail("Expected Apple English") }
        apple.tap()
        expectText(field,"h",ignoreCase:true)
        try await actions["OfferCodeIntent"].makeIntent(code:"000981").run()
        tap(46,912)
        guard codeHelp.waitForExistence(timeout:6) else { return XCTFail("Expected Ducking") }
        expectText(field,"h",ignoreCase:true)
        XCTAssertFalse(old.exists)
        app.buttons["Clear"].tap()
        guard old.waitForExistence(timeout:5) else { return XCTFail("Missing offer after clear") }
        app.buttons["Discard code"].tap()
        XCTAssertTrue(old.waitForNonExistence(timeout:3))
        XCTAssertEqual(field.value as? String,"Write here")
    }

    @MainActor func testCodeWhileTyping() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("textcode")
        let field = app.textFields["sample"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"8246").run()
        try await Task.sleep(for:.milliseconds(500))
        try await actions["OfferCodeIntent"].makeIntent(code:"005992").run()
        try await Task.sleep(for:.milliseconds(500))
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "New offer"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertEqual(field.value as? String,"Write here")
        tap(125,634)
        expectText(field,"005992")
    }

    @MainActor func testOccupiedCode() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("code")
        let field = app.textFields["sample"]
        tap(74,684)
        expectText(field,"1")
        app.buttons["Move to start"].tap()
        XCTAssertTrue(app.staticTexts["startOfCode"].waitForExistence(timeout:3))
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"005921").run()
        try await Task.sleep(for:.milliseconds(600))
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Occupied"
        shot.lifetime = .keepAlways
        add(shot)
        expectText(field,"1")
        app.buttons["Clear"].tap()
        try await Task.sleep(for:.milliseconds(600))
        XCTAssertEqual(field.value as? String,"Write here")
        tap(125,634)
        expectText(field,"005921")
    }

    @MainActor func testCodeBoxes() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,_) = try typingFixture("split")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let first = app.textFields["box-0"]
        let offer = app.buttons["Insert code ending in 51"]
        let codeHelp = app.buttons["Verification code help"]
        XCTAssertTrue(codeHelp.waitForExistence(timeout:4))
        try await actions["OfferCodeIntent"].makeIntent(code:"003\u{202F}851").run()
        guard offer.waitForExistence(timeout:5) else { return XCTFail("No code on first box") }
        XCTAssertTrue(codeHelp.exists && codeHelp.isHittable)
        if codeHelp.exists { XCTAssertFalse(codeHelp.frame.intersects(offer.frame)) }
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Split"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue((first.value as? String ?? "").isEmpty)
        offer.tap()
        for (i,digit) in "003851".enumerated() {
            XCTAssertEqual(app.textFields["box-\(i)"].value as? String,String(digit))
        }
        XCTAssertFalse(offer.exists)
        XCTAssertFalse(codeHelp.exists)
    }

    @MainActor func testMarkedCodeBoxes() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("markedBoxes")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let codeHelp = app.buttons["Verification code help"]
        let offer = app.buttons["Insert code ending in 51"]
        XCTAssertTrue(codeHelp.waitForExistence(timeout:5))
        try await actions["OfferCodeIntent"].makeIntent(code:"003851").run()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("No first box offer") }
        for (index,x) in [74.0,220,366].enumerated() {
            tap(x,684)
            XCTAssertEqual(app.textFields["box-\(index)"].value as? String,String(index+1))
            XCTAssertTrue(codeHelp.isHittable)
            if index == 0 { captureScreen("SecondBox") }
            XCTAssertFalse(offer.exists,"Whole code offered again in box \(index+2)")
            XCTAssertFalse(app.buttons["Paste verification code"].exists)
        }
        app.buttons["Clear boxes"].tap()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Lost original offer on reset") }
        captureScreen("FirstBoxAgain")
        offer.tap()
        for (index,digit) in "003851".enumerated() {
            XCTAssertEqual(app.textFields["box-\(index)"].value as? String,String(digit))
        }
        XCTAssertFalse(offer.exists)
    }

    @MainActor func testEditCodeBoxes() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("markedBoxes")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let codeHelp = app.buttons["Verification code help"]
        let offer = app.buttons["Insert code ending in 36"]
        XCTAssertTrue(codeHelp.waitForExistence(timeout:5))
        try await actions["OfferCodeIntent"].makeIntent(code:"001836").run()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("No first box offer") }
        for x in [74.0,220,366,74,220,366] { tap(x,684) }
        let last = app.textFields["box-5"]
        XCTAssertEqual(last.value as? String,"3")
        tap(366,852)
        XCTAssertTrue((last.value as? String ?? "").isEmpty)
        captureScreen("EditLast")
        XCTAssertFalse(offer.exists)
        XCTAssertTrue(codeHelp.isHittable)
        tap(74,684)
        XCTAssertEqual(last.value as? String,"1")
        let middle = app.textFields["box-2"]
        middle.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)).tap()
        captureScreen("BeforeEdit")
        tap(366,852)
        XCTAssertTrue((middle.value as? String ?? "").isEmpty)
        XCTAssertEqual(last.value as? String,"1")
        captureScreen("EditMiddle")
        XCTAssertFalse(offer.exists)
        XCTAssertTrue(codeHelp.isHittable)
        app.buttons["Clear boxes"].tap()
        guard offer.waitForExistence(timeout:4) else { return XCTFail("Lost offer after starting over") }
        offer.tap()
        for (index,digit) in "001836".enumerated() {
            XCTAssertEqual(app.textFields["box-\(index)"].value as? String,String(digit))
        }
    }

    @MainActor func testManualCodeBoxes() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (app,_,tap) = try typingFixture("split")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"003851").run()
        let offer = app.buttons["Insert code ending in 51"]
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        tap(74,684)
        XCTAssertEqual(app.textFields["box-0"].value as? String,"1")
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        XCTAssertFalse(app.buttons["Verification code help"].exists)
        tap(220,684)
        XCTAssertEqual(app.textFields["box-1"].value as? String,"2")
        XCTAssertTrue((app.textFields["box-2"].value as? String ?? "").isEmpty)
        app.textFields["box-0"].tap()
        XCTAssertFalse(offer.exists)
    }

    // Run only on the disposable simulator described in the README. The
    // harness delivers synthetic notifications through simctl. This test
    // deliberately never invokes Ducking's action or writes the handoff.
    @MainActor func testNotificationTrigger() throws {
        guard ProcessInfo.processInfo.environment["DUCKING_NOTIFICATION_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a filtered Shortcuts automation on a dedicated simulator")
        }
        let (host,_,_) = try typingFixture("code")
        let field = host.textFields["sample"]
        let discard = host.buttons["Discard code"]
        XCTAssertTrue(host.buttons["Verification code help"].waitForExistence(timeout:6))
        if discard.exists { discard.tap() }
        XCTAssertTrue(discard.waitForNonExistence(timeout:4))
        print("READY_FOR_PROMOTION")
        XCTAssertFalse(discard.waitForExistence(timeout:5))
        for (source,expected) in [("MESSAGES","024389"),("SECOND","613527")] {
            print("READY_FOR_\(source)")
            let button = host.buttons["Insert code ending in \(expected.suffix(2))"]
            guard button.waitForExistence(timeout:15) else {
                captureScreen("Missing"+source)
                return XCTFail("No suggestion from "+source)
            }
            XCTAssertEqual(host.state,.runningForeground)
            expectText(field,"Write here")
            captureScreen("Received"+source)
            button.tap()
            expectText(field,expected)
            XCTAssertTrue(discard.waitForNonExistence(timeout:4))
            host.buttons["Clear"].tap()
        }

        // Optional second app on the same notification automation. The alert
        // arrives on the sign-in screen before the user selects the field.
        if ProcessInfo.processInfo.environment["DUCKING_MAIL_FIXTURE"] == "1" {
            host.launchArguments = ["--field=textcode","--wait-for-code"]
            host.launch()
            XCTAssertTrue(field.waitForExistence(timeout:5))
            XCTAssertFalse(host.staticTexts["keyboardShown"].exists)
            print("READY_FOR_MAIL")
            XCTAssertFalse(host.staticTexts["keyboardShown"].waitForExistence(timeout:6))
            XCTAssertEqual(host.state,.runningForeground)
            field.tap()
            let mail = host.buttons["Insert code ending in 68"]
            guard mail.waitForExistence(timeout:12) else {
                captureScreen("MissingMail")
                return XCTFail("Missing offer after focusing the field")
            }
            expectText(field,"Write here")
            captureScreen("ReceivedMail")
            mail.tap()
            expectText(field,"018568")
            host.buttons["Clear"].tap()
            XCTAssertTrue(mail.waitForNonExistence(timeout:4))
        }
    }

    @MainActor func testAutomaticCodeSuggestion() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (host,_,tap) = try typingFixture("code")
        let field = host.textFields["sample"]
        let help = host.buttons["Verification code help"]
        let offer = host.buttons["Insert code ending in 21"]
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        func receive(_ text:String) async throws {
            try await actions["SuggestSignInCodeIntent"].makeIntent(message:text).run()
            XCTAssertEqual(host.state,.runningForeground)
            XCTAssertFalse(host.buttons["Switch for AutoFill"].exists)
        }
        guard help.waitForExistence(timeout:6) else { return XCTFail("Select Ducking before this test") }
        XCTAssertFalse(host.buttons["Paste verification code"].exists,"Test with Full Access off")
        if host.buttons["Discard code"].exists { host.buttons["Discard code"].tap() }
        captureScreen("IdleCode")
        help.tap()
        let hint = host.staticTexts["ducking.codeHintBar"]
        XCTAssertTrue(hint.waitForExistence(timeout:3))
        try await receive("Your Example sign-in code is 001 521. Never share it.")
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        XCTAssertFalse(hint.exists)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("IncomingCode")
        // A second automation must not silently replace the code, even if
        // the new offer would have the same visible suffix in VoiceOver.
        try await receive("OTP: 999921")
        offer.tap()
        expectText(field,"001521")
        host.buttons["Clear"].tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
        for text in ["001521","Order number: 001521","OTP: 001521 or 881221",
                     "Your tracking code is 120421. Never share it.",
                     "225138 is your promo code. Do not share it.",
                     "Security code: 001521\n@example.test #001521"] {
            try await receive(text)
        }
        XCTAssertFalse(host.buttons["Discard code"].waitForExistence(timeout:1))
        // The same action can receive messages from unrelated services.
        // Neither a sender name nor a contact list is an input.
        let second = host.buttons["Insert code ending in 27"]
        try await receive("613527 is your Sample Cloud code. Do not share it.")
        XCTAssertTrue(second.waitForExistence(timeout:4))
        expectText(field,"Write here")
        second.tap()
        expectText(field,"613527")
        host.buttons["Clear"].tap()
        XCTAssertTrue(second.waitForNonExistence(timeout:3))
        tap(74,684)
        expectText(field,"1")
        try await receive("OTP: 001521")
        XCTAssertFalse(offer.waitForExistence(timeout:1))
        expectText(field,"1")
        host.buttons["Clear"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        host.buttons["Discard code"].tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout:3))
    }

    @MainActor func testAutomaticEmailSuggestion() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let (host,_,_) = try typingFixture("punctuationcode")
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        let field = host.textFields["sample"]
        let offer = host.buttons["Insert code ending in 6B"]
        let existing = host.buttons["Insert code ending in 73"]
        let message = "Hello Taylor,\r\n\r\nEnter this code to verify your email address:\r\n\r\n00rT6B\r\nValid for 10 minutes.\r\nThanks,\r\nExample Mail"
        try await actions["OfferCodeIntent"].makeIntent(code:"023873").run()
        XCTAssertTrue(existing.waitForExistence(timeout:4))
        try await actions["SuggestSignInCodeIntent"].makeIntent(message:message).run()
        XCTAssertTrue(existing.exists)
        XCTAssertFalse(offer.exists)
        host.buttons["Discard code"].tap()
        XCTAssertTrue(existing.waitForNonExistence(timeout:4))
        let preview = message.replacingOccurrences(of:"Valid for",with:"This code will expire in")
        // A repeated code from a subject and body is one suggestion only
        // when they agree exactly, including letter case and leading zeros.
        let suggest = actions["SuggestSignInCodeIntent"]
        try await suggest.makeIntent(message:message).run()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        host.buttons["Discard code"].tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout:4))
        try await suggest.makeIntent(message:"Your login code is 00RT6B\r\n"+preview).run()
        XCTAssertFalse(host.buttons["Discard code"].waitForExistence(timeout:1))
        try await suggest.makeIntent(message:"Your login code is 00rT6B\r\n"+preview).run()
        XCTAssertTrue(offer.waitForExistence(timeout:4))
        XCTAssertEqual(host.state,.runningForeground)
        XCTAssertFalse(host.buttons["Switch for AutoFill"].exists || host.buttons["Show code on ABC"].exists)
        XCTAssertEqual(field.value as? String,"Write here")
        captureScreen("IncomingMail")
        offer.tap()
        expectText(field,"00rT6B")
        host.buttons["Clear"].tap()
        XCTAssertFalse(offer.waitForExistence(timeout:1))
    }

    @MainActor func testAutomationGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        try await IntentDefinitions(bundleIdentifier:bundle).intents["OpenDuckingAutoFill"].makeIntent().run()
        let guide = app.buttons["ducking.codeAutomation"]
        XCTAssertTrue(guide.waitForExistence(timeout:6))
        try reveal(guide,in:app)
        captureScreen("NewAutoFill")
        guide.tap()
        let picker = app.segmentedControls["ducking.automationSource"]
        let filter = app.descendants(matching:.any)["ducking.automationFilter"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:4))
        let prompt = app.staticTexts["ducking.templateText"].firstMatch
        let copy = app.buttons["ducking.copyTemplate"].firstMatch
        let mail = app.buttons["ducking.templateMail"].firstMatch
        let manual = app.buttons["Set up manually"].firstMatch
        func checkTemplate(_ expected:[String]) throws {
            try reveal(copy,in:app)
            XCTAssertTrue(prompt.exists)
            let text = prompt.label
            for phrase in expected + ["Suggest Sign-In Code","Message text","as a variable","Run immediately"] {
                XCTAssertTrue(text.contains(phrase),"Missing \(phrase)")
            }
            XCTAssertFalse(text.contains(where:{ $0.isNumber }))
            XCTAssertFalse(text.lowercased().contains("clipboard"))
            XCTAssertEqual(copy.label,"Copy template")
            copy.tap()
            XCTAssertEqual(copy.label,"Template copied")
        }
        func revealManual(expand:Bool = false) throws {
            try reveal(manual,in:app)
            if expand { manual.tap() }
            app.swipeUp()
            try reveal(filter,in:app)
        }
        func revealPicker() {
            for _ in 0..<4 {
                if picker.exists && picker.isHittable { return }
                app.swipeDown()
            }
        }
        captureScreen("TemplateDefault")
        try checkTemplate(["Messages and Gmail","Message contains","Notification’s Body"])
        XCTAssertTrue(mail.waitForExistence(timeout:3))
        mail.tap()
        app.buttons["Mail"].firstMatch.tap()
        try checkTemplate(["Messages and Mail","Message contains","Notification’s Body"])
        try revealManual(expand:true)
        let alertFilter = app.descendants(matching:.any)["ducking.alertFilter"].firstMatch
        let input = app.descendants(matching:.any)["ducking.automationInput"].firstMatch
        XCTAssertTrue(filter.label.contains("Messages") && filter.label.contains("Gmail"))
        XCTAssertTrue(alertFilter.label.contains("Message") && alertFilter.label.contains("code"))
        XCTAssertTrue(input.label.contains("Body"))
        captureScreen("AlertSetup")
        revealPicker()
        picker.buttons["Message"].tap()
        try checkTemplate(["any sender","Message contains","incoming message’s text"])
        XCTAssertFalse(mail.exists)
        try revealManual()
        XCTAssertTrue(filter.label.contains("Sender") && filter.label.contains("Message"))
        XCTAssertTrue(filter.label.contains("contains") && filter.label.contains("code"))
        XCTAssertFalse(alertFilter.exists)
        captureScreen("MessageSetup")
        revealPicker()
        picker.buttons["Email"].tap()
        try checkTemplate(["any sender","Subject contains","email’s Subject"])
        try revealManual()
        XCTAssertTrue(filter.label.contains("Sender") && filter.label.contains("Subject"))
        XCTAssertTrue(filter.label.contains("contains") && filter.label.contains("code"))
        captureScreen("EmailSetup")
        revealPicker()
        picker.buttons["Alerts"].tap()
        try checkTemplate(["Messages and Mail","Notification’s Body"])
        try revealManual()
        XCTAssertTrue(alertFilter.waitForExistence(timeout:2))
        revealPicker()
        if !app.buttons["ducking.automationDemo"].isHittable { app.swipeDown() }
        app.buttons["ducking.automationDemo"].tap()
        XCTAssertTrue(app.buttons["ducking.codeDemo"].waitForExistence(timeout:4))
        try await IntentDefinitions(bundleIdentifier:bundle).intents["OpenDuckingAutoFill"].makeIntent().run()
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:5))
        XCTAssertTrue(guide.waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["ducking.codeDemo"].exists)
    }

    @MainActor func testCodeReviewGuide() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let bundle = "com.yajasmalhotra.ducking"
        let app = XCUIApplication(bundleIdentifier:bundle)
        app.launch()
        let actions = IntentDefinitions(bundleIdentifier:bundle).intents
        try await actions["OpenDuckingAutoFill"].makeIntent().run()
        try showCodeGuide(app)
        let picker = app.segmentedControls["ducking.shortcutInput"]
        let labeled = picker.buttons["Labeled text"]
        try reveal(labeled,in:app)
        let title = app.staticTexts["ducking.shortcutAction"]
        try reveal(title,in:app)
        XCTAssertEqual(title.label,"Offer Verification Code")
        labeled.tap()
        XCTAssertTrue(app.staticTexts["Your verification code is 031459"].waitForExistence(timeout:3))
        XCTAssertEqual(title.label,"Review Verification Text")
        captureScreen("ReviewVerificationText")
        picker.buttons["Code only"].tap()
        XCTAssertEqual(title.label,"Offer Verification Code")
    }

    @MainActor func testInvalidReviewPreservesOffer() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"004379").run()
        for input in ["031459","Your verification code is 010234 or 014321","OTP: 031459\n@example.test #031459",
                      "Expired OTP: 031459","Your Mastercard security code is 1234"] {
            let intent = try actions["ReviewCodeIntent"].makeIntent(excerpt:input)
            do {
                try await intent.run()
                XCTFail("Invalid input reached the code handoff")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains(input))
            }
        }
        let (host,_,_) = try typingFixture("code")
        let offer = host.buttons["Insert code ending in 79"]
        XCTAssertTrue(offer.waitForExistence(timeout:5))
        offer.tap()
        expectText(host.textFields["sample"],"004379")
    }

    // AppIntentsTesting accepts the confirmation during run(). Check
    // that only the extracted token reaches the keyboard and only once.
    @MainActor func testReviewedCodeHandoff() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["ReviewCodeIntent"].makeIntent(excerpt:"Enter 031 459 to verify your phone number.\nValid for 5 minutes.\nNever share this OTP.").run()
        let (host,_,_) = try typingFixture("code")
        let offer = host.buttons["Insert code ending in 59"]
        XCTAssertTrue(offer.waitForExistence(timeout:5))
        let field = host.textFields["sample"]
        XCTAssertNotEqual(field.value as? String,"031459")
        offer.tap()
        expectText(field,"031459")
        host.buttons["Clear"].tap()
        XCTAssertFalse(offer.exists)
    }

    @MainActor func testShortcutCode() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires AppIntentsTesting") }
        let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
        try await actions["OfferCodeIntent"].makeIntent(code:"031459").run()
        let (app,_,tap) = try typingFixture("code")
        let field = app.textFields["sample"]
        guard !app.keys["1"].exists else { return XCTFail("Select Ducking before this test") }
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Code offer"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertNotEqual(field.value as? String,"031459")
        tap(125,634)
        expectText(field,"031459")
        app.buttons["Clear"].tap()
        tap(74,684)
        expectText(field,"1")
    }
    #endif

    func testNumbersAndPunctuation() throws {
        for scenario in ["punctuation","punctuationcode"] {
            let (app,enter,tap) = try typingFixture(scenario)
            let field = app.textFields["sample"]
            captureScreen(scenario)
            XCTAssertFalse(app.buttons["Keyboard tools"].exists)
            XCTAssertEqual(app.buttons["Verification code help"].exists,scenario == "punctuationcode")
            tap(25,684)
            tap(68,684)
            expectText(field,"12")
            tap(26,852) // ABC
            enter("teh ")
            expectText(field,"12teh ")
            tap(26,852) // 123
            tap(111,684)
            expectText(field,"12teh 3")
            app.terminate()
        }
    }

    func testNumericInputs() throws {
        for scenario in ["digits","code","decimal"] {
            let (app,_,tap) = try typingFixture(scenario)
            captureScreen("Pad" + scenario.capitalized)
            let field = app.textFields["sample"]
            for digit in 0...9 {
                let button = app.buttons[String(digit)].firstMatch
                XCTAssertTrue(button.exists,"Missing digit \(digit)")
                if button.exists { XCTAssertGreaterThanOrEqual(button.frame.height,44) }
            }
            tap(74,684)
            tap(220,684)
            tap(364,684)
            expectText(field,"123")
            if scenario == "decimal" { tap(74,852) }
            tap(220,852)
            let prefix = scenario == "decimal" ? "123." : "123"
            expectText(field,prefix+"0")
            tap(364,852)
            expectText(field,prefix)
            app.terminate()
        }
    }

    func testTextCode() throws {
        let (app,enter,_) = try typingFixture("textcode")
        enter("teh ")
        expectText(app.textFields["sample"],"teh ")
    }

    func testUppercaseCodeEditing() throws {
        let (app,enter,_) = try typingFixture("uppercode")
        let field = app.textFields["sample"]
        enter("tehig")
        expectText(field,"TEHIG")
        XCTAssertTrue(app.buttons["Verification code help"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Keyboard tools"].exists)
        let delete = app.coordinate(withNormalizedOffset:CGVector(dx:408.0/440,dy:797.0/956))
        delete.press(forDuration:1.1)
        expectText(field,"Write here")
        enter("idk")
        expectText(field,"IDK")
    }

    func testActionKeys() throws {
        let (app,enter,tap) = try typingFixture("search")
        enter("duck")
        tap(385,852)
        XCTAssertTrue(app.staticTexts["submitted"].waitForExistence(timeout:4))
        expectText(app.textFields["sample"],"duck",ignoreCase:true)
    }

    // Run on a disposable simulator with the stock English keyboard selected.
    // Exercise the same host traits as the extension tests below.
    @MainActor func testAppleAddressReference() throws {
        let app = XCUIApplication()
        for scenario in ["email","url","web"] {
            app.launchArguments = ["--field="+scenario]
            app.launch()
            guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
            XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
            guard app.keys.firstMatch.waitForExistence(timeout:3) else { throw XCTSkip("Requires Apple’s keyboard") }
            let tip = app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@", "sliding your finger")).firstMatch
            if tip.waitForExistence(timeout:1.5) { app.buttons["Continue"].tap() }
            let keys = app.keys.allElementsBoundByIndex.filter { $0.frame.midY > 820 && $0.frame.midY < 888 }
            let centers:[CGFloat]
            switch scenario {
            case "email": centers = [59,167,248,302]
            case "url": centers = [59,149,221,293]
            default: centers = [59,215,340]
            }
            for x in centers {
                XCTAssertTrue(keys.contains { abs($0.frame.midX-x) < 2 })
            }
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = "Stock" + scenario
            shot.lifetime = .keepAlways
            add(shot)
            guard let suffix = keys.first(where:{ $0.label == ".com" }) ??
                    keys.first(where:{ $0.label == "." || $0.label == "period" }) else {
                return XCTFail("No address ending key")
            }
            print("Holding " + scenario)
            suffix.press(forDuration:3)
            expectText(app.textFields["sample"],".com")
        }
    }

    // Same bottom-row centers as the stock reference at 440 pt. Exercise
    // the touch surface itself, including the hold and drag through the popup.
    @MainActor func testDomainKeys() throws {
        for (scenario,x) in [("email",302.0),("url",293.0),("web",340.0)] {
            let (app,enter,tap) = try typingFixture(scenario)
            let field = app.textFields["sample"]
            func point(_ x:Double,_ y:Double) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
            }
            func start() {
                if scenario == "email" { enter("sam"); tap(248,852) }
                enter("teh")
            }
            let prefix = scenario == "email" ? "sam@teh" : "teh"
            start()
            tap(x,852)
            expectText(field,prefix+(scenario == "url" ? ".com" : "."),ignoreCase:true)
            app.buttons["Clear"].tap()
            start()
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = "Ducking" + scenario
            shot.lifetime = .keepAlways
            add(shot)
            print("Holding " + scenario)
            point(x,852).press(forDuration:2.7)
            expectText(field,prefix+".com",ignoreCase:true)
            app.buttons["Clear"].tap()
            start()
            // Drag up to .org, one slot left of the highlighted .com.
            let org = scenario == "email" ? 191.0 : scenario == "url" ? 137.0 : 238.0
            point(x,852).press(forDuration:0.56,thenDragTo:point(org,795),
                               withVelocity:XCUIGestureVelocity(rawValue:480),thenHoldForDuration:0.1)
            expectText(field,prefix+".org",ignoreCase:true)
        }
    }

    @MainActor func testDomainRelease() throws {
        let (app,enter,tap) = try typingFixture("email")
        let field = app.textFields["sample"]
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
        }
        enter("a")
        tap(248,852)
        enter("teh")
        let velocity = XCUIGestureVelocity(rawValue:480)
        point(302,852).press(forDuration:0.55,thenDragTo:point(236,652),
                             withVelocity:velocity,thenHoldForDuration:0.1)
        expectText(field,"a@teh")
        // A period tap still works after a cancelled hold. Selecting
        // two positions left along the key row should finish with .net.
        tap(302,852)
        expectText(field,"a@teh.")
        print("Holding email")
        point(302,852).press(forDuration:2.7,thenDragTo:point(167,852),
                             withVelocity:velocity,thenHoldForDuration:0.1)
        expectText(field,"a@teh.net")
    }

    func testAddressActions() throws {
        let (app,enter,tap) = try typingFixture("email")
        let field = app.textFields["sample"]
        enter("duck")
        tap(262,852) // @
        enter("g")
        expectText(field,"duck@g")
        tap(155,634)
        expectText(field,"duck@gmail.com")
        tap(385,852)
        XCTAssertTrue(app.staticTexts["submitted"].waitForExistence(timeout:4))
    }

    func testWebActions() throws {
        let (app,enter,tap) = try typingFixture("url")
        let field = app.textFields["sample"]
        tap(96,634)
        expectText(field,"https://")
        enter("duck")
        tap(282,852)
        expectText(field,"https://duck.com")
    }

    func testEditedLetterSwap() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("exatc ")
        expectText(field,"Exact ")
        let delete = app.coordinate(withNormalizedOffset:CGVector(dx:408.0/440,dy:797.0/956))
        delete.press(forDuration:1.2)
        expectText(field,"Write here")
        enter("exatc")
        expectText(field,"Exatc")
        captureScreen("AfterErasingSwap")
        enter(" ")
        expectText(field,"Exact ")
        app.buttons["Clear"].tap()
        enter("exatcx")
        tap(408,797)
        expectText(field,"Exatc")
        enter(" ")
        expectText(field,"Exact ")
        tap(408,797)
        expectText(field,"Exatc")
        enter(" ")
        expectText(field,"Exatc ")
        for pick in 1...2 {
            app.buttons["Clear"].tap()
            enter("exatc")
            tap(220,634)
            expectText(field,"Exact ")
            app.buttons["Clear"].tap()
            enter("exatc ")
            expectText(field,pick == 2 ? "Exact " : "Exatc ")
        }
    }

    func testHighlightedRepeats() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("to checj ")
        expectText(field,"to check ",ignoreCase:true)
        tap(408,797)
        expectText(field,"to checj",ignoreCase:true)
        enter(" ")
        expectText(field,"to checj ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("the corect ")
        expectText(field,"the correct ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("is familliar")
        expectText(field,"is familliar",ignoreCase:true)
        tap(83,852)  // Emoji
        tap(23,684)  // First emoji in the picker
        expectText(field,"is familiar😂",ignoreCase:true)
        tap(83,852)  // Delete in the emoji panel
        expectText(field,"is familliar",ignoreCase:true)
        tap(23,684)
        expectText(field,"is familliar😂",ignoreCase:true)
        tap(30,852)  // ABC
    }

    func testHighlightedContext() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("is expexted ")
        expectText(field,"is expected ",ignoreCase:true)
        tap(408,797)
        expectText(field,"is expexted",ignoreCase:true)
        enter(" ")
        expectText(field,"is expexted ",ignoreCase:true)
    }

    func testSingleKeySubstitutions() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("the securitt ")
        expectText(field,"the security ",ignoreCase:true)
        tap(408,797)
        expectText(field,"the securitt",ignoreCase:true)
        enter(" ")
        expectText(field,"the securitt ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("will pribably ")
        expectText(field,"will probably ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("intetesting ")
        expectText(field,"Interesting ")
        app.buttons["Clear"].tap()
        enter("as orobably")
        expectText(field,"as orobably",ignoreCase:true)
        enter(" ")
        expectText(field,"as orobably ",ignoreCase:true)
    }

    func testPrintedOmission() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("am suprised ")
        expectText(field,"am surprised ",ignoreCase:true)
        tap(408,797)
        expectText(field,"am suprised",ignoreCase:true)
        enter(" ")
        expectText(field,"am suprised ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("come immediatly")
        tap(70,634)
        expectText(field,"come immediatly ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("come immediatly ")
        expectText(field,"come immediatly ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("the retuning ")
        expectText(field,"the retuning ",ignoreCase:true)
    }

    func testMissingKeyRepair() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("be competitve ")
        expectText(field,"be competitive ",ignoreCase:true)
        tap(408,797)
        expectText(field,"be competitve",ignoreCase:true)
        enter(" ")
        expectText(field,"be competitve ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("law enforcment ")
        expectText(field,"law enforcement ",ignoreCase:true)
        app.buttons["Clear"].tap()
        // Both region and religion are plausible.
        enter("the reigion ")
        expectText(field,"the reigion ",ignoreCase:true)
    }

    func testNeighboringKeyRepair() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hopefylly ")
        expectText(field,"Hopefully ")
        tap(408,797)
        expectText(field,"Hopefylly")
        enter(" ")
        expectText(field,"Hopefylly ")
        app.buttons["Clear"].tap()
        enter("were expecred ")
        expectText(field,"were expected ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("were expecred")
        tap(70,634)
        expectText(field,"were expecred ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("were expecred ")
        expectText(field,"were expecred ",ignoreCase:true)
        app.buttons["Clear"].tap()
        // With "the", the existing context model already supplies
        // "movement". Keep that repair and reject a competing plural.
        enter("the movemdnt ")
        expectText(field,"the movement ",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("the purpoees ")
        expectText(field,"the purpoees ",ignoreCase:true)
    }

    func testRepeatedRepair() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        for _ in 0..<2 {
            enter("in fuschia")
            tap(220,634)
            expectText(field,"in fuchsia ",ignoreCase:true)
            app.buttons["Clear"].tap()
        }
        enter("in fuschia ")
        expectText(field,"in fuchsia ",ignoreCase:true)
        tap(408,797)
        expectText(field,"in fuschia",ignoreCase:true)
        app.buttons["Clear"].tap()
        enter("in fuschia ")
        expectText(field,"in fuschia ",ignoreCase:true)
    }

    func testSystemSpellingAgreement() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("tommorow ")
        expectText(field,"Tomorrow ")
        tap(408,797)
        expectText(field,"Tommorow")
        enter(" ")
        expectText(field,"Tommorow ")
        app.buttons["Clear"].tap()
        enter("please seperate ")
        expectText(field,"please separate ",ignoreCase:true)
        tap(408,797)
        expectText(field,"please seperate",ignoreCase:true)
    }

    func testDoubleConsonants() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("diffferent ")
        expectText(field,"Different ")
        tap(408,797)
        expectText(field,"Diffferent")
        enter(" ")
        expectText(field,"Diffferent ")
        app.buttons["Clear"].tap()
        enter("was suposed ")
        expectText(field,"was supposed ",ignoreCase:true)
        tap(408,797)
        expectText(field,"was suposed",ignoreCase:true)
    }

    func testEndpointRepairs() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hcildrren ")
        expectText(field,"Children ")
        tap(408,797)
        expectText(field,"Hcildrren")
        enter(" ")
        expectText(field,"Hcildrren ")
        app.buttons["Clear"].tap()
        enter("and bloockign ")
        expectText(field,"and blocking ",ignoreCase:true)
        tap(408,797)
        expectText(field,"and bloockign",ignoreCase:true)
    }

    func testAutomaticInitial() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        // Undo persists a case-insensitive veto across host launches.
        // Use a different spelling from the mid-sentence typing test.
        enter("confidebxe")
        expectText(field,"Confidebxe")
        enter(" ")
        expectText(field,"Confidence ")
        tap(408,797)
        expectText(field,"Confidebxe")
        enter(" ")
        expectText(field,"Confidebxe ")
    }

    // Run on a fresh fixture. Undo teaches a persistent rejection of this repair.
    func testCompoundTyping() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("new tehcnolpgy ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"new technology ")
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"new tehcnolpgy")
        enter(" ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"new tehcnolpgy ")
        app.buttons["Clear"].tap()
        enter("the artjsst ")
        XCTAssertEqual((field.value as? String)?.lowercased(),"the artjsst ")
    }

    func testTypedRepairs() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        func check(_ expected:String, line:UInt = #line) {
            let value = (field.value as? String)?.lowercased().replacingOccurrences(of:"’",with:"'")
            XCTAssertEqual(value,expected,line:line)
        }
        enter("i didnt ")
        check("i didn't ")
        tap(408,797)
        check("i didnt")
        enter(" ")
        check("i didnt ")
        enter("ig idk ")
        check("i didnt ig idk ")
        app.buttons["Clear"].tap()
        enter("it flpwedd ")
        check("it flowed ")
        tap(408,797)
        check("it flpwedd")
        app.buttons["Clear"].tap()
        enter("oct is neatest tonigjt ")
        check("oct is neatest tonight ")
        tap(408,797)
        check("oct is neatest tonigjt")
    }

    func testConfirmNewName() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        let field = app.textFields["sample"]
        let keys = [(418.0,684.0),(46,740),(198,684),(176,797),(263,740),
                    (418,684),(328,684),(394,740),(373,684),(198,684)]
        for (x,y) in keys { tap(x,y) }
        XCTAssertEqual((field.value as? String)?.lowercased(),"patchpilot")
        tap(70,634) // Keep the exact spelling, with no prior rejected swipe.
        XCTAssertEqual((field.value as? String)?.lowercased(),"patchpilot ")
        for (x,y) in keys.prefix(3) { tap(x,y) }
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Typed name completion"
        shot.lifetime = .keepAlways
        add(shot)
        tap(408,797)
        XCTAssertEqual((field.value as? String)?.lowercased(),"patchpilot pa")
        let afterDelete = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        afterDelete.name = "Spacing after delete"
        afterDelete.lifetime = .keepAlways
        add(afterDelete)
        tap(198,684)
        tap(198,634)
        XCTAssertEqual((field.value as? String)?.lowercased(),"patchpilot patchpilot ")
    }

    private func slideFromNumbers(_ app:XCUIApplication, to x:Double,_ y:Double, from start:Double = 30) {
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
        }
        point(start,852).press(forDuration:0.08,thenDragTo:point(x,y),
            withVelocity:XCUIGestureVelocity(rawValue:620),thenHoldForDuration:0.10)
    }

    @MainActor func testAppleSymbolReference() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        guard app.keys.firstMatch.waitForExistence(timeout:3) else { throw XCTSkip("Requires Apple’s keyboard") }
        let tip = app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@", "sliding your finger")).firstMatch
        if tip.waitForExistence(timeout:1.5) { app.buttons["Continue"].tap() }
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        slideFromNumbers(app,to:156,684)
        tap(24,684)
        expectText(app.textFields["sample"],"4q")
        tap(30,852)
        captureScreen("AppleDigits")
        tap(34,797)
        captureScreen("AppleAlt")
    }

    @MainActor func testSymbolDrag() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        slideFromNumbers(app,to:156,684)
        enter("q")
        expectText(field,"4q")
        captureScreen("DuckingSlide")
        slideFromNumbers(app,to:370,740)
        slideFromNumbers(app,to:219,797)
        enter("p")
        expectText(field,"4q@?p",ignoreCase:true)
        // Sliding onto #+= or Delete must never switch panels or erase.
        slideFromNumbers(app,to:30,797)
        enter("a")
        expectText(field,"4q@?pa",ignoreCase:true)
        slideFromNumbers(app,to:409,797)
        enter("s")
        expectText(field,"4q@?pas",ignoreCase:true)
    }

    @MainActor func testSymbolRows() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        tap(30,852)
        captureScreen("DuckingDigits")
        tap(24,740)
        tap(415,740)
        for x in [99.0,159,220,281,341] { tap(x,797) }
        expectText(field,"-\".,?!'")
        tap(34,797)
        captureScreen("DuckingAlt")
        tap(24,740)
        tap(415,740)
        tap(220,797)
        tap(30,852)
        enter("a")
        expectText(field,"-\".,?!'_•?a",ignoreCase:true)
    }

    @MainActor func testNumbersMenu() throws {
        let (app,_,_) = try typingFixture()
        app.coordinate(withNormalizedOffset:CGVector(dx:30.0/440,dy:852.0/956)).press(forDuration:1.1)
        XCTAssertTrue(app.descendants(matching:.any)["Reset touch learning"].firstMatch.waitForExistence(timeout:3))
    }

    // No settling delays between switching a panel and using it.
    func testKeyboardModes() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        func check(_ text:String) {
            XCTAssertEqual((field.value as? String)?.lowercased(),text)
        }
        tap(30,852) // 123
        tap(24,684)
        tap(34,797) // #+=
        tap(24,684)
        check("1[")
        tap(34,797) // 123
        tap(416,684)
        enter(" g") // Space returns to letters
        check("1[0 g")
        tap(83,852) // emoji
        tap(41,684) // near the trailing edge of the first emoji
        check("1[0 g😂")
        tap(83,852) // Delete
        check("1[0 g")
        tap(418,631) // tools over emoji
        tap(34,631) // back
        tap(23,684)
        tap(30,852) // ABC
        enter("o")
        check("1[0 g😂o")
        tap(418,631) // tools over letters
        tap(406,631) // pin
        tap(34,631) // back
        tap(34,631) // keyboard
        enter("k")
        check("1[0 g😂ok")
    }

    func testEmojiColumns() throws {
        let (app,_,tap) = try typingFixture()
        let field = app.textFields["sample"]
        tap(83,852)
        tap(399,684) // left edge of the tenth full column
        XCTAssertEqual(field.value as? String,"🫡")
        func point(_ x:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:740/956.0))
        }
        point(365).press(forDuration:0.06,thenDragTo:point(74),
                         withVelocity:XCUIGestureVelocity(rawValue:720),thenHoldForDuration:0.2)
        RunLoop.current.run(until:Date().addingTimeInterval(0.45))
        tap(6,684)
        let value = field.value as? String
        XCTAssertEqual(value?.count,2)
        XCTAssertNotEqual(value?.last,"😂")
        tap(30,852)
        tap(24,684)
        XCTAssertEqual((field.value as? String)?.lowercased().last,"q")
    }

    func testToolsHeader() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else {
            throw XCTSkip("Requires a 440 × 956 point portrait iPhone")
        }
        let field = app.textFields["sample"]
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        func capture(_ name:String) {
            let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        // Verify the extension has actually navigated, even if the host is idle.
        func header(_ x:Double, showing button:String, capture name:String) {
            tap(x,631)
            XCTAssertTrue(app.buttons[button].firstMatch.waitForExistence(timeout:4),name)
            capture(name)
        }
        tap(220,740) // G
        header(418,showing:"Choose shortcut",capture:"Tools header")
        header(390,showing:"Automatic",capture:"Pin a shortcut") // left edge of Pin
        header(50,showing:"Choose shortcut",capture:"Returned to tools")
        header(406,showing:"Automatic",capture:"Pin again")
        header(390,showing:"Choose shortcut",capture:"After cancel")
        header(50,showing:"Keyboard tools",capture:"Returned to keyboard")
        tap(373,684)
        XCTAssertEqual((field.value as? String)?.lowercased(),"go")
    }

    // Use the clean test profile without a provider key or saved searches.
    func testGIFSetup() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        func tap(_ x:Double,_ y:Double) {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
            RunLoop.current.run(until:Date().addingTimeInterval(0.4))
        }
        tap(220,740)
        tap(418,633)
        tap(356,631)
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "GIF setup"
        shot.lifetime = .keepAlways
        add(shot)
        tap(32,631)
        tap(34,631)
        tap(373,684)
        XCTAssertEqual((app.textFields["sample"].value as? String)?.lowercased(),"go")
    }

    #if targetEnvironment(simulator)
    // Only on a fresh, disposable simulator. No network request or real key.
    @MainActor func testAgentProviders() throws {
        guard ProcessInfo.processInfo.environment["DUCKING_AGENT_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a disposable simulator with an empty Keychain")
        }
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        func settings() throws {
            app.launch()
            let customize = app.buttons["Personalize keyboard"]
            guard customize.waitForExistence(timeout:8) else { throw XCTSkip("Finish setup first") }
            customize.tap()
            let link = app.buttons["AI agent"]
            try reveal(link,in:app)
            link.tap()
            XCTAssertTrue(app.secureTextFields["agentKey"].waitForExistence(timeout:5))
        }
        let picker = app.descendants(matching:.any)["agentProvider"].firstMatch
        let model = app.textFields["agentModel"]
        let key = app.secureTextFields["agentKey"]
        let save = app.buttons["Save connection"]
        let remove = app.buttons["Remove connection"]
        let use = app.buttons["Use for Ask"]
        func choose(_ name:String,modelID:String) throws {
            if !picker.isHittable { app.swipeDown() }
            picker.tap()
            let item = app.buttons[name].firstMatch
            guard item.waitForExistence(timeout:4) else {
                captureScreen("ProviderMenu")
                throw NSError(domain:"Missing "+name,code:1)
            }
            item.tap()
            expectText(model,modelID)
        }
        func connect() throws {
            guard save.exists && !remove.exists else { throw XCTSkip("Never overwrite a saved connection") }
            XCTAssertFalse(save.isEnabled)
            key.tap()
            key.typeText("fixtureonly")
            save.tap()
            XCTAssertTrue(remove.waitForExistence(timeout:4))
            XCTAssertFalse(use.exists)
        }
        func disconnect() throws {
            try reveal(remove,in:app)
            remove.tap()
            app.buttons["Remove key"].tap()
            XCTAssertTrue(save.waitForExistence(timeout:4))
            XCTAssertFalse(save.isEnabled)
        }
        try settings()
        captureScreen("Providers")
        guard save.exists && !remove.exists else { throw XCTSkip("Use an empty fixture") }
        key.tap()
        key.typeText("unsaved")
        XCTAssertTrue(save.isEnabled)
        try choose("Claude",modelID:"claude-haiku-5-5")
        try connect()
        captureScreen("ProviderSaved")
        try choose("Gemini",modelID:"gemini-3.1-flash-lite")
        try connect()
        try choose("Claude",modelID:"claude-haiku-5-5")
        XCTAssertTrue(use.waitForExistence(timeout:4))
        use.tap()
        app.terminate()
        try settings()
        XCTAssertEqual(model.value as? String,"claude-haiku-5-5")
        XCTAssertFalse(use.exists)
        try disconnect()
        try choose("Gemini",modelID:"gemini-3.1-flash-lite")
        XCTAssertTrue(use.waitForExistence(timeout:4))
        captureScreen("OnlyGemini")
        try disconnect()
    }
    #endif

    @MainActor func testWritingSearch() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hi")
        func press(_ title:String) throws {
            let item = app.buttons[title].firstMatch
            guard item.waitForExistence(timeout:4) else {
                captureScreen("SearchMissing")
                throw NSError(domain:"Missing "+title,code:1)
            }
            item.tap()
        }
        try press("Keyboard tools")
        try press("Search tools")
        try press("Search commands")
        enter("reply")
        let preview = app.buttons["Preview Replies"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout:4))
        XCTAssertGreaterThanOrEqual(preview.frame.height,44)
        captureScreen("InlineReply")
        tap(388,850)
        XCTAssertTrue(app.buttons["Replies"].firstMatch.waitForExistence(timeout:4))
        let maps = app.buttons["Insert Maps link"].firstMatch
        XCTAssertFalse(maps.exists)
        XCTAssertFalse(app.buttons["Insert web search link"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Online lookups need Full Access."].exists)
        captureScreen("ReplySearch")
        let more = app.buttons.matching(NSPredicate(format:"label IN %@",["Search links","Links and lookups"])).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout:4))
        more.tap()
        XCTAssertTrue(maps.waitForExistence(timeout:4))
        more.tap()
        XCTAssertTrue(maps.waitForNonExistence(timeout:4))
        try press("Replies")
        try press("Back to tools")
        XCTAssertTrue(app.buttons["Clear search"].firstMatch.waitForExistence(timeout:3))
        XCTAssertTrue(app.buttons["Replies"].firstMatch.exists)
        captureScreen("RestoredSearch")
        try press("Search commands")
        XCTAssertTrue(app.buttons["Clear tool search"].firstMatch.waitForExistence(timeout:3))
        try press("Clear tool search")
        enter("translate")
        captureScreen("InlineTranslation")
        try press("Preview Translate to English")
        try press("Back to tools")
        XCTAssertTrue(app.buttons["Translate to English"].firstMatch.waitForExistence(timeout:4))
        XCTAssertFalse(maps.exists)
        try press("Search commands")
        try press("Clear tool search")
        enter("tone")
        XCTAssertFalse(app.buttons["Preview Friendly"].exists)
        XCTAssertFalse(app.buttons["Preview Professional"].exists)
        tap(388,850)
        XCTAssertTrue(app.buttons["Friendly"].waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["Professional"].exists)
        captureScreen("ToneSearch")
        try press("Back to keyboard")
        expectText(field,"hi",ignoreCase:true)
        try press("Keyboard tools")
        try press("Search tools")
        XCTAssertTrue(app.buttons["Search commands"].firstMatch.waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Clear search"].firstMatch.exists)
        try press("Back to keyboard")
    }

    @MainActor func testPaletteAndHand() throws {
        let (app,enter,_) = try typingFixture()
        let restore = app.buttons["Full width keyboard"].firstMatch
        if restore.exists { restore.tap(); XCTAssertTrue(restore.waitForNonExistence(timeout:3)) }
        enter("hi")
        func press(_ title:String) throws {
            let button = app.buttons[title].firstMatch
            guard button.waitForExistence(timeout:4) else {
                captureScreen("MissingPalette")
                throw NSError(domain:"Missing "+title,code:1)
            }
            button.tap()
        }
        try press("Keyboard tools")
        try press("Search tools")
        XCTAssertTrue(app.buttons["Left hand"].firstMatch.waitForExistence(timeout:4))
        captureScreen("Palette")
        try press("Search commands")
        try press("Back to commands")
        try press("Left hand")
        let expand = app.buttons["Full width keyboard"].firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout:4))
        XCTAssertGreaterThan(expand.frame.midX,350)
        captureScreen("LeftHand")
        try press("Full width keyboard")
        XCTAssertTrue(expand.waitForNonExistence(timeout:3))
        try press("Keyboard tools")
        try press("Search tools")
        try press("Right hand")
        XCTAssertTrue(expand.waitForExistence(timeout:4))
        XCTAssertLessThan(expand.frame.midX,90)
        try press("Full width keyboard")
        XCTAssertTrue(expand.waitForNonExistence(timeout:3))
        enter("g")
        expectText(app.textFields["sample"],"hig",ignoreCase:true)
    }

    @MainActor func testWritingPreferences() throws {
        let app = try launchPractice()
        let dismiss = app.buttons["Dismiss keyboard"]
        XCTAssertTrue(dismiss.waitForExistence(timeout:6))
        dismiss.tap()
        app.buttons["Personalize keyboard"].tap()
        let link = app.buttons["Writing & shortcuts"]
        try reveal(link,in:app)
        link.tap()
        XCTAssertTrue(app.navigationBars["Writing & shortcuts"].waitForExistence(timeout:5))
        captureScreen("WritingPreferences")
        XCTAssertTrue(app.buttons["Save"].firstMatch.isEnabled)
    }

    @MainActor func testQuickFixPin() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hello")
        func press(_ name:String) throws {
            let button = app.buttons[name].firstMatch
            guard button.waitForExistence(timeout:5) else {
                captureScreen("MissingQuickFix")
                throw NSError(domain:"Missing "+name,code:1)
            }
            button.tap()
        }
        try press("Keyboard tools")
        try press("Choose shortcut")
        XCTAssertTrue(app.buttons["Automatic"].firstMatch.waitForExistence(timeout:4))
        captureScreen("Shortcuts")
        try press("Quick Fix")
        try press("Back to keyboard")
        try press("Quick Fix")
        try press("Cancel review")
        expectText(field,"hello",ignoreCase:true)
        try press("Keyboard tools")
        try press("Choose shortcut")
        try press("Automatic")
        try press("Back to keyboard")
    }

    // Fresh keyboard profile with no snippets and Full Access off.
    @MainActor func testToolGuidance() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        enter("go")
        expectText(field,"go",ignoreCase:true)
        let tools = app.buttons["Keyboard tools"].firstMatch
        let initial = tools.frame
        tools.tap()
        func press(_ name:String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout:3),name)
            button.tap()
        }
        press("Snippets")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "No saved snippets")).firstMatch.waitForExistence(timeout:3))
        captureScreen("EmptySnippets")
        press("Back to tools")
        press("Paste")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Paste without Full Access")).firstMatch.waitForExistence(timeout:3))
        captureScreen("PasteHelp")
        press("Back to keyboard")
        XCTAssertTrue(tools.waitForExistence(timeout:3))
        XCTAssertEqual(tools.frame,initial)
        expectText(field,"go",ignoreCase:true)
    }

    // Use a clean fixture with Full Access off. No provider keys are needed.
    @MainActor func testWritingSetupHint() throws {
        let (app,enter,_) = try typingFixture()
        enter("hi")
        app.buttons["Keyboard tools"].firstMatch.tap()
        app.buttons["Ask your agent"].firstMatch.tap()
        let hint = app.staticTexts["ducking.writingSetupHint"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout:4))
        XCTAssertTrue(hint.label.contains("Open Ducking writing setup"))
        captureScreen("WritingSetupHint")
        app.buttons["Back to tools"].firstMatch.tap()
        app.buttons["Back to keyboard"].firstMatch.tap()
        expectText(app.textFields["sample"],"hi",ignoreCase:true)
    }

    // Exercise the real keyboard and text proxy. No provider or language
    // model is needed for the local punctuation action.
    @MainActor func testWriteLastSentence() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        let replace = app.buttons["Replace sentence"]
        func preview(_ text:String) throws {
            app.buttons["Keyboard tools"].firstMatch.tap()
            let write = app.buttons["Write last sentence"]
            guard write.waitForExistence(timeout:4) else {
                captureScreen("NoSentenceAction")
                throw NSError(domain:"Missing sentence action",code:1)
            }
            write.tap()
            let finish = app.buttons.matching(NSPredicate(format:"label IN %@",["Finish sentence","Finish sentence on device"])).firstMatch
            guard finish.waitForExistence(timeout:4) else {
                captureScreen("MissingFinish")
                throw NSError(domain:"Unable to finish a sentence",code:1)
            }
            XCTAssertTrue(app.staticTexts[text].firstMatch.exists)
            captureScreen("SentenceSource")
            finish.tap()
            guard replace.waitForExistence(timeout:4) else {
                captureScreen("MissingSentencePreview")
                throw NSError(domain:"Missing replacement",code:1)
            }
        }
        enter("hello")
        try preview("Hello")
        expectText(field,"Hello")
        replace.tap()
        expectText(field,"Hello.")
        enter(" how are you")
        expectText(field,"Hello. How are you")
        try preview("How are you")
        XCTAssertTrue(app.staticTexts["Original"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["How are you"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Suggestion"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["How are you?"].firstMatch.exists)
        captureScreen("SentencePreview")
        expectText(field,"Hello. How are you")
        replace.tap()
        expectText(field,"Hello. How are you?")
        tap(408,797)
        expectText(field,"Hello. How are you")
        try preview("How are you")
        app.buttons["Clear"].tap()
        if replace.exists { replace.tap() }
        expectText(field,"Write here")
    }

    @MainActor func testDeviceSentence() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("please let me know if you can come")
        let original = "Please let me know if you can come"
        expectText(field,original)
        app.buttons["Keyboard tools"].firstMatch.tap()
        let write = app.buttons["Write last sentence"]
        guard write.waitForExistence(timeout:4) else { return XCTFail("Missing Write") }
        write.tap()
        guard app.staticTexts["On device"].firstMatch.waitForExistence(timeout:4) else {
            throw XCTSkip("Requires an available on-device model and no active provider")
        }
        let shorten = app.buttons["Shorten"].firstMatch
        XCTAssertTrue(shorten.waitForExistence(timeout:4))
        shorten.tap()
        let replace = app.buttons["Replace sentence"]
        guard replace.waitForExistence(timeout:25) else {
            captureScreen("DeviceSentenceResult")
            return XCTFail("No shorter version available")
        }
        expectText(field,original)
        captureScreen("DeviceSentencePreview")
        replace.tap()
        XCTAssertTrue(replace.waitForNonExistence(timeout:4))
        let edited = field.value as? String ?? ""
        XCTAssertFalse(edited.isEmpty || edited == original || edited == "Write here")
        XCTAssertLessThan(edited.count,original.count)
        XCTAssertFalse(edited.lowercased().contains("i can"),"Shorten answered the invitation")
        XCTAssertTrue(edited.contains("?") || edited.lowercased().contains("let me know") ||
                      edited.lowercased().contains("confirm") || edited.lowercased().contains("rsvp"),
                      "Shorten lost the request")
        tap(408,797)
        expectText(field,original)
    }

    @MainActor func testDeviceWriting() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hello")
        field.coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.5)).doubleTap()
        app.buttons["Keyboard tools"].firstMatch.tap()
        app.buttons["Edit selection"].firstMatch.tap()
        guard app.staticTexts["On device"].firstMatch.waitForExistence(timeout:4) else {
            captureScreen("DeviceWritingUnavailable")
            throw XCTSkip("Requires an available on-device model and no active provider")
        }
        captureScreen("LocalCommands")
        XCTAssertFalse(app.buttons["To English"].exists)
        let action = app.buttons["Friendly"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout:4))
        action.tap()
        let replace = app.buttons["Replace selection"].firstMatch
        guard replace.waitForExistence(timeout:25) else {
            captureScreen("MissingRewrite")
            return XCTFail("No rewrite available")
        }
        expectText(field,"hello",ignoreCase:true)
        captureScreen("DeviceWritingPreview")
        replace.tap()
        XCTAssertTrue(replace.waitForNonExistence(timeout:4))
        XCTAssertNotEqual((field.value as? String)?.lowercased(),"hello")
    }

    #if targetEnvironment(simulator)
    @MainActor func testSelectedMiddleWord() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("top reciever is")
        expectText(field,"Top reciever is")
        field.coordinate(withNormalizedOffset:CGVector(dx:0.17,dy:0.5)).doubleTap()
        let button = app.buttons["Replace with receiver"].firstMatch
        guard button.waitForExistence(timeout:4) else {
            captureScreen("MissingMiddleCorrection")
            return XCTFail("No correction for selected reciever")
        }
        captureScreen("MiddleCorrection")
        button.tap()
        expectText(field,"Top receiver is")
        tap(408,797)
        expectText(field,"Top reciever is")
    }

    @MainActor func testSelectedSpelling() throws {
        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("exatc")
        expectText(field,"Exatc")
        field.coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.5)).doubleTap()
        let replace = app.buttons["Replace with Exact"].firstMatch
        guard replace.waitForExistence(timeout:4) else {
            captureScreen("MissingSelectedSpelling")
            return XCTFail("No correction for selected Exatc")
        }
        expectText(field,"Exatc")
        captureScreen("SelectedSpelling")
        app.buttons["Selection actions"].firstMatch.tap()
        let spelling = app.buttons["Spelling suggestions"].firstMatch
        XCTAssertTrue(spelling.waitForExistence(timeout:4))
        for name in ["Case","Format","Write"] {
            XCTAssertTrue(app.buttons[name].firstMatch.isHittable,name)
        }
        XCTAssertFalse(replace.exists)
        expectText(field,"Exatc")
        captureScreen("SelectedSpellingActions")
        spelling.tap()
        XCTAssertTrue(replace.waitForExistence(timeout:4))
        expectText(field,"Exatc")
        replace.tap()
        expectText(field,"Exact")
        tap(408,797)
        expectText(field,"Exatc")
    }
    #endif

    @MainActor func testSelectedFormatting() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        enter("hello")
        expectText(field,"Hello")
        field.coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.5)).doubleTap()
        let format = app.buttons["Format"].firstMatch
        XCTAssertTrue(format.waitForExistence(timeout:4))
        for name in ["Case","Write","Keyboard tools"] {
            XCTAssertTrue(app.buttons[name].firstMatch.isHittable,name)
        }
        captureScreen("SelectionActions")
        format.tap()
        let bullets = app.buttons["Bullet list"].firstMatch
        XCTAssertTrue(bullets.waitForExistence(timeout:4))
        bullets.tap()
        expectText(field,"Hello")
        let replace = app.buttons["Replace selection"].firstMatch
        XCTAssertTrue(replace.waitForExistence(timeout:4))
        captureScreen("FormatPreview")
        replace.tap()
        expectText(field,"• Hello")
        XCTAssertTrue(replace.waitForNonExistence(timeout:4))
        XCTAssertFalse(format.exists)
        enter("x")
        expectText(field,"• Hellox")
    }

    @MainActor func testChangeCase() throws {
        let (app,enter,_) = try typingFixture()
        let field = app.textFields["sample"]
        let tools = app.buttons["Keyboard tools"].firstMatch
        enter("hello")
        expectText(field,"hello",ignoreCase:true)
        func select() throws {
            field.coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.5)).doubleTap()
            tools.tap()
            let change = app.buttons["Change case"].firstMatch
            guard change.waitForExistence(timeout:4) else {
                captureScreen("CaseMissing")
                throw NSError(domain:"No local case tool",code:1)
            }
            change.tap()
        }
        try select()
        for name in ["UPPERCASE","lowercase","Capitalize Words","Sentence case"] {
            XCTAssertTrue(app.buttons[name].firstMatch.isHittable,name)
        }
        captureScreen("CasePreview")
        app.buttons["Back to keyboard"].firstMatch.tap()
        expectText(field,"Hello")
        try select()
        app.buttons["UPPERCASE"].firstMatch.tap()
        expectText(field,"HELLO")
        try select()
        app.buttons["lowercase"].firstMatch.tap()
        expectText(field,"hello")
    }

    // Use an empty disposable simulator. Never replace an existing key or
    // submit a question from this test. Transport is tested with URLProtocol.
    func testAgentConnection() throws {
        #if targetEnvironment(simulator)
        let duck = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        func settings() throws {
            duck.launch()
            let customize = duck.buttons["Personalize keyboard"]
            guard customize.waitForExistence(timeout:8) else { throw XCTSkip("Finish setup first") }
            customize.tap()
            let link = duck.buttons["AI agent"]
            XCTAssertTrue(link.waitForExistence(timeout:5))
            if !link.isHittable { duck.swipeUp() }
            link.tap()
            XCTAssertTrue(duck.secureTextFields["agentKey"].waitForExistence(timeout:5))
        }
        try settings()
        let save = duck.buttons["Save connection"]
        guard save.exists && !duck.buttons["Remove connection"].exists else { throw XCTSkip("Use a clean Keychain") }
        let key = duck.secureTextFields["agentKey"]
        key.tap()
        key.typeText("testonly")
        save.tap()
        let remove = duck.buttons["Remove connection"]
        guard remove.waitForExistence(timeout:4) else {
            return XCTFail("Could not save test key. \(duck.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        duck.terminate()

        let (app,enter,tap) = try typingFixture()
        let field = app.textFields["sample"]
        enter("go")
        func header(_ x:Double) {
            tap(x,631)
            RunLoop.current.run(until:Date().addingTimeInterval(0.45))
        }
        header(418)
        header(85)
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Agent panel"
        shot.lifetime = .keepAlways
        add(shot)
        enter("hi")
        expectText(field,"go",ignoreCase:true)
        header(30)
        header(32)
        enter("t")
        expectText(field,"got",ignoreCase:true)
        app.terminate()

        try settings()
        XCTAssertTrue(remove.waitForExistence(timeout:4))
        remove.tap()
        duck.buttons["Remove key"].tap()
        XCTAssertTrue(save.waitForExistence(timeout:4))
        XCTAssertFalse(save.isEnabled)
        #else
        throw XCTSkip("Simulator-only Keychain fixture")
        #endif
    }

    #if targetEnvironment(simulator)
    #if compiler(>=6.4)
    // Run with Ducking enabled on a disposable iPhone Duo. Measure the
    // installed extension first, then replay its taps in the welcome view.
    @MainActor func testDuoCalibration() throws {
        guard #available(iOS 27.1,*), let hinge = XCUIDevice.shared.hinge else {
            throw XCTSkip("Requires the iPhone Duo simulator")
        }
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        let original = hinge.angle
        defer { hinge.angle = original }
        hinge.angle = 0
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        app.buttons["ducking.skipCalibration"].tap()
        app.buttons["ducking.openPractice"].tap()
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        for _ in 0..<3 {
            if ready.waitForExistence(timeout:4) { break }
            let intro = app.buttons["Continue"].firstMatch
            if intro.exists { intro.tap() }
            let globe = app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Next keyboard","Next Keyboard"])).firstMatch
            if globe.exists { globe.tap() }
        }
        guard ready.waitForExistence(timeout:5) else { return XCTFail("Select Ducking in Practice") }
        var positions = [(CGRect,CGRect)]()
        let states:[(CGFloat,String,String)] = [(0,"Q","Cover"),(.pi,"U","Inside"),(0,"I","ClosedAgain")]
        for (angle,key,name) in states {
            hinge.angle = angle
            Thread.sleep(forTimeInterval:1.5)
            guard ready.waitForExistence(timeout:6) else { return XCTFail("Lost Practice during fold") }
            captureScreen(name+"Keyboard")
            positions.append((app.buttons[key].firstMatch.frame,app.buttons["Delete"].firstMatch.frame))
        }
        XCTAssertGreaterThan(positions[1].1.midX,positions[0].1.midX+100)
        app.launch()
        let prompt = app.staticTexts["ducking.tapPrompt"]
        let undo = app.buttons["ducking.undoCalibration"]
        for (i,state) in states.enumerated() {
            let (angle,key,name) = state
            hinge.angle = angle
            Thread.sleep(forTimeInterval:1.5)
            XCTAssertEqual(prompt.label,"Tap "+key)
            captureScreen(name+"Calibration")
            let (letter,delete) = positions[i]
            XCTAssertEqual(undo.frame.midX,delete.midX,accuracy:1)
            XCTAssertEqual(undo.frame.midY,delete.midY,accuracy:1)
            // The Duo reports the application's portrait coordinate space
            // even when its child elements are on the wide inner display.
            let origin = undo.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            origin.withOffset(CGVector(dx:letter.midX-delete.midX,dy:letter.midY-delete.midY)).tap()
            XCTAssertTrue(app.staticTexts["ducking.progress"].label.hasPrefix("\(i+1) of 32"))
        }
        undo.tap()
        XCTAssertEqual(prompt.label,"Tap I")
    }
    #endif

    // Exercise real touch locations, independent of any accessibility labels
    // or debug state. The compact phone has no globe/microphone footer.
    @MainActor func testCompactCalibration() throws {
        try compactCalibration(large:false)
    }

    @MainActor func testCompactCalibrationLargeText() throws {
        try compactCalibration(large:true)
    }

    @MainActor private func compactCalibration(large:Bool) throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        if large { app.launchArguments.append("--ducking-welcome-large-text") }
        app.launch()
        guard app.frame.size == CGSize(width:375,height:667) else { throw XCTSkip("Requires 375 × 667") }
        defer { XCUIDevice.shared.orientation = .portrait }
        let progress = app.staticTexts["ducking.progress"]
        let word = app.descendants(matching:.any)["ducking.word"].firstMatch
        let prompt = app.staticTexts["ducking.tapPrompt"]
        let skip = app.buttons["ducking.skipCalibration"]
        func capture(_ name:String) {
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = large ? name+"AX" : name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func check(_ letter:Character, landscape:Bool = false) {
            guard progress.waitForExistence(timeout:4), word.exists, prompt.exists else {
                return XCTFail("Missing calibration prompt")
            }
            XCTAssertTrue(app.frame.contains(word.frame))
            XCTAssertTrue(app.frame.contains(progress.frame))
            XCTAssertFalse(word.frame.intersects(progress.frame))
            XCTAssertFalse(skip.frame.intersects(word.frame))
            if !landscape {
                let help = app.staticTexts["ducking.calibrationHelp"]
                guard help.exists else { return XCTFail("Missing portrait calibration instructions") }
                XCTAssertGreaterThanOrEqual(help.frame.minY,skip.frame.maxY)
                XCTAssertLessThanOrEqual(help.frame.maxY,word.frame.minY)
            }
            XCTAssertTrue(skip.isHittable)
            XCTAssertLessThanOrEqual(max(word.frame.maxY,progress.frame.maxY),prompt.frame.minY)
            XCTAssertLessThanOrEqual(prompt.frame.maxY,landscape ? 209 : 462)
            XCTAssertEqual(prompt.label,"Tap " + String(letter).uppercased())
        }
        func tap(_ key:Character,landscape:Bool = false) {
            let width = landscape ? 667.0 : 375.0
            let height = landscape ? 375.0 : 667.0
            for (row,letters) in ["qwertyuiop","asdfghjkl","zxcvbnm"].enumerated() {
                guard let index = Array(letters).firstIndex(of:key) else { continue }
                let dx = (Double(index)-Double(letters.count-1)/2) * (width-7)/10
                let y = landscape ? 229.75+Double(row)*41.5 : 489+Double(row)*54
                app.coordinate(withNormalizedOffset:CGVector(dx:0.5+dx/width,dy:y/height)).tap()
            }
        }
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        capture("First")
        check("q")
        let undo = app.buttons["ducking.undoCalibration"]
        XCTAssertTrue(undo.exists && !undo.isEnabled)
        tap("p")
        XCTAssertTrue(progress.label.contains("again"))
        capture("Retry")
        app.coordinate(withNormalizedOffset:CGVector(dx:0.93,dy:597/667.0)).tap()
        check("q")
        for key in "quickb" { tap(key) }
        XCTAssertTrue(undo.isEnabled)
        // A hold must never start normal editor repeat or undo a word.
        let delete = app.coordinate(withNormalizedOffset:CGVector(dx:0.93,dy:597/667.0))
        delete.press(forDuration:0.65)
        XCTAssertEqual(prompt.label,"Tap B")
        delete.tap()
        XCTAssertEqual(prompt.label,"Tap K")
        XCTAssertTrue(progress.label.hasPrefix("4 of 32"))
        capture("BackOneWord")
        for _ in 0..<4 { delete.tap() }
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(prompt.label,"Tap Q")
        for (i,key) in "quickbrownfoxjumpsoverthelazydog".enumerated() {
            if i == 5 || i == 10 {
                XCUIDevice.shared.orientation = i == 5 ? .landscapeLeft : .portrait
                check(key,landscape:i == 5)
                capture(i == 5 ? "Side" : "Upright")
            }
            tap(key,landscape:(5..<10).contains(i))
        }
        let practice = app.buttons["ducking.openPractice"]
        XCTAssertTrue(practice.waitForExistence(timeout:5))
        capture("Completed")
        XCTAssertTrue(app.staticTexts["Calibration saved"].exists)
        let firstStep = app.staticTexts["In Settings, tap General → Keyboard → Keyboards."]
        XCTAssertTrue(firstStep.exists)
        let settings = app.buttons["ducking.settings"]
        XCTAssertLessThan(firstStep.frame.minY,settings.frame.minY-60)
        XCTAssertTrue(settings.isHittable)
        XCTAssertTrue(practice.isHittable)
        XCTAssertLessThanOrEqual(settings.frame.maxY,practice.frame.minY)
        XCTAssertGreaterThan(settings.frame.minY,app.frame.height * 0.65)
        practice.tap()
        XCTAssertTrue(app.descendants(matching:.any)["ducking.practice"].firstMatch.waitForExistence(timeout:5))
    }

    // Use the same 440 × 956 extension coordinates for both entry points.
    @MainActor private func tapCalibrationKey(_ key:Character,in app:XCUIApplication) {
        for (index,row) in ["qwertyuiop","asdfghjkl","zxcvbnm"].enumerated() {
            guard let x = Array(row).firstIndex(of:key) else { continue }
            let delta = Double(x) - Double(row.count-1)/2
            let point = CGVector(dx:(220+delta*43.3)/440,dy:(685+Double(index)*56)/956)
            app.coordinate(withNormalizedOffset:point).tap()
        }
    }

    @MainActor func testInterruptedCalibration() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let prompt = app.staticTexts["ducking.tapPrompt"]
        let restart = app.buttons["ducking.restartCalibration"]
        let progress = app.staticTexts["ducking.progress"]
        let skip = app.buttons["ducking.skipCalibration"]
        func relaunch() {
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for:.runningBackground,timeout:5) || app.state == .runningBackgroundSuspended)
            app.terminate()
            app.launchArguments = []
            app.launch()
        }
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        XCTAssertFalse(restart.exists)
        captureScreen("Welcome")
        for c in "quickbr" { tapCalibrationKey(c,in:app) }
        XCTAssertEqual(prompt.label,"Tap O")
        captureScreen("Brown")
        relaunch()
        guard prompt.waitForExistence(timeout:5), prompt.label == "Tap O" else {
            captureScreen("LostProgress")
            return XCTFail("Expected to resume on letter 8, saw "+prompt.label)
        }
        XCTAssertTrue(progress.label.hasPrefix("7 of 32"))
        XCTAssertTrue(restart.isHittable && skip.isHittable)
        captureScreen("Resumed")
        let undo = app.buttons["ducking.undoCalibration"]
        XCTAssertTrue(undo.exists && !undo.isEnabled)
        tapCalibrationKey("o",in:app)
        XCTAssertEqual(prompt.label,"Tap W")
        XCTAssertTrue(undo.isEnabled)
        XCTAssertTrue(undo.frame.contains(CGPoint(x:408,y:797)),"Delete key bounds \(undo.frame)")
        XCTAssertLessThanOrEqual(undo.frame.width,65)
        XCTAssertLessThanOrEqual(undo.frame.height,56)
        undo.tap()
        if prompt.label != "Tap O" { captureScreen("UndoMiss") }
        XCTAssertEqual(prompt.label,"Tap O")
        XCTAssertFalse(undo.isEnabled)
        restart.tap()
        XCTAssertEqual(prompt.label,"Tap Q")
        XCTAssertFalse(restart.exists)
        relaunch()
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        XCTAssertEqual(prompt.label,"Tap Q")
        for c in "qui" { tapCalibrationKey(c,in:app) }
        relaunch()
        XCTAssertTrue(restart.waitForExistence(timeout:5))
        XCTAssertEqual(prompt.label,"Tap C")
        skip.tap()
        XCTAssertTrue(app.buttons["ducking.settings"].waitForExistence(timeout:4))
        XCTAssertFalse(app.staticTexts["Calibration saved"].exists)
        relaunch()
        XCTAssertTrue(app.buttons["ducking.settings"].waitForExistence(timeout:4))
        XCTAssertFalse(skip.exists)
    }

    @MainActor func testLocalTrial() throws {
        try localTrial(large:false)
    }

    @MainActor func testLocalTrialLargeText() throws {
        try localTrial(large:true)
    }

    // No visit to Settings or installed keyboard required. Drive the live
    // grid by touch so the field can't silently fall back to Apple's keys.
    @MainActor private func localTrial(large:Bool) throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        if large { app.launchArguments.append("--ducking-welcome-large-text") }
        app.launch()
        let skip = app.buttons["ducking.skipCalibration"]
        guard skip.waitForExistence(timeout:5) else { return XCTFail("Missing welcome screen") }
        skip.tap()
        let start = app.buttons["ducking.tryLocal"].firstMatch
        let board = app.descendants(matching:.any)["ducking.trialBoard"].firstMatch
        let draft = app.staticTexts["ducking.trialText"].firstMatch
        let clear = app.buttons["ducking.trialClear"].firstMatch
        let done = app.buttons["ducking.trialDone"].firstMatch
        let name = large ? "LocalTrialLarge" : "LocalTrial"
        guard app.staticTexts["Add your keyboard"].waitForExistence(timeout:5) else {
            return XCTFail("Expected setup after skipping calibration")
        }
        for _ in 0..<6 {
            if start.exists && start.isHittable { break }
            app.swipeUp(velocity:.slow)
        }
        guard start.exists && start.isHittable else { return XCTFail("Trial unreachable from setup") }
        captureScreen(name+"Setup")
        start.tap()
        guard board.waitForExistence(timeout:5), draft.waitForExistence(timeout:3) else {
            captureScreen(name+"Missing")
            return XCTFail("Missing trial keyboard or sample")
        }
        XCTAssertEqual(draft.label,"Try typing here")
        XCTAssertTrue(done.isHittable)
        captureScreen(name+"Empty")
        // Offset the four rows by the suggestion strip, independent of
        // the amount of vertical space used by the instructions.
        let height = board.frame.height
        let pitch:CGFloat = board.frame.width < 420 ? 54 : 56
        func tap(_ x:CGFloat,_ row:Int) {
            let y = 44+(CGFloat(row)+0.5)*pitch
            board.coordinate(withNormalizedOffset:CGVector(dx:x,dy:y/height)).tap()
        }
        tap(0.45,0) // T
        tap(0.25,0) // E
        tap(0.60,1) // H
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"Teh",timeout:3))
        tap(0.50,3) // Space
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"The ",timeout:3))
        captureScreen(name+"Corrected")
        XCTAssertFalse(app.buttons["Keyboard tools"].exists)
        XCTAssertTrue(app.buttons["Undo last edit"].firstMatch.isHittable)
        tap(0.93,2) // Delete
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"Teh",timeout:3))
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"Try typing here",timeout:3))
        // Exercise a transposition with iOS spelling checks and leave
        // text in place to distinguish dismissal from Clear.
        tap(0.25,0) // E
        tap(0.30,2) // X
        tap(0.10,1) // A
        tap(0.45,0) // T
        tap(0.40,2) // C
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"Exatc",timeout:3))
        tap(0.50,3)
        XCTAssertTrue(draft.wait(for:\.label,toEqual:"Exact ",timeout:3))
        done.tap()
        XCTAssertTrue(board.waitForNonExistence(timeout:4))
        XCTAssertTrue(app.buttons["ducking.settings"].waitForExistence(timeout:4))
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(draft.waitForExistence(timeout:5))
        XCTAssertEqual(draft.label,"Try typing here")
        if !large {
            // This straight T → O stroke requires the full swipe model.
            let row = (44+pitch/2)/height
            let from = board.coordinate(withNormalizedOffset:CGVector(dx:0.45,dy:row))
            let to = board.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:row))
            from.press(forDuration:0.025,thenDragTo:to,
                       withVelocity:XCUIGestureVelocity(rawValue:780),thenHoldForDuration:0)
            XCTAssertTrue(draft.wait(for:\.label,toEqual:"To",timeout:3))
            captureScreen(name+"Swiped")
            tap(0.93,2)
            XCTAssertTrue(draft.wait(for:\.label,toEqual:"Try typing here",timeout:3))
        }
        done.tap()
        XCTAssertTrue(app.buttons["ducking.openPractice"].waitForExistence(timeout:4))
    }

    @MainActor func testSetupReturnLargeText() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch","--ducking-welcome-large-text"]
        app.launch()
        let skip = app.buttons["ducking.skipCalibration"]
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        skip.tap()
        let heading = app.staticTexts["Add your keyboard"]
        XCTAssertTrue(heading.waitForExistence(timeout:4))
        let help = app.buttons["Already on Ducking’s settings page?"].firstMatch
        let openSettings = app.buttons["ducking.settings"]
        // At AX5 the disclosure may be partially visible while its center
        // is still behind the fixed Open Practice button.
        func visible() -> Bool {
            help.exists && help.isHittable && help.frame.midY < openSettings.frame.minY - 20
        }
        for _ in 0..<6 {
            if visible() { break }
            app.swipeUp(velocity:.slow)
        }
        guard visible() else { return XCTFail("Cannot reach setup help at AX5") }
        help.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@", "On Ducking’s settings page")).firstMatch.waitForExistence(timeout:3))
        app.swipeUp()
        XCTAssertFalse(heading.isHittable)
        captureScreen("ScrolledSetup")
        openSettings.tap()
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:8))
        app.activate()
        let lesson = app.staticTexts["Try Ducking"]
        XCTAssertTrue(lesson.waitForExistence(timeout:5))
        XCTAssertTrue(lesson.wait(for:\.isHittable,toEqual:true,timeout:3))
        XCTAssertGreaterThanOrEqual(lesson.frame.minY,0)
        XCTAssertFalse(app.staticTexts["Go to Settings → General → Keyboard → Keyboards → Add New Keyboard and choose Ducking."].exists)
        XCTAssertTrue(app.buttons["ducking.openPractice"].isHittable)
        captureScreen("ReturnedLesson")
    }

    @MainActor func testInterruptedSettings() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        app.buttons["ducking.skipCalibration"].tap()
        app.buttons["ducking.settings"].tap()
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:8))
        app.terminate()
        app.launchArguments = []
        app.launch()
        captureScreen("AfterSettings")
        guard app.staticTexts["Try Ducking"].waitForExistence(timeout:4) else {
            return XCTFail("Expected the practice lesson after returning from Settings")
        }
        XCTAssertTrue(app.buttons["ducking.settings"].isHittable)
        app.buttons["ducking.openPractice"].tap()
        let tip = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        XCTAssertTrue(tip.waitForExistence(timeout:12))
    }

    @MainActor func testRecalibration() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let personalize = app.buttons["Personalize keyboard"]
        guard personalize.waitForExistence(timeout:5) else { return XCTFail("Finish or skip first launch first") }
        personalize.tap()
        let calibrate = app.buttons["ducking.calibrate"]
        for _ in 0..<6 {
            if calibrate.exists && calibrate.isHittable { break }
            app.swipeUp()
        }
        guard calibrate.isHittable else { return XCTFail("Cannot open touch calibration") }
        let before = calibrate.label
        let cancel = app.buttons["ducking.cancelCalibration"]
        let prompt = app.staticTexts["ducking.tapPrompt"]
        calibrate.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout:4))
        tapCalibrationKey("q",in:app)
        XCTAssertEqual(prompt.label,"Tap U")
        cancel.tap()
        XCTAssertTrue(calibrate.waitForExistence(timeout:4))
        XCTAssertEqual(calibrate.label,before)
        calibrate.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout:4))
        XCTAssertEqual(prompt.label,"Tap Q")
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Recalibrate"
        shot.lifetime = .keepAlways
        add(shot)
        for key in "quickbrownfoxjumpsoverthelazydog" {
            tapCalibrationKey(key,in:app)
        }
        let apply = app.buttons["Apply calibration"]
        XCTAssertTrue(apply.waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["Start over"].isHittable)
        apply.tap()
        XCTAssertTrue(calibrate.waitForExistence(timeout:4))
        XCTAssertEqual(calibrate.label,"Recalibrate touch")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    // Run on a disposable phone. A complete calibration replaces its tap profile.
    @MainActor func testGuidedSetup() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let skip = app.buttons["ducking.skipCalibration"]
        guard skip.waitForExistence(timeout:5) else { return XCTFail("Missing calibration") }
        func capture(_ name:String) {
            let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        capture("Welcome")
        tapCalibrationKey("p",in:app)
        XCTAssertTrue(app.staticTexts["ducking.progress"].label.contains("again"))
        for (i,key) in "quickbrownfoxjumpsoverthelazydog".enumerated() {
            tapCalibrationKey(key,in:app)
            if i == 8 { capture("Calibration") }
        }
        let practice = app.buttons["ducking.openPractice"]
        XCTAssertTrue(practice.waitForExistence(timeout:4))
        XCTAssertTrue(app.staticTexts["Calibration saved"].exists)
        capture("Tuned")
        app.buttons["ducking.settings"].tap()
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:5))
        // Opening Settings may resume a previous screen, including the
        // provider settings visited in the AutoFill test. Follow the help
        // directions back to the root instead of assuming a fresh launch.
        let nav = settings.navigationBars.firstMatch
        XCTAssertTrue(nav.waitForExistence(timeout:8))
        for _ in 0..<5 {
            if settings.navigationBars["Ducking"].exists || settings.navigationBars["Settings"].exists { break }
            let back = nav.buttons.firstMatch
            guard back.exists else { break }
            back.tap()
        }
        if settings.navigationBars["Ducking"].exists {
            XCTAssertTrue(settings.staticTexts["Keyboards"].firstMatch.exists)
        } else {
            let general = settings.staticTexts["General"].firstMatch
            guard general.waitForExistence(timeout:6) else {
                capture("Unexpected Settings page")
                return XCTFail("Could not return to the main Settings screen")
            }
            general.tap()
            let keyboard = settings.staticTexts["Keyboard"].firstMatch
            if !keyboard.waitForExistence(timeout:2) || !keyboard.isHittable { settings.swipeUp() }
            keyboard.tap()
            settings.cells["KEYBOARDS"].tap()
            XCTAssertTrue(settings.cells["com.yajasmalhotra.ducking.keyboard"].waitForExistence(timeout:5))
        }
        capture("Settings")
        app.activate()
        XCTAssertTrue(practice.waitForExistence(timeout:4))
        XCTAssertTrue(app.staticTexts["Try Ducking"].waitForExistence(timeout:3))
        let replay = app.buttons["ducking.replay"]
        XCTAssertTrue(replay.waitForExistence(timeout:3))
        replay.tap()
        Thread.sleep(forTimeInterval:2.1)
        capture("Returned")
        let help = app.buttons["ducking.setupAutoFill"]
        if !help.isHittable { app.swipeUp() }
        help.tap()
        XCTAssertTrue(app.navigationBars["AutoFill"].waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["ducking.providers"].exists)
        capture("SetupGuide")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Try Ducking"].waitForExistence(timeout:4))
        practice.tap()
        XCTAssertTrue(app.buttons["Personalize keyboard"].waitForExistence(timeout:6))
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        // iOS can keep the English keyboard selected in Practice even
        // when the same simulator uses Ducking in the test host.
        let apple = app.keys.matching(NSPredicate(format:"label ==[c] 'h'")).firstMatch
        if !ready.waitForExistence(timeout:4), apple.exists {
            let hint = app.descendants(matching:.any)["ducking.chooseKeyboard"].firstMatch
            XCTAssertTrue(hint.isHittable)
            capture("ChooseDucking")
            for _ in 0..<3 {
                app.coordinate(withNormalizedOffset:CGVector(dx:46.0/440,dy:912.0/956)).tap()
                if ready.waitForExistence(timeout:4) { break }
            }
            XCTAssertFalse(hint.exists)
        }
        guard ready.waitForExistence(timeout:8) else {
            capture("Practice pending")
            return XCTFail("Missing Ducking prompt. Keyboard visible: \(app.keyboards.firstMatch.exists), English keyboard active: \(apple.exists)")
        }
        capture("Practice")
        for (x,y) in [(263.0,740.0),(111,684),(394,740),(394,740),(373,684)] {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956)).tap()
        }
        XCTAssertTrue(app.descendants(matching:.any)["ducking.hello"].firstMatch.waitForExistence(timeout:4))
        capture("Hello")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["Personalize keyboard"].waitForExistence(timeout:6))
        XCTAssertFalse(skip.exists)
        XCTAssertFalse(app.buttons["ducking.resumeSetup"].exists)
    }

    @MainActor private func launchPractice(largeGuide:Bool = false,anySize:Bool = false) throws -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        if largeGuide { app.launchArguments.append("--ducking-guide-large-text") }
        app.launch()
        guard anySize || app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let skip = app.buttons["ducking.skipCalibration"]
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        skip.tap()
        let open = app.buttons["ducking.openPractice"]
        guard open.waitForExistence(timeout:4), open.wait(for:\.isHittable,toEqual:true,timeout:3) else {
            throw NSError(domain:"Open Practice unavailable after Skip",code:1)
        }
        open.tap()
        return app
    }

    // Run on a fresh simulator without Ducking in the keyboard list.
    // Use real Apple key presses to catch a false success on the right word.
    @MainActor func testPracticeWithAppleKeyboard() throws {
        let app = try launchPractice(anySize:true)
        let letter = app.keys["H"]
        guard letter.waitForExistence(timeout:8) else { throw XCTSkip("Requires Apple’s English keyboard") }
        // Apple's first-use QuickPath overlay can cover keys that already
        // exist in the accessibility hierarchy on a clean simulator.
        let intro = app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@", "sliding your finger")).firstMatch
        if intro.waitForExistence(timeout:2) {
            app.buttons["Continue"].tap()
        }
        for key in "hello" {
            let letter = app.keys.matching(NSPredicate(format:"label ==[c] %@",String(key))).firstMatch
            guard letter.waitForExistence(timeout:4),letter.isHittable else {
                return XCTFail("Apple key is covered")
            }
            letter.tap()
        }
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hello")
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "ApplePractice"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(app.descendants(matching:.any)["ducking.hello"].firstMatch.exists)
        let hint = app.descendants(matching:.any)["ducking.chooseKeyboard"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout:3))
    }

    // Fresh device, Ducking installed but not in the enabled keyboard list.
    @MainActor func testSetupRecovery() throws {
        let app = try launchPractice()
        guard app.keys["H"].waitForExistence(timeout:8) else { throw XCTSkip("Requires Apple’s English keyboard") }
        let tip = app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@", "sliding your finger")).firstMatch
        if tip.waitForExistence(timeout:1.5) { app.buttons["Continue"].tap() }
        let add = app.buttons["ducking.addKeyboard"].firstMatch
        let resume = app.buttons["ducking.resumeSetup"].firstMatch
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let saved = app.staticTexts["Calibration saved"]
        let skip = app.buttons["ducking.skipCalibration"]
        XCTAssertTrue(add.waitForExistence(timeout:5))
        XCTAssertTrue(add.isHittable)
        app.keys["H"].tap()
        app.keys["i"].tap()
        let typed = entry.value as? String
        XCTAssertEqual(typed?.lowercased(),"hi")
        captureScreen("NeedsSetup")
        add.tap()
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:6))
        XCTAssertTrue(settings.navigationBars.firstMatch.waitForExistence(timeout:10))
        captureScreen("DeviceSettings")
        app.activate()
        XCTAssertTrue(app.keys["i"].waitForExistence(timeout:8))
        XCTAssertTrue(add.waitForExistence(timeout:4))
        XCTAssertEqual(entry.value as? String,typed)
        XCTAssertFalse(saved.exists || skip.exists)
        captureScreen("BackInPractice")

        app.terminate()
        app.launchArguments = []
        app.launch()
        guard resume.waitForExistence(timeout:6) else { return XCTFail("Missing invitation to resume") }
        XCTAssertFalse(app.keys["H"].exists || skip.exists)
        XCTAssertNotEqual(entry.value as? String,typed)
        captureScreen("Resume")
        resume.tap()
        XCTAssertTrue(app.keys["H"].waitForExistence(timeout:6))
        XCTAssertTrue(add.waitForExistence(timeout:4))
        app.buttons["Dismiss keyboard"].tap()
        let dismiss = app.buttons["ducking.dismissSetup"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout:4))
        dismiss.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout:4))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Personalize keyboard"].waitForExistence(timeout:6))
        XCTAssertFalse(resume.exists || skip.exists)

        // Dismissing the reminder should never strand a user who opens
        // the lesson later, even if they type with Apple's keyboard.
        app.buttons["ducking.firstWord"].tap()
        XCTAssertTrue(app.keys["H"].waitForExistence(timeout:6))
        guard add.waitForExistence(timeout:4) else { return XCTFail("Missing Settings in replay") }
        app.keys["H"].tap()
        app.keys["i"].tap()
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hi")
        captureScreen("ReplayWithApple")
        add.tap()
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:6))
        app.activate()
        XCTAssertTrue(app.keys["i"].waitForExistence(timeout:8))
        XCTAssertTrue(add.waitForExistence(timeout:4))
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hi")
        app.buttons["Dismiss keyboard"].tap()
        XCTAssertFalse(resume.exists)
    }

    // Run on a disposable phone with Ducking selected.
    @MainActor func testSetupHelpPreservesPractice() throws {
        let app = try launchPractice()
        let tip = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        guard tip.waitForExistence(timeout:10) else { return XCTFail("Start with Ducking selected") }
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let setup = app.buttons["Keyboard setup"].firstMatch
        let close = app.buttons["Dismiss keyboard"]
        let practice = app.buttons["ducking.openPractice"]
        let resume = app.buttons["ducking.resumeSetup"]
        tapCalibrationKey("h",in:app)
        tapCalibrationKey("e",in:app)
        XCTAssertTrue(tip.wait(for:\.label,toEqual:"Next letter L, 3 of 5",timeout:4))
        let partial = entry.value as? String
        XCTAssertEqual(partial?.lowercased(),"he")
        close.tap()
        try reveal(setup,in:app)
        setup.tap()
        guard practice.waitForExistence(timeout:5) else { return XCTFail("Setup help missing") }
        captureScreen("SetupHelp")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(entry.waitForExistence(timeout:5))
        XCTAssertEqual(entry.value as? String,partial)
        XCTAssertFalse(close.exists || resume.exists)
        setup.tap()
        XCTAssertTrue(practice.waitForExistence(timeout:5))
        practice.tap()
        XCTAssertTrue(tip.wait(for:\.label,toEqual:"Next letter L, 3 of 5",timeout:6))
        XCTAssertEqual(entry.value as? String,partial)
        captureScreen("SetupResumed")
        close.tap()
        setup.tap()
        XCTAssertTrue(practice.waitForExistence(timeout:5))
        app.terminate()
        app.launchArguments = []
        app.launch()
        let replay = app.buttons["ducking.firstWord"]
        XCTAssertTrue(replay.waitForExistence(timeout:6))
        XCTAssertFalse(resume.exists || practice.exists || close.exists)
        setup.tap()
        XCTAssertTrue(practice.waitForExistence(timeout:5))
        practice.tap()
        XCTAssertTrue(app.buttons["ducking.showSwipe"].waitForExistence(timeout:6))
    }

    // Opt in only on a fresh disposable simulator. This adds Ducking
    // through Settings, leaving Full Access untouched.
    @MainActor func testEnableFromPractice() throws {
        guard ProcessInfo.processInfo.environment["DUCKING_SETUP_FIXTURE"] == "1" else {
            throw XCTSkip("Requires a fresh, disposable keyboard fixture")
        }
        let app = try launchPractice()
        guard app.keys["H"].waitForExistence(timeout:8) else { return XCTFail("Start with Apple") }
        let tip = app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@", "sliding your finger")).firstMatch
        if tip.waitForExistence(timeout:1.5) { app.buttons["Continue"].tap() }
        let add = app.buttons["ducking.addKeyboard"].firstMatch
        guard add.waitForExistence(timeout:6) else { return XCTFail("Missing setup option") }
        add.tap()
        let settings = XCUIApplication(bundleIdentifier:"com.apple.Preferences")
        XCTAssertTrue(settings.wait(for:.runningForeground,timeout:6))
        let general = settings.staticTexts["General"].firstMatch
        guard general.waitForExistence(timeout:7) else {
            captureScreen("SettingsRoute")
            return XCTFail("General unavailable")
        }
        general.tap()
        let keyboard = settings.staticTexts["Keyboard"].firstMatch
        if !keyboard.waitForExistence(timeout:2) || !keyboard.isHittable { settings.swipeUp() }
        keyboard.tap()
        settings.cells["KEYBOARDS"].tap()
        let enabled = settings.cells["com.yajasmalhotra.ducking.keyboard"].firstMatch
        let addNew = settings.cells["AddNewKeyboard"].firstMatch
        if !addNew.waitForExistence(timeout:4) || enabled.exists {
            captureScreen("KeyboardList")
            return XCTFail("Expected a fresh keyboard list")
        }
        addNew.tap()
        let ducking = settings.staticTexts["Ducking"].firstMatch
        guard ducking.waitForExistence(timeout:5) else {
            captureScreen("Available")
            return XCTFail("No Ducking extension in Settings")
        }
        ducking.tap()
        guard enabled.waitForExistence(timeout:5) else {
            captureScreen("Enable")
            return XCTFail("Ducking was not enabled")
        }
        captureScreen("Enabled")
        app.activate()
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        for _ in 0..<3 {
            if ready.waitForExistence(timeout:3) { break }
            captureScreen("Choose")
            app.coordinate(withNormalizedOffset:CGVector(dx:46.0/440,dy:912.0/956)).tap()
        }
        XCTAssertTrue(ready.waitForExistence(timeout:4))
        XCTAssertFalse(add.exists)
        captureScreen("FirstReady")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["Personalize keyboard"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["ducking.resumeSetup"].exists)
    }

    // Check the rendered keycaps, independently of the app’s lesson state.
    @MainActor private func checkStroke(_ name:String,visible:Bool) throws {
        let screenshot = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(screenshot:screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let image = try XCTUnwrap(screenshot.image.cgImage)
        let scale = CGFloat(image.width)/440
        for (x,y) in [(263.0,740.0),(111,684),(394,740),(373,684)] {
            let rect = CGRect(x:(x-14)*scale,y:(y-14)*scale,width:28*scale,height:28*scale)
            let key = try XCTUnwrap(image.cropping(to:rect))
            var rgba = [UInt8](repeating:0,count:8*8*4)
            try rgba.withUnsafeMutableBytes { data in
                let context = try XCTUnwrap(CGContext(data:data.baseAddress,width:8,height:8,bitsPerComponent:8,
                    bytesPerRow:32,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(key,in:CGRect(x:0,y:0,width:8,height:8))
            }
            let blue = stride(from:0,to:rgba.count,by:4).filter { Int(rgba[$0+2])-Int(rgba[$0]) > 80 }
            XCTAssertEqual(blue.count > 24,visible,"\(name) at \(x), \(y)")
        }
    }

    @MainActor func testPracticeLetterHints() throws {
        let app = try launchPractice()
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let tip = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        let show = app.buttons["ducking.showSwipe"].firstMatch
        let guide = app.buttons["ducking.practiceAutoFill"].firstMatch
        func visible(_ control:XCUIElement) {
            // XCUITest can scroll to offscreen buttons automatically on tap.
            // A new user must be able to see the entire control first.
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(control.frame.height,43.99)
            XCTAssertLessThanOrEqual(control.frame.maxY,609)
            XCTAssertGreaterThanOrEqual(control.frame.minY,field.frame.maxY)
        }
        guard show.waitForExistence(timeout:10) else { return XCTFail("Select Ducking with swipe enabled") }
        visible(show)
        func next(_ letter:String, _ index:Int) {
            let expected = "Next letter " + letter + ", " + String(index) + " of 5"
            XCTAssertTrue(tip.wait(for:\.label,toEqual:expected,timeout:3),expected)
            XCTAssertFalse(show.exists)
            XCTAssertTrue(field.isHittable)
            XCTAssertLessThanOrEqual(tip.frame.maxY,609)
        }
        tapCalibrationKey("h",in:app)
        next("E",2)
        tapCalibrationKey("e",in:app)
        next("L",3)
        captureScreen("Partial")
        tapCalibrationKey("l",in:app)
        next("L",4)
        app.coordinate(withNormalizedOffset:CGVector(dx:408.0/440,dy:797.0/956)).tap()
        next("L",3)
        tapCalibrationKey("l",in:app)
        tapCalibrationKey("l",in:app)
        next("O",5)
        captureScreen("LastLetter")
        tapCalibrationKey("o",in:app)
        guard guide.waitForExistence(timeout:5) else { return XCTFail("Missing AutoFill action") }
        visible(guide)
        XCTAssertEqual((field.value as? String)?.lowercased(),"hello")
        captureScreen("Success")
    }

    // Only use on a disposable simulator with the default sensitivity.
    @MainActor func testPracticeSwipeSetting() throws {
        let app = try launchPractice()
        let show = app.buttons["ducking.showSwipe"].firstMatch
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let tip = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        guard show.waitForExistence(timeout:10) else { return XCTFail("Start with swipe enabled") }
        func choose(_ mode:String) throws {
            app.buttons["Dismiss keyboard"].tap()
            app.buttons["Personalize keyboard"].tap()
            XCTAssertTrue(app.navigationBars["Personalize"].waitForExistence(timeout:5))
            let picker = app.descendants(matching:.any)["ducking.swipeSensitivity"].firstMatch
            for _ in 0..<5 {
                if picker.exists && picker.isHittable { break }
                app.swipeUp(velocity:.slow)
            }
            guard picker.exists, picker.isHittable else {
                captureScreen("MissingSwipePicker")
                throw NSError(domain:"Missing swipe sensitivity",code:1)
            }
            captureScreen("ChangeTo"+mode)
            picker.tap()
            let option = app.buttons[mode].firstMatch
            guard option.waitForExistence(timeout:3) else {
                captureScreen("NoOption")
                throw NSError(domain:"Swipe mode unavailable",code:1)
            }
            option.tap()
            app.navigationBars["Personalize"].buttons["Done"].tap()
            field.tap()
            XCTAssertTrue(tip.waitForExistence(timeout:7))
        }
        try choose("Off")
        XCTAssertFalse(show.exists)
        XCTAssertEqual(tip.label,"Next letter H, 1 of 5")
        captureScreen("TapOnly")
        tapCalibrationKey("h",in:app)
        XCTAssertTrue(tip.wait(for:\.label,toEqual:"Next letter E, 2 of 5",timeout:3))
        app.buttons["Clear sample"].tap()
        try choose("Balanced")
        XCTAssertTrue(show.waitForExistence(timeout:5))
        captureScreen("SwipeRestored")
    }

    @MainActor func testPracticeRotation() throws {
        let app = try launchPractice()
        let show = app.buttons["ducking.showSwipe"].firstMatch
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        guard show.waitForExistence(timeout:10) else { return XCTFail("Select Ducking with swipe enabled") }
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        guard show.wait(for:\.isHittable,toEqual:true,timeout:4) else {
            captureScreen("HiddenSide")
            return XCTFail("Replay hidden on rotation")
        }
        captureScreen("Side")
        XCTAssertTrue(field.isHittable)
        XCTAssertEqual(app.frame.height,440)
        XCTAssertGreaterThanOrEqual(show.frame.minX,field.frame.maxX)
        XCTAssertLessThanOrEqual(max(show.frame.maxY,field.frame.maxY),210)
        XCTAssertGreaterThanOrEqual(show.frame.height,44)
        show.tap()
        XCTAssertTrue(field.isHittable)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(show.wait(for:\.isHittable,toEqual:true,timeout:4))
        captureScreen("Back")
        tapCalibrationKey("h",in:app)
        XCTAssertEqual((field.value as? String)?.lowercased(),"h")
    }

    @MainActor func testPracticeReplay() async throws {
        let app = try launchPractice()
        let show = app.buttons["ducking.showSwipe"].firstMatch
        let replay = app.buttons["ducking.firstWord"].firstMatch
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let dismiss = app.buttons["Dismiss keyboard"].firstMatch
        guard show.waitForExistence(timeout:10) else { return XCTFail("Start with Ducking selected") }
        tapCalibrationKey("h",in:app)
        app.terminate()
        app.launchArguments = []
        app.launch()
        guard replay.waitForExistence(timeout:6) else { return XCTFail("No way back to the lesson") }
        XCTAssertTrue(replay.isHittable)
        XCTAssertGreaterThanOrEqual(replay.frame.height,44)
        XCTAssertFalse(dismiss.exists || app.buttons["ducking.resumeSetup"].exists)
        captureScreen("PracticeHome")
        replay.tap()
        guard show.waitForExistence(timeout:5) else {
            captureScreen("ReplayMissing")
            return XCTFail("Ducking did not reattach to the lesson")
        }
        try await Task.sleep(for:.milliseconds(550))
        try checkStroke("Replaying",visible:true)
        tapCalibrationKey("h",in:app)
        try checkStroke("FirstTap",visible:false)
        for c in "ello" { tapCalibrationKey(c,in:app) }
        XCTAssertTrue(app.buttons["ducking.practiceAutoFill"].waitForExistence(timeout:4))
        dismiss.tap()
        XCTAssertTrue(dismiss.waitForNonExistence(timeout:4))
        XCTAssertFalse(replay.exists)
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hello")
        app.buttons["Clear sample"].tap()
        XCTAssertTrue(replay.waitForExistence(timeout:4))
        replay.tap()
        XCTAssertTrue(show.waitForExistence(timeout:5))
        try await Task.sleep(for:.milliseconds(550))
        try checkStroke("WarmReplay",visible:true)
    }

    @MainActor func testLiveSwipeLesson() async throws {
        let app = try launchPractice()
        let entry = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let show = app.buttons["ducking.showSwipe"].firstMatch
        guard show.waitForExistence(timeout:10) else {
            captureScreen("MissingLesson")
            return XCTFail("No replay button with Ducking selected")
        }
        let empty = entry.value as? String
        XCTAssertTrue(show.isHittable)
        try checkStroke("BeforeStroke",visible:false)
        show.tap()
        try await Task.sleep(for:.milliseconds(850))
        captureScreen("Drawing")
        try await Task.sleep(for:.milliseconds(1050))
        try checkStroke("Drawn",visible:true)
        XCTAssertEqual(entry.value as? String,empty)
        try await Task.sleep(for:.milliseconds(1400))
        try checkStroke("Faded",visible:false)
        // Start another preview from 123. The next tap must hit H, not a symbol.
        app.coordinate(withNormalizedOffset:CGVector(dx:30.0/440,dy:852.0/956)).tap()
        show.tap()
        try await Task.sleep(for:.milliseconds(450))
        try checkStroke("FromNumbers",visible:true)
        show.tap()
        tapCalibrationKey("h",in:app)
        XCTAssertEqual((entry.value as? String)?.lowercased(),"h")
        try checkStroke("Interrupted",visible:false)
        XCTAssertTrue(show.waitForNonExistence(timeout:3))
        for letter in "ello" { tapCalibrationKey(letter,in:app) }
        XCTAssertTrue(app.descendants(matching:.any)["ducking.hello"].firstMatch.waitForExistence(timeout:4))
        XCTAssertEqual((entry.value as? String)?.lowercased(),"hello")
        captureScreen("Hello")
    }

    @MainActor func testPracticeRetry() throws {
        let app = try launchPractice()
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        func capture(_ name:String) {
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        guard ready.waitForExistence(timeout:10) else {
            capture("NotReady")
            return XCTFail("Ducking did not acknowledge the practice field")
        }
        capture("Ready")
        let settings = app.buttons["Personalize keyboard"]
        let baseline = settings.frame.minY
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        let retry = app.buttons["ducking.retry"]
        tapCalibrationKey("j",in:app)
        XCTAssertTrue(retry.waitForExistence(timeout:4))
        XCTAssertEqual((field.value as? String)?.lowercased(),"j")
        capture("Again")
        XCTAssertEqual(settings.frame.minY,baseline,accuracy:1)
        retry.tap()
        XCTAssertTrue(ready.waitForExistence(timeout:4))
        tapCalibrationKey("h",in:app)
        tapCalibrationKey("w",in:app)
        XCTAssertTrue(retry.waitForExistence(timeout:4))
        app.coordinate(withNormalizedOffset:CGVector(dx:408.0/440,dy:797.0/956)).tap()
        XCTAssertTrue(ready.waitForExistence(timeout:4))
        for c in "ello" { tapCalibrationKey(c,in:app) }
        XCTAssertEqual((field.value as? String)?.lowercased(),"hello")
        XCTAssertTrue(app.descendants(matching:.any)["ducking.hello"].firstMatch.waitForExistence(timeout:4))
        capture("Success")
        XCTAssertEqual(settings.frame.minY,baseline,accuracy:1)
    }

    // Compare against the current session so keyboard switches and system
    // accessories are measured separately by testKeyboardHeights.
    @MainActor func testHeightAfterSearch() throws {
        let (app,enter,tap) = try typingFixture(measure:true)
        let measure = app.buttons["measureHeight"]
        func height() throws -> Int {
            measure.tap()
            return try XCTUnwrap(Int(measure.value as? String ?? ""))
        }
        let initial = try height()
        XCTAssertGreaterThan(initial,0)
        for label in ["Keyboard tools","Search tools","Search commands"] {
            app.buttons[label].firstMatch.tap()
        }
        enter("paris")
        tap(388,850)
        XCTAssertEqual(try height(),initial)
        app.buttons["Insert Maps link"].firstMatch.tap()
        XCTAssertTrue((app.textFields["sample"].value as? String)?.contains("maps.apple.com") == true)
        XCTAssertEqual(try height(),initial)
        app.buttons["Clear"].tap()
        XCTAssertEqual(try height(),initial)
    }

    // Light appearance, 3× scale, Ducking selected and English next.
    @MainActor func testKeyboardHeights() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--measure-switching"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        let measure = app.buttons["measureHeight"]
        let tools = app.buttons["Keyboard tools"].firstMatch
        let apple = app.keys.matching(NSPredicate(format:"label ==[c] 'h'")).firstMatch
        guard tools.waitForExistence(timeout:10), measure.exists else { return XCTFail("Start with Ducking") }
        func globe() {
            app.coordinate(withNormalizedOffset:CGVector(dx:46.0/440,dy:912.0/956)).tap()
        }
        func check(_ name:String) throws -> (height:Int, rows:[Range<Int>]) {
            let screenshot = XCUIScreen.main.screenshot()
            let shot = XCTAttachment(screenshot:screenshot)
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
            measure.tap()
            let value = try XCTUnwrap(measure.value as? String)
            let height = try XCTUnwrap(Int(value))
            // Sample a vertical line through four key faces, away from
            // their labels. This is independent of the host's layout guide.
            let image = try XCTUnwrap(screenshot.image.cgImage)
            XCTAssertEqual(image.width,1320)
            let line = try XCTUnwrap(image.cropping(to:CGRect(x:300,y:1960,width:1,height:700)))
            let context = try XCTUnwrap(CGContext(data:nil,width:1,height:700,bitsPerComponent:8,
                bytesPerRow:1,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0))
            context.draw(line,in:CGRect(x:0,y:0,width:1,height:700))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to:UInt8.self)
            var rows = [Range<Int>]()
            var y = 0
            while y < 700 {
                let start = y
                while y < 700 && pixels[y] > 245 { y += 1 }
                if y-start > 100 { rows.append((1960+start)..<(1960+y)) }
                y += 1
            }
            XCTAssertEqual(rows.count,4,"Use light appearance")
            print("Guide height",name,height,rows)
            return (height,rows)
        }
        let initial = try check("Initial")
        XCTAssertEqual(initial.height,347)
        var offsets = [Int]()
        for pass in 1...2 {
            globe()
            guard apple.waitForExistence(timeout:5) else { return XCTFail("Apple English must follow Ducking") }
            let system = try check("Apple"+String(pass))
            XCTAssertEqual(system.height,347)
            XCTAssertEqual(initial.rows,system.rows)
            globe()
            guard tools.waitForExistence(timeout:6) else { return XCTFail("Ducking must follow Apple English") }
            var samples = [try check("Ducking"+String(pass))]
            tapCalibrationKey(pass == 1 ? "h" : "e",in:app)
            samples.append(try check("Typed"+String(pass)))
            if pass == 1 {
                app.buttons["End editing"].tap()
                app.textFields["sample"].tap()
                XCTAssertTrue(tools.waitForExistence(timeout:5))
                samples.append(try check("Reopened"))
            }
            for sample in samples {
                XCTAssertEqual(sample.rows,system.rows)
                offsets.append(sample.height-system.height)
            }
        }
        // Keep the known discrepancy visible as one issue. Any different
        // offset, drift between samples or shift of a key face fails.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27,
           offsets.allSatisfy({ $0 == 17 }) {
            XCTExpectFailure("iOS 27 retains 17 pt above Ducking after a globe switch") {
                XCTAssertEqual(Set(offsets),[0])
            }
        } else {
            XCTAssertEqual(Set(offsets),[0])
        }
        expectText(app.textFields["sample"],"he",ignoreCase:true)
    }

    // Use a disposable simulator with Ducking selected and English next.
    @MainActor func testPracticeGlobe() throws {
        let app = try launchPractice()
        func globe() {
            app.coordinate(withNormalizedOffset:CGVector(dx:46.0/440,dy:912.0/956)).tap()
        }
        let ready = app.descendants(matching:.any)["ducking.practiceTip"].firstMatch
        let hint = app.descendants(matching:.any)["ducking.chooseKeyboard"].firstMatch
        guard ready.waitForExistence(timeout:12) else { return XCTFail("Start with Ducking") }
        let field = app.descendants(matching:.any)["ducking.practice"].firstMatch
        for c in "he" { tapCalibrationKey(c,in:app) }
        XCTAssertTrue(ready.wait(for:\.label,toEqual:"Next letter L, 3 of 5",timeout:3))
        let apple = app.keys.matching(NSPredicate(format:"label ==[c] 'h'")).firstMatch
        globe()
        XCTAssertTrue(apple.waitForExistence(timeout:6))
        XCTAssertTrue(hint.waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["ducking.addKeyboard"].exists)
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Switched"
        shot.lifetime = .keepAlways
        add(shot)
        for _ in 0..<3 {
            globe()
            if ready.waitForExistence(timeout:4) { break }
        }
        guard ready.exists else { return XCTFail("Ducking did not resume") }
        XCTAssertFalse(apple.exists)
        XCTAssertFalse(hint.exists)
        XCTAssertEqual(ready.label,"Next letter L, 3 of 5")
        XCTAssertEqual((field.value as? String)?.lowercased(),"he")
        captureScreen("ResumedLetters")
        for c in "llo" { tapCalibrationKey(c,in:app) }
        XCTAssertTrue(app.buttons["ducking.practiceAutoFill"].waitForExistence(timeout:4))
        XCTAssertEqual((field.value as? String)?.lowercased(),"hello")
    }

    @MainActor func testSkipSetup() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        let skip = app.buttons["ducking.skipCalibration"]
        XCTAssertTrue(skip.waitForExistence(timeout:5))
        skip.tap()
        XCTAssertFalse(app.staticTexts["Calibration saved"].exists)
        let practice = app.buttons["ducking.openPractice"]
        XCTAssertTrue(practice.waitForExistence(timeout:4))
        practice.tap()
        XCTAssertTrue(app.buttons["Personalize keyboard"].waitForExistence(timeout:6))
    }
    #endif

    func testAppleImport() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launch()
        let personalize = app.buttons["Personalize keyboard"]
        XCTAssertTrue(personalize.waitForExistence(timeout:8))
        personalize.tap()
        let link = app.buttons["Import from Apple"]
        XCTAssertTrue(link.waitForExistence(timeout:5))
        link.tap()
        let names = app.buttons["Choose contact names"]
        XCTAssertTrue(names.waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons["Choose text replacements"].exists)
        XCTAssertTrue(app.switches["Use iOS vocabulary"].exists)
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Apple vocabulary"
        shot.lifetime = .keepAlways
        add(shot)
        #if targetEnvironment(simulator)
        if app.staticTexts["Appleseed"].exists { throw XCTSkip("Sample already imported") }
        names.tap()
        let picker = app.navigationBars["Contacts"]
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        // Use only the simulator's built-in example. Review the two parts
        // separately and save just the surname, then undo this import.
        let sample = app.cells["John Appleseed"]
        guard sample.waitForExistence(timeout:3) else { throw XCTSkip("Needs Apple’s sample contacts") }
        sample.tap()
        picker.buttons["Done"].tap()
        let surname = app.buttons["Appleseed"]
        guard surname.waitForExistence(timeout:6) else { return XCTFail("Missing review after contact selection") }
        app.buttons["Deselect all"].tap()
        surname.tap()
        let save = app.buttons["Import 1 entry"]
        XCTAssertTrue(save.isEnabled)
        let review = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        review.name = "Review contact"
        review.lifetime = .keepAlways
        add(review)
        save.tap()
        let saved = app.staticTexts["Appleseed"]
        guard saved.waitForExistence(timeout:5) else { return XCTFail("Missing saved contact name") }
        XCTAssertFalse(app.staticTexts["John"].exists)
        saved.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        if delete.waitForExistence(timeout:2) { delete.tap() }
        XCTAssertTrue(saved.waitForNonExistence(timeout:5))
        XCTAssertTrue(names.waitForExistence(timeout:5))
        names.tap()
        XCTAssertTrue(sample.waitForExistence(timeout:6))
        picker.buttons["Done"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout:5))
        XCTAssertTrue(names.wait(for:\.isHittable,toEqual:true,timeout:4))
        #endif
    }

    @MainActor func testSetupHelp() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        app.launchArguments = ["--ducking-first-launch"]
        app.launch()
        app.buttons["ducking.skipCalibration"].tap()
        let help = app.buttons["Already on Ducking’s settings page?"].firstMatch
        XCTAssertTrue(help.waitForExistence(timeout:5))
        XCTAssertGreaterThanOrEqual(help.frame.height,44)
        captureScreen("SetupSteps")
        help.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@", "On Ducking’s settings page")).firstMatch.waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["ducking.openPractice"].isHittable)
        XCTAssertTrue(app.buttons["ducking.settings"].isHittable)
    }

    @MainActor func testSnippetEditor() throws {
        #if targetEnvironment(simulator)
        let app = try launchPractice()
        let dismiss = app.buttons["Dismiss keyboard"]
        XCTAssertTrue(dismiss.waitForExistence(timeout:6))
        dismiss.tap()
        app.buttons["Personalize keyboard"].tap()
        let link = app.buttons["Saved snippets"]
        try reveal(link,in:app)
        captureScreen("SettingsGroups")
        link.tap()
        let draft = app.descendants(matching:.any)["snippetDraft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout:5))
        guard !app.buttons["Remove snippet"].firstMatch.exists else {
            throw XCTSkip("Requires a fresh simulator with no saved snippets")
        }
        func typeSample() {
            draft.tap()
            XCTAssertTrue(app.buttons["Keyboard tools"].firstMatch.waitForExistence(timeout:4))
            app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:740.0/956)).tap()
        }
        typeSample()
        app.buttons["Save snippet"].tap()
        let remove = app.buttons["Remove snippet"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout:4))
        typeSample()
        XCTAssertTrue(app.staticTexts["This snippet is already saved."].waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Save snippet"].isEnabled)
        captureScreen("DuplicateSnippet")
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout:4))
        #else
        throw XCTSkip("Requires a disposable simulator")
        #endif
    }

    @MainActor func testFeedbackControls() throws {
        let app = try launchPractice()
        guard app.buttons["ducking.showSwipe"].waitForExistence(timeout:8) else { return XCTFail("Start with Ducking") }
        app.buttons["Dismiss keyboard"].tap()
        let open = app.buttons["Personalize keyboard"]
        open.tap()
        let sound = app.switches["Keyboard sounds"].firstMatch
        let master = app.switches["Haptic feedback"].firstMatch
        let swipe = app.switches["Faint swipe haptics"].firstMatch
        let cursor = app.switches["Cursor haptics"].firstMatch
        let done = app.navigationBars["Personalize"].buttons["Done"]
        guard cursor.waitForExistence(timeout:5) else { return XCTFail("Enable haptics on the disposable fixture") }
        captureScreen("FeedbackSettings")
        func toggle(_ control:XCUIElement) {
            control.coordinate(withNormalizedOffset:CGVector(dx:0.93,dy:0.5)).tap()
        }
        for item in [sound,swipe,cursor] {
            XCTAssertEqual(item.value as? String,"1")
            toggle(item)
            XCTAssertEqual(item.value as? String,"0")
        }
        XCTAssertEqual(master.value as? String,"1")
        toggle(master)
        XCTAssertTrue(swipe.waitForNonExistence(timeout:3))
        XCTAssertFalse(cursor.exists)
        XCTAssertTrue(sound.isHittable)
        toggle(master)
        done.tap()
        open.tap()
        XCTAssertTrue(cursor.waitForExistence(timeout:4))
        for item in [sound,swipe,cursor] {
            XCTAssertEqual(item.value as? String,"0")
            toggle(item)
            XCTAssertEqual(item.value as? String,"1")
        }
        done.tap()
    }

    @MainActor func testSpaceCursorDrag() throws {
        let (app,enter,_) = try typingFixture("lower")
        let field = app.textFields["sample"]
        enter("abcdef")
        expectText(field,"abcdef")
        func move(_ x:Double, _ target:Double) {
            let start = app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:852.0/956))
            let end = app.coordinate(withNormalizedOffset:CGVector(dx:target/440,dy:852.0/956))
            start.press(forDuration:0.52,thenDragTo:end,withVelocity:XCUIGestureVelocity(rawValue:72),thenHoldForDuration:0.2)
        }
        move(228,203)
        enter("x")
        expectText(field,"abcxdef")
        move(203,220)
        enter("y")
        expectText(field,"abcxdeyf")
    }

    func testColors() throws {
        let keyboard = XCUIApplication(bundleIdentifier:"com.yajasmalhotra.ducking")
        keyboard.launch()
        let personalize = keyboard.buttons["Personalize keyboard"]
        XCTAssertTrue(personalize.waitForExistence(timeout:8))
        personalize.tap()
        let strength = keyboard.sliders["Key intensity"]
        XCTAssertTrue(strength.waitForExistence(timeout:5))
        let testImpact = keyboard.buttons["Test key vibration"]
        XCTAssertTrue(testImpact.exists)
        testImpact.tap()
        let colors = keyboard.buttons["Keyboard colors"]
        XCTAssertTrue(colors.waitForExistence(timeout:5))
        colors.tap()
        XCTAssertTrue(keyboard.navigationBars["Keyboard colors"].waitForExistence(timeout:5))
        RunLoop.current.run(until:Date().addingTimeInterval(0.5))
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = "Keyboard colors panel"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSwipeInsertion() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--observe-insertion"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        let field = app.textFields["sample"]
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
        }
        for (word, letters, result) in [
            ("far",[(176.0,740.0),(46,740),(155,684)],"go too far"),
            ("work",[(67,684),(373,684),(155,684),(353,740)],"go to work")
        ] {
            point(220,740).tap()
            point(373,684).tap()
            point(222,852).tap()
            for (x,y) in letters { point(x,y).tap() }
            XCTAssertEqual((field.value as? String)?.lowercased(),"go "+word)
            // Move the caret back to the boundary after "Go" in the host.
            let boundary = app.staticTexts["insertionBoundary"]
            app.buttons["Move to first space"].tap()
            guard boundary.waitForExistence(timeout:2) else {
                return XCTFail("The host did not put the caret between the two words")
            }
            point(198,684).press(forDuration:0.025,thenDragTo:point(373,684),
                withVelocity:XCUIGestureVelocity(rawValue:780),thenHoldForDuration:0)
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = "Insert before "+word
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertEqual((field.value as? String)?.lowercased(),result)
            app.buttons["Clear"].tap()
        }
    }

    func testTyping() throws {
        let app = XCUIApplication()
        app.launch()
        let field = app.textFields["sample"]
        XCTAssertTrue(field.waitForExistence(timeout:8))
        guard app.frame.size == CGSize(width:440,height:956) else {
            throw XCTSkip("Requires a 440 × 956 point portrait iPhone")
        }
        // Third-party keyboards can be absent from the host's accessibility tree.
        guard app.staticTexts["keyboardShown"].waitForExistence(timeout:6), !app.keys["shift"].exists else {
            XCTFail("Select Ducking with the globe key before testing")
            return
        }
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/440,dy:y/956))
        }
        func drag(_ x:Double,_ y:Double,_ u:Double,_ v:Double,_ speed:Double,hold:Double = 0.025) {
            point(x,y).press(forDuration:hold,thenDragTo:point(u,v),
                             withVelocity:XCUIGestureVelocity(rawValue:speed),thenHoldForDuration:0)
        }
        func check(_ expected:String, line:UInt = #line) {
            let actual = (field.value as? String ?? "").lowercased().trimmingCharacters(in:.whitespaces)
            print("Expected",expected,"received",actual)
            XCTAssertEqual(actual,expected,line:line)
            app.buttons["Clear"].tap()
        }
        point(67,684).tap()
        check("w")
        drag(67,684,81,684,120,hold:0.14)
        check("w")
        // Release over the next key after holding still. A sustained
        // gesture covering the same endpoints should produce a word.
        drag(67,684,111,684,2400,hold:0.16)
        check("w")
        // Slower release over E after a stationary press.
        drag(67,684,111,684,920,hold:0.14)
        check("w")
        drag(67,684,111,684,270)
        check("we")
        drag(73,684,102,684,185)
        check("we")
        // A sustained sweep spanning just over half a key.
        drag(77,684,100,684,138)
        check("we")
        drag(47,740,88,740,300)
        check("as")
        drag(372,684,350,740,435)
        check("ok")
        drag(262,739,327,684,540)
        check("hi")
        for (keys,phrase) in [([242.0,111,46,263],"yeah ig"),([67,263,46,198],"what if")] {
            for x in keys { point(x,x == 46 || x == 263 ? 740 : 684).tap() }
            point(222,852).tap()
            drag(328,684,198,740,540)
            check(phrase)
        }
        // Replay the identical diagonal from the I/O boundary to N.
        for (keys,expected) in [
            ([(198.0,684.0),(285,684),(155,684),(308,797)],"turn on"),
            ([(394.0,740.0),(373,684),(220,740)],"log in")
        ] {
            for (x,y) in keys { point(x,y).tap() }
            point(222,852).tap()
            drag(350,684,304,797,580)
            let result = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            result.name = "Diagonal after "+expected
            result.lifetime = .keepAlways
            add(result)
            check(expected)
        }
        // Accept the first completion after one letter. K is itself
        // a protected shortcut and must still be a usable prefix.
        for (keys,expected,choiceX) in [
            ([(394.0,740.0),(111,684),(198,684),(222,852),(350,797),(111,684),(222,852),(350,740)],"let me know",198.0),
            ([(223.0,797.0),(328,684),(263,797),(111,684),(222,852),(176,797)],"vibe coding",220.0)
        ] {
            for (x,y) in keys { point(x,y).tap() }
            let preview = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            preview.name = expected
            preview.lifetime = .keepAlways
            add(preview)
            // Tap inside the completion, away from the moving divider.
            point(choiceX,634).tap()
            check(expected)
        }
        // A transposition in an unfinished word. Confirm that no text
        // changes before selecting the middle suggestion.
        for (x,y) in [(223.0,797.0),(328,684),(263,797),(111,684),(222,852),
                      (176,797),(133,740),(373,684),(328,684)] {
            point(x,y).tap()
        }
        XCTAssertEqual((field.value as? String)?.lowercased(),"vibe cdoi")
        let partial = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        partial.name = "Recovering coding after a swapped pair"
        partial.lifetime = .keepAlways
        add(partial)
        point(220,634).tap()
        check("vibe coding")
        // Omit the R of morning. Accept the contextual continuation
        // from the middle slot while the quoted input remains intact.
        for (x,y) in [(220.0,740.0),(373,684),(373,684),(133,740),(222,852),
                      (350,797),(373,684),(308,797)] {
            point(x,y).tap()
        }
        XCTAssertEqual((field.value as? String)?.lowercased(),"good mon")
        let omission = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        omission.name = "Morning after a missing R"
        omission.lifetime = .keepAlways
        add(omission)
        point(198,634).tap()
        check("good morning")
        // Identical taps for MON, a different choice in the same slot.
        for (x,y) in [(88.0,740.0),(46,740),(223,797),(111,684),(222,852),
                      (350,797),(373,684),(308,797)] {
            point(x,y).tap()
        }
        XCTAssertEqual((field.value as? String)?.lowercased(),"save mon")
        let saving = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        saving.name = "Money after save"
        saving.lifetime = .keepAlways
        add(saving)
        point(198,634).tap()
        check("save money")
        // An uninterrupted T to O stroke should stay "to" even though
        // it passes Y and the dictionary also admits "typo".
        drag(198,684,373,684,840)
        check("to")
        for (x,y) in [(67.0,684.0),(46,740),(308,797),(198,684),(222,852)] {
            point(x,y).tap()
        }
        drag(198,684,373,684,780)
        XCTAssertEqual((field.value as? String)?.lowercased(),"want to")
        let winner = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        winner.name = "Centered swipe"
        winner.lifetime = .keepAlways
        add(winner)
        point(408,797).tap()
        XCTAssertEqual((field.value as? String)?.lowercased(),"want ")
        check("want")
        // The O has no loop. Only the continuation distinguishes "too".
        point(220,740).tap() // G
        point(373,684).tap() // O
        point(222,852).tap()
        drag(198,684,373,684,780)
        point(176,740).tap() // F
        point(46,740).tap()  // A
        point(155,684).tap() // R
        let before = (field.value as? String ?? "").lowercased().trimmingCharacters(in:.whitespaces)
        XCTAssertEqual(before,"go to far")
        point(216,634).tap() // Highlighted suggestion before Space
        check("go too far")
        // Tap R near its T edge. "Are" is valid until the next word
        // supplies evidence. The keyboard must wait for a choice.
        for (x,y) in [(67.0,684.0),(111,684),(222,852),(46,740),(173,684),(111,684),
                      (222,852),(133,740),(329,684),(307,797),(307,797),(111,684),(155,684)] {
            point(x,y).tap()
        }
        XCTAssertEqual((field.value as? String ?? "").lowercased(),"we are dinner")
        point(212,634).tap()
        check("we ate dinner")
        // P → R runs through O. "Merge the" supplies the missing
        // context, and the inserted initialism must keep its casing.
        for (x,y) in [(350.0,797.0),(111,684),(155,684),(220,740),(111,684),(222,852),
                      (198,684),(263,740),(111,684),(222,852)] {
            point(x,y).tap()
        }
        drag(418,684,155,684,1250)
        let result = (field.value as? String ?? "").trimmingCharacters(in:.whitespaces)
        XCTAssertTrue(result.hasSuffix(" PR"), "Expected uppercase PR, received "+result)
        check("merge the pr")
        // Off-center starts and lifts near the M/N and F/G boundaries.
        // At this width N and M are centered on 307 and 350. Release
        // on opposite sides of the shared boundary around x = 328.
        for (x,y,u,v,expected) in [
            (54.0,747.0,336.0,792.0,"am"), (54,747,316,792,"an"),
            (323,691,190,739,"if"), (323,691,208,739,"ig"),
            (233,690,367,680,"yo")
        ] {
            drag(x,y,u,v,720)
            check(expected)
        }
        // Ignore the two-word suggestion. After a second tapped word,
        // Ducking should still offer the earlier swipe as part of a phrase.
        for (x,y) in [(220.0,740.0),(373,684),(222,852)] { point(x,y).tap() }
        drag(198,684,373,684,780)
        for (x,y) in [(176.0,740.0),(46,740),(155,684),(222,852),
                      (46,740),(67,684),(46,740),(242,684),(222,852)] {
            point(x,y).tap()
        }
        let literal = (field.value as? String ?? "").lowercased().trimmingCharacters(in:.whitespaces)
        XCTAssertEqual(literal,"go to far away")
        let delayed = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        delayed.name = "Revisiting a swipe after two tapped words"
        delayed.lifetime = .keepAlways
        add(delayed)
        point(198,634).tap()
        check("go too far away")

        // The bare grid now occupies the former wand position. Exercise it
        // from a nonempty field, where Review used to start immediately.
        point(220,740).tap()
        point(418,633).tap()
        let tools = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        tools.name = "Tools at the right edge"
        tools.lifetime = .keepAlways
        add(tools)
        point(34,631).tap()
        point(373,684).tap()
        check("go")

        // Werty is an invented name on a single straight stroke. Correct
        // the first swipe with the quoted spelling, then repeat the drag.
        drag(67,684,242,684,700)
        let first = (field.value as? String ?? "")
        XCTAssertTrue(!first.isEmpty && !first.hasSuffix(" ") && first.lowercased() != "werty")
        point(408,797).tap()
        XCTAssertTrue(["",field.placeholderValue ?? ""].contains(field.value as? String ?? ""))
        for x in [67.0,111,155,198,242] { point(x,684).tap() }
        XCTAssertEqual((field.value as? String ?? "").lowercased(),"werty")
        point(67,634).tap()
        XCTAssertEqual((field.value as? String ?? "").lowercased(),"werty ")
        drag(67,684,242,684,700)
        let learned = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        learned.name = "One corrected name"
        learned.lifetime = .keepAlways
        add(learned)
        check("werty werty")
        drag(67,684,242,684,700)
        XCTAssertNotEqual((field.value as? String ?? "").lowercased(),"werty")
    }
}

// Keep the keyboard switch separate from tests that depend on Ducking being
// selected. Run last on a disposable simulator with English next in the list.
final class VerificationSwitchTests: XCTestCase {
    @MainActor func testNumericCodeSwitch() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["--field=code"]
        app.launch()
        guard app.frame.size == CGSize(width:440,height:956) else { throw XCTSkip("Requires 440 × 956") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        let digit = app.keys["1"]
        XCTAssertFalse(digit.exists,"Ducking should be selected before using the globe")
        let field = app.textFields["sample"]
        let before = field.value as? String
        #if canImport(AppIntentsTesting) && targetEnvironment(simulator)
        // Verify both expiry and switching with a fresh offer still pending.
        if #available(iOS 27.0, *) {
            let actions = IntentDefinitions(bundleIdentifier:"com.yajasmalhotra.ducking").intents
            try await actions["OfferCodeIntent"].makeIntent(code:"007782").run()
            for (delay,name) in [(1,"Pending"),(61,"Expired")] {
                try await Task.sleep(for:.seconds(delay),tolerance:.zero)
                XCTAssertEqual(field.value as? String,before)
                let codeHelp = app.buttons["Verification code help"]
                XCTAssertTrue(codeHelp.isHittable)
                XCTAssertGreaterThanOrEqual(codeHelp.frame.width,44)
                XCTAssertEqual(app.buttons["Insert code ending in 82"].exists,name == "Pending")
                if name == "Expired" { XCTAssertGreaterThan(codeHelp.frame.width,150) }
                let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
                image.name = name
                image.lifetime = .keepAlways
                add(image)
            }
            try await actions["OfferCodeIntent"].makeIntent(code:"002563").run()
            XCTAssertTrue(app.buttons["Insert code ending in 63"].waitForExistence(timeout:4))
        }
        #endif
        app.coordinate(withNormalizedOffset:CGVector(dx:46.0/440,dy:912.0/956)).tap()
        XCTAssertTrue(digit.waitForExistence(timeout:5))
        XCTAssertEqual(field.value as? String,before)
        #if canImport(AppIntentsTesting) && targetEnvironment(simulator)
        if #available(iOS 27.0, *) {
            // Switching keyboard must not redeem or copy the pending code.
            let bundle = "com.yajasmalhotra.ducking"
            let guide = XCUIApplication(bundleIdentifier:bundle)
            let actions = IntentDefinitions(bundleIdentifier:bundle).intents
            try await actions["OpenDuckingAutoFill"].makeIntent().run()
            let discard = guide.buttons["Discard code ending in 63"]
            XCTAssertTrue(discard.waitForExistence(timeout:6))
            if !discard.isHittable { guide.swipeUp() }
            discard.tap()
            XCTAssertTrue(discard.waitForNonExistence(timeout:3))
        }
        #endif
    }
}
