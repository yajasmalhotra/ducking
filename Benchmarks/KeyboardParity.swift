import XCTest

// Run in place of Tests/Host/KeyboardUITests.swift in a temporary copy
// of the host project. Use an empty field on a 402 × 874 pt simulator
// with a single active English layout. Dismiss QuickPath onboarding first.
// Compare the BEHAVIOR lines from the two runs, including whitespace.
// The last Shift probe starts in symbols after the period. Use a fresh
// alphabetic field for caps lock.

final class KeyboardUITests: XCTestCase {
    func testCompare() throws {
        let app = XCUIApplication()
        app.launch()
        guard app.frame.size == CGSize(width:402,height:874) else { throw XCTSkip("Requires 402 by 874") }
        XCTAssertTrue(app.staticTexts["keyboardShown"].waitForExistence(timeout:8))
        let field = app.textFields["sample"]
        func point(_ x:Double,_ y:Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset:CGVector(dx:x/402,dy:y/874))
        }
        let space = point(200,780), del = point(372,728)
        func letters(_ text:String) {
            for c in text {
                for (row,keys) in ["qwertyuiop","asdfghjkl","zxcvbnm"].enumerated() {
                    if let i = Array(keys).firstIndex(of:c) {
                        point(201+(Double(i)-Double(keys.count-1)/2)*39.5,619+54*Double(row)).tap()
                    }
                }
            }
        }
        func log(_ name:String, clear:Bool=false) {
            Thread.sleep(forTimeInterval:0.18)
            let val = field.value as? String ?? ""
            print("BEHAVIOR",name,(val == field.placeholderValue ? "" : val).debugDescription)
            if clear { app.buttons["Clear"].tap() }
        }
        func swipe() {
            point(181,619).press(forDuration:0.025,thenDragTo:point(339,619),withVelocity:720,thenHoldForDuration:0)
        }
        log("start")
        letters("hi"); log("typed")
        space.doubleTap();log("doubleSpace")
        del.tap();log("periodDelete",clear:true)
        letters("teh"); space.tap(); log("typo")
        del.tap(); log("typoDelete")
        space.tap(); log("retry",clear:true)
        swipe();log("swipe")
        letters("hi");log("swipeTap")
        del.tap();log("tapDelete",clear:true)
        letters("go");space.tap();swipe();log("second")
        del.tap();log("swipeDelete",clear:true)
        swipe();space.tap();log("swipeSpace",clear:true)
        letters("hello");space.tap();del.press(forDuration:0.60);log("held",clear:true)
        letters("hi");point(26,781).tap();point(82,727).tap();log("period")
        space.tap();letters("a");log("newSentence",clear:true)
        for d in [0.4,0.55,0.9] {
            letters("hello");space.tap();del.press(forDuration:d);log("held"+String(d),clear:true)
        }
        swipe();swipe();log("twoSwipes");del.tap();log("twoDelete",clear:true)
        swipe();point(26,781).tap();point(82,727).tap();log("swipePeriod",clear:true)
        point(28,727).doubleTap();letters("hi");log("caps",clear:true)
    }
}
