import SwiftUI

// Only compiled into a standalone simulator fixture. Exercise the mounted
// Board without relying on XCTest to deliver two taps less than 80 ms apart.
@main struct PreviewProbe: App {
    static let panels = CommandLine.arguments.contains("--panels")
    @StateObject private var editor = Typing(url:nil,defaults:nil)
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(uiColor:.systemGroupedBackground).ignoresSafeArea()
                Board(typing:editor,systemBackdrop:true)
                    .frame(width:Self.panels ? 402 : nil,height:Self.panels ? 253 : 272)
                    .background(Color(uiColor:.systemGray5))
            }
        }
    }
}

extension Board {
    @MainActor func exercise(_ w:CGFloat, _ h:CGFloat) async {
        if CommandLine.arguments.contains("--refresh") {
            await exerciseLabels(w,h)
            return
        }
        var actual = "", expected = ""
        typing.context = { actual }
        typing.insert = { actual += $0 }
        typing.capitalize = false
        typing.refresh()
        var failures = [String]()
        func wait(_ ms:Int) async { try? await Task.sleep(for:.milliseconds(ms)) }
        func press(_ col:Int, _ duration:Int) async {
            let point = CGPoint(x:(Double(col)+0.5)*w,y:0.5*h)
            let now = ProcessInfo.processInfo.systemUptime
            contact([point],w,h)
            let id = bubble?.id
            if duration > 0 { await wait(duration) }
            if bubble?.id != id || id == nil { failures.append("hidden during press") }
            commit([point],w,h,now,Double(duration)/1000,rollover:true)
            contact([],w,h)
            expected.append(Array(Layout.rows[0])[col])
        }
        await wait(1100)
        for col in [0,9,4] {
            await press(col,285)
            await wait(250)
            if bubble != nil { failures.append("stale preview") }
        }
        for (down,up) in [(35,38),(20,28),(0,32)] {
            for col in [0,0,9,1,8,2,7,3,6,4,5] {
                await press(col,down)
                await wait(up)
            }
            await wait(200)
            if bubble != nil { failures.append("stale rollover") }
        }
        let start = CGPoint(x:w*2.5,y:h*0.5)
        contact([start],w,h)
        contact([start,CGPoint(x:w*5.5,y:h*0.5)],w,h)
        if bubble != nil { failures.append("swipe") }
        contact([],w,h)
        contact([start],w,h)
        await wait(550)
        if choices.isEmpty { failures.append("missing accent strip") }
        contact([],w,h)
        if bubble != nil || !choices.isEmpty { failures.append("cancelled accent") }
        var settings = Preferences()
        settings.previews = false
        typing.apply(settings)
        await press(1,210)
        if bubble != nil { failures.append("disabled") }
        if actual != expected { failures.append("wrong input") }
        let result = failures.isEmpty ? "PASS" : failures.joined(separator:", ")
        try? result.write(to:URL.cachesDirectory.appending(path:"preview.txt"),atomically:true,encoding:.utf8)
    }
}

// The grid disappears on entry to emoji. Drive this sequence from the
// enclosing board so its task and frame observations survive the switch.
@MainActor enum PanelTrace {
    static var frame:CGRect?
    static var changed = false

    static func record(_ rect:CGRect) {
        if let frame, frame != rect { changed = true }
        frame = rect
    }
}

extension Board {
    @MainActor func exercisePanels() async {
        var text = "abcdefghijk"
        typing.context = { text }
        typing.erase = { if !text.isEmpty { text.removeLast() } }
        typing.insert = { text += $0 }
        var settings = Preferences()
        settings.deleteDelay = 120
        typing.apply(settings)
        var failures = [String]()
        func wait(_ ms:Int) async { try? await Task.sleep(for:.milliseconds(ms)) }
        await wait(900)
        guard !Task.isCancelled else { return }
        PanelTrace.changed = false
        if PanelTrace.frame?.height != 50 { failures.append("unexpected bottom row") }
        openEmoji()
        await wait(550)
        deleteChanged(0)
        await wait(35)
        changeLayout()
        await wait(560)
        if text != "abcdefghij" || repeating != nil { failures.append("delete continued after ABC") }
        stopGestures()
        toolsOpen = true
        await wait(450)
        choosingShortcut = true
        await wait(400)
        choosingShortcut = false
        await wait(400)
        toolsOpen = false
        await wait(250)
        if PanelTrace.changed { failures.append("spacebar moved") }
        if emoji || typing.symbols || typing.alternate { failures.append("wrong input mode") }
        guard !Task.isCancelled else { return }
        let result = failures.isEmpty ? "PASS" : failures.joined(separator:", ")
        try? result.write(to:URL.cachesDirectory.appending(path:"panels.txt"),atomically:true,encoding:.utf8)
    }
}

// Count SwiftUI view construction in the temporary simulator source.
// These counts are independent of the number of frames the GPU draws.
@MainActor enum FaceTrace {
    static var frames = [Int:CGRect]()
    static func aligned(_ w:CGFloat, _ h:CGFloat) -> Bool {
        guard let first = frames[0] else { return false }
        for (y,count) in [10,9,7].enumerated() {
            for x in 0..<count {
                guard let frame = frames[10*y+x],
                      abs(frame.width-w) < 1, abs(frame.height-h) < 1,
                      abs(frame.midY-first.midY-CGFloat(y)*h) < 1,
                      abs(frame.midX-first.midX-(CGFloat(x)+CGFloat(10-count)/2)*w) < 1 else { return false }
            }
        }
        return true
    }
    static var updates = 0, labels = 0
    static func board() { updates += 1 }
    static func label() { labels += 1 }
}

extension Board {
    @MainActor func exerciseLabels(_ w:CGFloat, _ h:CGFloat) async {
        func settle() async { try? await Task.sleep(for:.milliseconds(80)) }
        try? await Task.sleep(for:.milliseconds(750))
        let start = FaceTrace.updates, initial = FaceTrace.labels
        for i in 0..<20 {
            typing.options = i.isMultiple(of:2) ? ["the","and","to"] : ["in","of","for"]
            await settle()
        }
        let updates = FaceTrace.updates-start, labels = FaceTrace.labels-initial
        var result = "board=\(updates) labels=\(labels)"
        if !FaceTrace.aligned(w,h) { result += " misaligned" }
        // A frozen view that ignores real changes is not a speedup.
        for change in 0..<6 {
            let before = FaceTrace.labels
            switch change {
            case 0: typing.shift.toggle()
            case 1: typing.symbols = true
            case 2: typing.alternate = true
            case 3: typing.symbols = false
            case 4: trackpad = true
            default: trackpad = false
            }
            await settle()
            if !FaceTrace.aligned(w,h) { result += " misaligned" }
            if FaceTrace.labels-before < 26 { result += " missed=\(change)" }
        }
        guard !Task.isCancelled else { return }
        try? result.write(to:URL.cachesDirectory.appending(path:"refresh.txt"),atomically:true,encoding:.utf8)
    }
}
