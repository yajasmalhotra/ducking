import SwiftUI

struct Board: View {
    @ObservedObject var typing: Typing
    var switcher: AnyView? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var pending: Transfer?
    @State private var emoji = false
    @State private var trail = [CGPoint]()
    @State private var repeating: Task<Void,Never>?
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? .white : .black }
    private var accent: Color { Color.blue }
    private var key: Color { dark ? Color(white:0.31) : .white }
    private var control: Color { dark ? Color(white:0.22) : Color(white:0.78) }
    private var rows: [String] {
        if !typing.symbols { return Layout.rows }
        return typing.alternate ? ["[]{}#%^*+=","_\\|~<>€£¥",".,?!'•…"] : ["1234567890","-/:;()$&@",".,?!'\"+"]
    }
    private func tile(_ label: String, icon: Bool = false, fill: Color? = nil) -> some View {
        Group {
            if icon { Image(systemName:label).font(.system(size:21,weight:.regular)) }
            else { Text(label).font(.system(size:label.count > 1 ? 17 : (label.first?.isLowercase == true ? 25 : 22))) }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background((fill ?? key).opacity(reduceTransparency ? 1 : (dark ? 0.76 : 0.84)),
                    in:RoundedRectangle(cornerRadius:9,style:.continuous))
        .overlay {
            RoundedRectangle(cornerRadius:9,style:.continuous)
                .strokeBorder(.white.opacity(dark ? 0.10 : 0.34),lineWidth:0.5)
                .allowsHitTesting(false)
        }
        .shadow(color:.black.opacity(0.13),radius:0.4,y:0.65)
        .padding(.horizontal,2.7).padding(.vertical,4)
        .contentShape(Rectangle())
    }
    private func letter(at p: CGPoint, width: CGFloat, height: CGFloat) -> String {
        let y = min(2,max(0,Int(p.y/height)))
        let row = Array(rows[y])
        let x = Int(p.x/width - (10-Double(row.count))/2)
        return String(row[min(row.count-1,max(0,x))])
    }
    private func commit(_ path: [CGPoint], width w: CGFloat, height h: CGFloat, time: Double) {
        guard let start = path.first else { return }
        let first = letter(at:start,width:w,height:h)
        let points = path.map { Point($0.x/w,$0.y/h) }
        if !typing.symbols, let a = points.first, points.contains(where:{ a.distance($0)>0.76 }) {
            typing.swipe(points,fallback:first)
        } else { typing.tap(first,at:points.first,now:time) }
    }
    private func drag(_ w: CGFloat, _ h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance:0).onChanged { value in
            if trail.isEmpty { trail = [value.startLocation] }
            trail.append(value.location)
        }.onEnded { value in
            defer { trail = [] }
            commit(trail+[value.location],width:w,height:h,time:ProcessInfo.processInfo.systemUptime)
        }
    }
    private func grid(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            ForEach(0..<3,id:\.self) { y in
                let row = Array(rows[y])
                ForEach(row.indices,id:\.self) { x in
                    let s = String(row[x])
                    let pressed = trail.last.map { letter(at:$0,width:w,height:h) == s } ?? false
                    tile(typing.shift ? s.uppercased() : s,fill:pressed ? accent : key)
                        .foregroundStyle(pressed ? Color.white : ink)
                        .frame(width:w,height:h)
                        .position(x:(Double(x)+(11-Double(row.count))/2)*w,y:(Double(y)+0.5)*h)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { typing.tap(s) }
                }
            }
            if trail.count > 1 && !typing.symbols {
                Path { path in path.addLines(Array(trail.suffix(55))) }
                    .stroke(accent.opacity(0.6),style:StrokeStyle(lineWidth:6,lineCap:.round,lineJoin:.round))
                    .allowsHitTesting(false)
            }
        }
        .frame(width:10*w,height:3*h)
        .contentShape(Rectangle())
        #if os(iOS)
        .overlay {
            ContactSurface(show:{ trail = $0 },commit:{ commit($0,width:w,height:h,time:$1) })
        }
        #else
        .gesture(drag(w,h))
        #endif
        .overlay(alignment:.bottom) {
            HStack(spacing:0) {
                Button {
                    if typing.symbols { typing.alternate.toggle() } else { typing.toggleShift() }
                } label: {
                    tile(typing.symbols ? (typing.alternate ? "123" : "#+=") : (typing.capsLock ? "capslock.fill" : (typing.shift ? "shift.fill" : "shift")),
                         icon:!typing.symbols,fill:typing.shift && !typing.symbols ? key : control)
                }.frame(width:1.5*w)
                Spacer()
                tile("delete.left",icon:true,fill:control).frame(width:1.5*w)
                    .accessibilityLabel("Delete").accessibilityAddTraits(.isButton)
                    .accessibilityAction { typing.backspace() }
                    .gesture(DragGesture(minimumDistance:0).onChanged { _ in
                        guard repeating == nil else { return }
                        typing.backspace()
                        repeating = Task { @MainActor in
                            try? await Task.sleep(nanoseconds:420_000_000)
                            while !Task.isCancelled {
                                typing.backspace()
                                try? await Task.sleep(nanoseconds:85_000_000)
                            }
                        }
                    }.onEnded { _ in stopDelete() })
            }.frame(height:h)
        }
    }
    private func stopDelete() { repeating?.cancel(); repeating = nil }
    var body: some View {
        GeometryReader { bounds in
            let w = bounds.size.width/10
            let h = (bounds.size.height-44)/4
            VStack(spacing:0) {
                HStack(spacing:0) {
                    if let pending {
                        Button {
                            if let fresh = Transfer.read(), fresh.id == pending.id {
                                UserDefaults.standard.set(fresh.id.uuidString,forKey:"ducking.dismissed")
                                typing.endSession()
                                typing.insert(fresh.text)
                                typing.refresh()
                            }
                            self.pending = nil
                        } label: {
                            Label("Insert dictation",systemImage:"waveform").frame(maxWidth:.infinity)
                        }.buttonStyle(.glass)
                        Button {
                            UserDefaults.standard.set(pending.id.uuidString,forKey:"ducking.dismissed")
                            self.pending = nil
                        } label: {
                            Image(systemName:"xmark").frame(width:44,height:44)
                        }.accessibilityLabel("Dismiss dictation")
                    } else {
                    if typing.options.isEmpty {
                        Color.clear
                    }
                    ForEach(Array(typing.displayedOptions.enumerated()),id:\.offset) { i,word in
                        if i > 0 { Divider().frame(height:23) }
                        Button { typing.choose(word) } label: {
                            Text(word == typing.literal ? "“"+word+"”" : word).lineLimit(1).minimumScaleFactor(0.65)
                                .font(.system(size:17,weight:.regular))
                                .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                        }
                    }
                    }
                }.frame(height:44)
                if emoji {
                    ScrollView(.horizontal,showsIndicators:false) {
                        LazyHGrid(rows:Array(repeating:GridItem(.fixed(h),spacing:0),count:3),spacing:0) {
                            ForEach(Array("😂❤️😭🤣🥹😍😊🙏🔥🥰💀✨🙌🤔🫶😅😎🥲😄😬😔😘😁🥳😌😜😮‍💨🫡😩🙃🤦‍♀️💯👍👀💪🤝🎉👏👌🤷‍♂️😏👋✅😆😳🤗🥺🌹🫠😇💙💕😢🤍🥶😋🫣🤞🌎☕️🚀🍕🎵⚡️"),id:\.self) { c in
                                Button { typing.tap(String(c)) } label: {
                                    Text(String(c)).font(.system(size:30)).frame(width:46,height:h)
                                }
                            }
                        }
                    }.frame(height:h*3)
                } else { grid(w,h) }
                HStack(spacing:0) {
                    Button { if emoji { emoji = false; typing.symbols = false } else { typing.symbols.toggle() }; typing.alternate = false } label: {
                        tile(typing.symbols || emoji ? "ABC" : "123",fill:control)
                    }.frame(width:w*1.32)
                    .contextMenu {
                        Button("Reset touch learning",role:.destructive) { typing.resetTouchLearning() }
                        Button("Reset correction memory",role:.destructive) { typing.resetPreferences() }
                    }
                    if let switcher { switcher.frame(width:w*1.12) }
                    Button { if emoji { typing.backspace() } else { emoji = true } } label: {
                        tile(emoji ? "delete.left" : "face.smiling",icon:true,fill:control)
                    }.frame(width:1.22*w)
                    Button { typing.tap(" ") } label: { tile(" ").accessibilityLabel("Space") }
                    Button { typing.tap("\n") } label: {
                        tile("return",icon:true,fill:control).accessibilityLabel("Return")
                    }.frame(width:w*2.45)
                }.frame(height:h)
            }
        }
        .buttonStyle(.plain).foregroundStyle(ink)
        .padding(.horizontal,3)
        .padding(.bottom,3)
        .modifier(KeyboardMaterial(opaque:reduceTransparency,dark:dark))
        .task {
            #if os(iOS)
            while !Task.isCancelled {
                if let item = Transfer.read(),
                   item.id.uuidString != UserDefaults.standard.string(forKey:"ducking.dismissed") {
                    pending = item
                } else { pending = nil; return }
                try? await Task.sleep(for:.seconds(1))
            }
            #endif
        }
        .onDisappear { stopDelete() }
    }
}

#if os(iOS)
import UIKit

// A second thumb often lands before the first lifts. Commit the older
// contact first, then start a new path instead of merging the two strokes.
private struct ContactSurface: UIViewRepresentable {
    let show: ([CGPoint]) -> Void
    let commit: ([CGPoint],Double) -> Void
    func makeUIView(context: Context) -> Contacts {
        let v = Contacts()
        v.isMultipleTouchEnabled = true
        v.isAccessibilityElement = false
        return v
    }
    func updateUIView(_ v: Contacts, context: Context) {
        v.show = show
        v.commit = commit
    }
    final class Contacts: UIView {
        var show: (([CGPoint]) -> Void)?
        var commit: (([CGPoint],Double) -> Void)?
        private var active: UITouch?
        private var path = [CGPoint]()
        private var began = 0.0
        private func finish() {
            guard active != nil else { return }
            let samples = path
            path.removeAll()
            active = nil
            show?([])
            commit?(samples,began)
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches.sorted(by:{ $0.timestamp < $1.timestamp }) {
                finish()
                active = touch
                began = touch.timestamp
                path = [touch.location(in:self)]
                show?(path)
            }
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let t = active, touches.contains(t) else { return }
            if path.count < 512 { path.append(t.location(in:self)) }
            show?(path)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let t = active, touches.contains(t) else { return }
            path.append(t.location(in:self))
            finish()
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let t = active, touches.contains(t) else { return }
            path = []
            active = nil
            show?([])
        }
    }
}
#endif

private struct KeyboardMaterial: ViewModifier {
    let opaque: Bool
    let dark: Bool
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:21,style:.continuous)
        if opaque {
            content.background(dark ? Color(white:0.15) : Color(white:0.87),in:shape)
        } else {
            content.background { Color.clear.glassEffect(.regular,in:shape) }
        }
    }
}
