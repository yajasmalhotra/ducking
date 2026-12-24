import SwiftUI

// Only compiled into a standalone simulator fixture. Exercise the mounted
// Board without relying on XCTest to deliver two taps less than 80 ms apart.
@main struct PreviewProbe: App {
    @StateObject private var editor = Typing(url:nil,defaults:nil)
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(uiColor:.systemGroupedBackground).ignoresSafeArea()
                Board(typing:editor,systemBackdrop:true)
                    .frame(height:272)
                    .background(Color(uiColor:.systemGray5))
            }
        }
    }
}

extension Board {
    @MainActor func exercise(_ w:CGFloat, _ h:CGFloat) async {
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
