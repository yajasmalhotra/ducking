import SwiftUI

struct Board: View {
    @ObservedObject var typing: Typing
    var switcher: AnyView? = nil
    var target: Character?
    var calibrationTap: ((Point,Double)->Void)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var pending: Transfer?
    @State private var emoji = false
    @State private var trail = [CGPoint]()
    @State private var holding: Task<Void,Never>?
    @State private var fading: Task<Void,Never>?
    @State private var bubble: Bubble?
    @State private var choices = [String]()
    @State private var choice = 0
    @State private var spaceTimer: Task<Void,Never>?
    @State private var trackpad = false
    @State private var anchor = 0.0
    @State private var offset = 0
    @State private var repeating: Task<Void,Never>?
    @State private var didRepeat = false
    @State private var words = 0
    @GestureState private var spaceDown = false
    @GestureState private var deleteDown = false
    @State private var impact = 0
    @State private var tick = 0
    @State private var supportsReview = false
    private struct Bubble {
        let label: String
        let center: CGPoint
    }
    private func feedback(selection:Bool = false) {
        guard typing.preferences.haptics else { return }
        if selection { tick += 1 } else { impact += 1 }
    }
    private var calibrating: Bool { calibrationTap != nil }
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
    private func show(_ path:[CGPoint], _ w:CGFloat, _ h:CGFloat) {
        guard let start = path.first, let end = path.last else {
            holding?.cancel()
            trail = []
            choices = []
            fading?.cancel()
            fading = Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(62))
                if !Task.isCancelled { bubble = nil }
            }
            return
        }
        if trail.isEmpty {
            feedback()
            fading?.cancel()
            let raw = letter(at:start,width:w,height:h)
            let y = min(2,max(0,Int(start.y/h)))
            let row = Array(rows[y])
            let x = row.firstIndex(of:raw.first!) ?? 0
            let center = CGPoint(x:(Double(x)+(11-Double(row.count))/2)*w,y:(Double(y)+0.5)*h)
            let shifted = typing.shift && !typing.symbols
            bubble = Bubble(label:shifted ? raw.uppercased() : raw,center:center)
            let items = Editing.alternatives(raw,shifted:shifted)
            holding?.cancel()
            if !calibrating && !items.isEmpty {
                holding = Task { @MainActor in
                    try? await Task.sleep(for:.milliseconds(390))
                    guard !Task.isCancelled else { return }
                    choice = 0
                    choices = items
                    feedback(selection:true)
                }
            }
        }
        trail = path
        if choices.isEmpty {
            if hypot(start.x-end.x,start.y-end.y) > 0.43*w {
                holding?.cancel()
                bubble = nil
            }
        } else if let bubble {
            let direction = bubble.center.x > 5*w ? -1.0 : 1.0
            let next = min(choices.count-1,max(0,Int(((end.x-start.x)*direction/w).rounded())))
            if next != choice { choice = next; feedback(selection:true) }
        }
    }
    @ViewBuilder private func preview(_ w:CGFloat, _ h:CGFloat) -> some View {
        if let bubble, !trackpad {
            let center = bubble.center
            let height = min(50,h+4)
            let y = center.y-h/2+6-height/2
            if !choices.isEmpty {
                let reverse = center.x > 5*w
                let width = Double(choices.count)*w+8
                let x = center.x + (reverse ? -1.0 : 1.0)*(width-w-8)/2
                HStack(spacing:0) {
                    ForEach(choices.indices,id:\.self) { i in
                        let index = reverse ? choices.count-1-i : i
                        Text(choices[index]).font(.title2).frame(width:w,height:height-8)
                            .foregroundStyle(index == choice ? Color.white : ink)
                            .background(index == choice ? accent : .clear,in:RoundedRectangle(cornerRadius:8))
                    }
                }.padding(4).background(key,in:RoundedRectangle(cornerRadius:12))
                 .shadow(color:.black.opacity(0.24),radius:4,y:2)
                 .position(x:min(10*w-width/2,max(width/2,x)),y:y)
            } else if typing.preferences.previews {
                let width = min(62,w*1.6)
                ZStack {
                    RoundedRectangle(cornerRadius:9).fill(key)
                        .frame(width:w-5,height:h+8).position(x:center.x,y:center.y-7)
                    Text(bubble.label).font(.system(size:33)).frame(width:width,height:height)
                        .background(key,in:RoundedRectangle(cornerRadius:12))
                        .position(x:min(10*w-width/2,max(width/2,center.x)),y:y)
                }.compositingGroup().shadow(color:.black.opacity(0.22),radius:3,y:1)
            }
        }
    }
    private func commit(_ path:[CGPoint], _ w:CGFloat, _ h:CGFloat, _ time:Double) {
        guard let start = path.first, !trackpad else { return }
        let first = letter(at:start,width:w,height:h)
        let points = path.map { Point($0.x/w,$0.y/h) }
        if let calibrationTap { calibrationTap(points[0],time); return }
        if !choices.isEmpty {
            show(path,w,h)
            typing.tap(choices[choice])
            bubble = nil
        } else if !typing.symbols, !typing.field.literal, points.contains(where:{ points[0].distance($0)>0.76 }) {
            typing.swipe(points,fallback:first)
        } else { typing.tap(first,at:points[0],now:time) }
    }
    private func drag(_ w:CGFloat, _ h:CGFloat) -> some Gesture {
        DragGesture(minimumDistance:0).onChanged { value in
            show((trail.isEmpty ? [value.startLocation] : trail)+[value.location],w,h)
        }.onEnded { value in
            commit(trail+[value.location],w,h,ProcessInfo.processInfo.systemUptime)
            show([],w,h)
        }
    }
    private func grid(_ w:CGFloat, _ h:CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            ForEach(0..<3,id:\.self) { y in
                let row = Array(rows[y])
                ForEach(row.indices,id:\.self) { x in
                    let s = String(row[x])
                    let pressed = trail.last.map { letter(at:$0,width:w,height:h) == s } ?? false
                    let highlighted = target == row[x] || (pressed && bubble == nil)
                    tile(trackpad ? "" : (typing.shift ? s.uppercased() : s),fill:highlighted ? accent : key)
                        .foregroundStyle(highlighted ? Color.white : ink)
                        .frame(width:w,height:h)
                        .position(x:(Double(x)+(11-Double(row.count))/2)*w,y:(Double(y)+0.5)*h)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { if !calibrating { typing.tap(s) } }
                }
            }
            if trail.count > 1 && bubble == nil && choices.isEmpty && !typing.symbols && !typing.field.literal && !calibrating {
                Path { path in path.addLines(Array(trail.suffix(55))) }
                    .stroke(accent.opacity(0.6),style:StrokeStyle(lineWidth:6,lineCap:.round,lineJoin:.round))
                    .allowsHitTesting(false)
            }
        }
        .frame(width:10*w,height:3*h)
        .contentShape(Rectangle())
        #if os(iOS)
        .overlay {
            ContactSurface(show:{ show($0,w,h) },commit:{ commit($0,w,h,$1) })
        }
        #else
        .gesture(drag(w,h))
        #endif
        .overlay(alignment:.bottom) {
            HStack(spacing:0) {
                Button {
                    feedback()
                    if typing.symbols { typing.alternate.toggle() } else { typing.toggleShift() }
                } label: {
                    tile(typing.symbols ? (typing.alternate ? "123" : "#+=") : (typing.capsLock ? "capslock.fill" : (typing.shift ? "shift.fill" : "shift")),
                         icon:!typing.symbols,fill:typing.shift && !typing.symbols ? key : control)
                }.frame(width:1.5*w)
                Spacer()
                deleteKey.frame(width:1.5*w)
            }.frame(height:h).disabled(calibrating || trackpad)
        }
        .overlay { preview(w,h).allowsHitTesting(false).accessibilityHidden(true) }
        .zIndex(1)
    }

    private var deleteKey: some View {
        tile(deleteDown ? "delete.left.fill" : "delete.left",icon:true,fill:deleteDown ? key : control)
            .accessibilityLabel("Delete").accessibilityAddTraits(.isButton)
            .accessibilityAction { typing.backspace() }
            .accessibilityAction(named:"Delete word") { typing.deleteWord() }
            .gesture(DragGesture(minimumDistance:0).updating($deleteDown) { _,down,_ in down = true }
                .onChanged { value in
                    if repeating == nil {
                        feedback()
                        repeating = Task { @MainActor in
                            try? await Task.sleep(for:.milliseconds(390))
                            var count = 0
                            while !Task.isCancelled {
                                didRepeat = true
                                typing.backspace()
                                count += 1
                                try? await Task.sleep(for:.milliseconds(count < 10 ? 85 : 48))
                            }
                        }
                    }
                    let steps = Editing.deleteSteps(-value.translation.width)
                    if steps > words {
                        repeating?.cancel()
                        while words < steps {
                            typing.deleteWord(continuing:words > 0)
                            words += 1
                            feedback(selection:true)
                        }
                    }
                }.onEnded { _ in
                    if words == 0 && !didRepeat { typing.backspace() }
                    stopDelete()
                })
            .onChange(of:deleteDown) { _,down in if !down { stopDelete() } }
    }
    private func stopDelete() {
        repeating?.cancel()
        repeating = nil
        didRepeat = false
        words = 0
    }
    private var spaceKey: some View {
        tile(trackpad ? " " : "space",fill:spaceDown ? control : key)
            .accessibilityLabel("Space").accessibilityAddTraits(.isButton)
            .accessibilityAction { typing.tap(" ") }
            .accessibilityAdjustableAction { typing.moveCursor($0 == .increment ? 1 : -1) }
            .gesture(DragGesture(minimumDistance:0).updating($spaceDown) { _,down,_ in down = true }
                .onChanged { value in
                    if spaceTimer == nil {
                        feedback()
                        spaceTimer = Task { @MainActor in
                            try? await Task.sleep(for:.milliseconds(320))
                            guard !Task.isCancelled else { return }
                            trackpad = true
                            feedback(selection:true)
                        }
                    }
                    if !trackpad { anchor = value.translation.width; return }
                    let steps = Editing.cursorSteps(value.translation.width-anchor)
                    if steps != offset { typing.moveCursor(steps-offset); offset = steps }
                }.onEnded { _ in
                    if !trackpad { typing.tap(" ") }
                    stopSpace()
                })
            .onChange(of:spaceDown) { _,down in if !down { stopSpace() } }
    }
    private func stopSpace() {
        spaceTimer?.cancel()
        spaceTimer = nil
        trackpad = false
        offset = 0
    }
    private var strip: some View {
        HStack(spacing:0) {
            if calibrating {
                if let target { Text("Tap "+String(target).uppercased()).font(.headline) }
            } else if trackpad {
                Image(systemName:"arrow.left.and.right").foregroundStyle(.secondary)
            } else if typing.reviewing || typing.review != nil || typing.reviewError {
                if typing.reviewError { Text("Review unavailable") }
                if typing.reviewing { ProgressView().controlSize(.small); Text("Checking…").padding(.leading,8) }
                if let review = typing.review {
                    if review.isEmpty { Text("No suggested edits") }
                    else {
                        ScrollView(.horizontal,showsIndicators:false) {
                            Text(review).lineLimit(1).padding(.leading,10)
                        }
                        Button { feedback(); typing.acceptReview() } label: {
                            Image(systemName:"checkmark.circle.fill").frame(width:44,height:44)
                        }.foregroundStyle(accent).accessibilityLabel("Apply edit")
                    }
                }
                Button { typing.cancelReview() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44)
                }.accessibilityLabel("Cancel review")
            } else if let pending {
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
                if typing.canUndo {
                    Button { feedback(); typing.undoLast() } label: {
                        Image(systemName:"arrow.uturn.backward").frame(width:40,height:44)
                    }.accessibilityLabel("Undo last edit")
                }
                if typing.options.isEmpty { Color.clear }
                ForEach(Array(typing.displayedOptions.enumerated()),id:\.offset) { i,word in
                    if i > 0 { Divider().frame(height:23) }
                    Button { feedback(); typing.choose(word) } label: {
                        Text(word == typing.literal ? "“"+word+"”" : word).lineLimit(1).minimumScaleFactor(0.65)
                            .font(.system(size:17)).frame(maxWidth:.infinity,maxHeight:.infinity)
                            .contentShape(Rectangle())
                    }
                }
                if supportsReview && typing.canReview {
                    Button { feedback(); typing.proofread() } label: {
                        Image(systemName:"wand.and.stars").frame(width:40,height:44)
                    }.accessibilityLabel("Proofread last sentence on device")
                }
            }
        }.frame(maxWidth:.infinity).frame(height:44)
    }

    private func bottom(_ w:CGFloat, _ h:CGFloat) -> some View {
        HStack(spacing:0) {
            Button {
                feedback()
                if emoji { emoji = false; typing.symbols = false } else { typing.symbols.toggle() }
                typing.alternate = false
            } label: { tile(typing.symbols || emoji ? "ABC" : "123",fill:control) }
            .frame(width:w*1.32)
            .contextMenu {
                Button("Reset touch learning",role:.destructive) { typing.resetTouchLearning() }
                Button("Reset correction memory",role:.destructive) { typing.resetPreferences() }
            }
            if let switcher { switcher.frame(width:w*1.12) }
            if !typing.field.literal {
                Button { feedback(); if emoji { typing.backspace() } else { emoji = true } } label: {
                    tile(emoji ? "delete.left" : "face.smiling",icon:true,fill:control)
                }.frame(width:1.22*w)
            }
            spaceKey
            if typing.field.literal {
                let shortcut = typing.field == .email ? "@" : "/"
                Button { feedback(); typing.tap(shortcut) } label: { tile(shortcut) }.frame(width:w)
                Button { feedback(); typing.tap(".") } label: { tile(".") }.frame(width:w)
            }
            Button { feedback(); typing.tap("\n") } label: {
                let plain = typing.returnLabel == "return"
                tile(typing.returnLabel,icon:plain,fill:plain ? control : accent)
                    .foregroundStyle(plain ? ink : Color.white).accessibilityLabel(typing.returnLabel)
            }.frame(width:w*2.25)
        }.frame(height:h).disabled(calibrating)
    }
    private func numbers(_ h:CGFloat) -> some View {
        VStack(spacing:0) {
            ForEach(0..<3,id:\.self) { y in
                HStack(spacing:0) {
                    ForEach(1..<4,id:\.self) { x in
                        let digit = String(y*3+x)
                        Button { feedback(); typing.tap(digit) } label: { tile(digit) }
                    }
                }.frame(height:h)
            }
            HStack(spacing:0) {
                if typing.field == .decimal {
                    let decimal = Locale.current.decimalSeparator ?? "."
                    Button { feedback(); typing.tap(decimal) } label: { tile(decimal,fill:control) }
                } else if let switcher { switcher.frame(maxWidth:.infinity) }
                else { Color.clear }
                Button { feedback(); typing.tap("0") } label: { tile("0") }
                deleteKey
            }.frame(height:h)
        }
    }
    var body: some View {
        GeometryReader { bounds in
            let w = max(1,bounds.size.width/10)
            let h = max(1,(bounds.size.height-44)/4)
            VStack(spacing:0) {
                if typing.field.numeric {
                    HStack {
                        if typing.field == .decimal, let switcher { switcher.frame(width:44) }
                        Spacer()
                        Button(typing.returnLabel) { feedback(); typing.tap("\n") }.padding(.horizontal)
                    }.frame(height:44)
                    numbers(h)
                } else {
                    strip
                    if emoji && !typing.field.literal {
                        ScrollView(.horizontal,showsIndicators:false) {
                            LazyHGrid(rows:Array(repeating:GridItem(.fixed(h),spacing:0),count:3),spacing:0) {
                                ForEach(Array("😂❤️😭🤣🥹😍😊🙏🔥🥰💀✨🙌🤔🫶😅😎🥲😄😬😔😘😁🥳😌😜😮‍💨🫡😩🙃🤦‍♀️💯👍👀💪🤝🎉👏👌🤷‍♂️😏👋✅😆😳🤗🥺🌹🫠😇💙💕😢🤍🥶😋🫣🤞🌎☕️🚀🍕🎵⚡️"),id:\.self) { c in
                                    Button { feedback(); typing.tap(String(c)) } label: {
                                        Text(String(c)).font(.system(size:30)).frame(width:46,height:h)
                                    }
                                }
                            }
                        }.frame(height:h*3)
                    } else { grid(w,h) }
                    bottom(w,h)
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(ink)
        .padding(.horizontal,3).padding(.bottom,3)
        .modifier(KeyboardMaterial(opaque:reduceTransparency,dark:dark))
        #if os(iOS)
        .sensoryFeedback(.impact(weight:.light,intensity:0.55),trigger:impact)
        .sensoryFeedback(.selection,trigger:tick)
        #endif
        .task {
            guard !calibrating else { return }
            supportsReview = SentenceReview.available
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
        .onChange(of:typing.field) { _,_ in emoji = false; stopGestures() }
        .onDisappear { stopGestures() }
    }
    private func stopGestures() {
        stopDelete()
        stopSpace()
        holding?.cancel()
        fading?.cancel()
        bubble = nil
        trail = []
        choices = []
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
            commit?(samples,began)
            show?([])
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
