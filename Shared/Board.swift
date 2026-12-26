import SwiftUI

extension SwipeInk {
    var color: Color {
        switch self {
        case .blue: .blue
        case .mint: .mint
        case .purple: .purple
        case .orange: .orange
        case .graphite: .primary
        case .hidden: .clear
        }
    }
}

extension KeyboardColors.Tint {
    var color:Color {
        Color(.sRGB,red:Double(red)/255,green:Double(green)/255,blue:Double(blue)/255)
    }
}

extension KeyboardColors {
    var actionFill: Color { action?.color ?? .blue }
    var actionText: Color { action?.darkText == true ? .black : .white }
    var highlight: Color { suggestion?.color ?? .blue }
    func keyTint(dark:Bool,contrast:Bool) -> Color {
        let base = dark ? Color(white:0.31) : Color.white
        guard let keys else { return base }
        return base.mix(with:keys.color,by:contrast ? 0.10 : (dark ? 0.22 : 0.18))
    }
}

// Keep the glass and its rim away from the curved top-left corner.
// The button's entire column remains tappable, including the inset.
struct SuggestionHighlight: View {
    let colors: KeyboardColors
    let leadingEdge: Bool
    var animateEntry = false
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body:some View {
        let shape = RoundedRectangle(cornerRadius:13,style:.continuous)
        let dark = scheme == .dark
        let entering = animateEntry && !reduceMotion && !settled
        let tint = colors.highlight.opacity(dark ? 0.19 : 0.12)
        Group {
            if opaque || contrast == .increased {
                shape.fill((dark ? Color(white:0.21) : Color.white).mix(with:colors.highlight,by:0.22))
                    .overlay(shape.strokeBorder(.primary.opacity(0.45),lineWidth:1))
            } else {
                Color.clear.glassEffect(.regular.tint(tint),in:shape)
            }
        }
        .frame(height:30)
        // Only the glass settles. Reuse it across changes to the winner
        // so typing doesn't pulse the highlight or animate stale text.
        .opacity(entering ? 0.5 : 1)
        .scaleEffect(x:entering ? 0.94 : 1,y:entering ? 0.96 : 1)
        .onAppear {
            if entering { withAnimation(.easeOut(duration:0.085)) { settled = true } }
            else { settled = true }
        }
        .padding(.leading,leadingEdge ? 13 : 5)
        .padding(.trailing,5)
        .allowsHitTesting(false)
    }
}

private struct SuggestionPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .animation(pressed || reduceMotion ? nil : .easeOut(duration:0.085)) { label in
                label.opacity(pressed ? 0.62 : 1)
                    .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            }
            .contentShape(Rectangle())
    }
}

// Only soften the incoming panel. The previous controls leave the
// hierarchy immediately, and the incoming touch targets never move.
private struct PanelEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible || reduceMotion ? 1 : 0.68)
            .onAppear {
                if reduceMotion { visible = true }
                else { withAnimation(.easeOut(duration:0.095)) { visible = true } }
            }
    }
}

private struct HeaderIcon: View {
    let symbol:String
    let label:String
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:17))
                .contentTransition(.identity)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct FormatPanel:View {
    let edit:Typing.SelectionEdit
    let back:()->Void
    let keyboard:()->Void
    let replace:(SelectionFormat)->Void
    @State private var style = SelectionFormat.clean

    private func label(_ format:SelectionFormat) -> (title:String,icon:String) {
        switch format {
        case .clean: return ("Clean","arrow.left.and.right")
        case .join: return ("Join","arrow.turn.down.right")
        case .bullets: return ("Bullets","list.bullet")
        case .numbers: return ("Numbers","list.number")
        case .plain: return ("Plain","text.alignleft")
        }
    }

    var body:some View {
        let preview = style.apply(edit.source)
        VStack(spacing:4) {
            HStack {
                HeaderIcon(symbol:"chevron.left",label:"Back to tools",action:back)
                Text("Format").font(.headline).frame(maxWidth:.infinity)
                HeaderIcon(symbol:"keyboard",label:"Back to keyboard",action:keyboard)
            }
            HStack(spacing:2) {
                ForEach(SelectionFormat.allCases,id:\.self) { item in
                    let info = label(item)
                    Button { style = item } label: {
                        VStack(spacing:3) {
                            Image(systemName:info.icon).font(.system(size:16,weight:.medium))
                            Text(info.title).font(.system(size:12,weight:.medium))
                                .lineLimit(1).minimumScaleFactor(0.78)
                        }
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(Color.accentColor.opacity(item == style ? 0.18 : 0),in:RoundedRectangle(cornerRadius:12))
                        .contentShape(Rectangle())
                    }.buttonStyle(SuggestionPress())
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(item == style ? .isSelected : [])
                }
            }
            ScrollView {
                Text(verbatim:preview)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .privacySensitive().padding(.vertical,6)
            }
            .scrollEdgeEffectHidden()
            .padding(.horizontal,6)
            .id(style)
            Button { replace(style) } label: {
                Label("Replace selection",systemImage:"text.insert")
                    .foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:32)
            }.buttonStyle(.glassProminent).disabled(preview == edit.source)
        }
        .padding(.horizontal,12).padding(.bottom,8)
        .modifier(PanelEntrance())
    }
}

// A single silhouette keeps the shoulders smooth even when the enlarged
// cap is pushed inward at Q or P. The foot stays on the key underneath.
private struct PreviewOutline: Shape {
    let cap, left, keyWidth: CGFloat

    func path(in rect:CGRect) -> Path {
        let w = rect.width, bottom = rect.height
        let right = left+keyWidth
        let radius = min(13,w/3,cap/3)
        let foot = min(7.5,keyWidth/2)
        var p = Path()
        p.move(to:CGPoint(x:0,y:radius))
        p.addCurve(to:CGPoint(x:radius,y:0),control1:CGPoint(x:0,y:radius*0.3),
                   control2:CGPoint(x:radius*0.3,y:0))
        p.addLine(to:CGPoint(x:w-radius,y:0))
        p.addCurve(to:CGPoint(x:w,y:radius),control1:CGPoint(x:w-radius*0.3,y:0),
                   control2:CGPoint(x:w,y:radius*0.3))
        p.addLine(to:CGPoint(x:w,y:cap-12))
        p.addCurve(to:CGPoint(x:right,y:cap+10),control1:CGPoint(x:w,y:cap+2),
                   control2:CGPoint(x:right,y:cap-3))
        p.addLine(to:CGPoint(x:right,y:bottom-foot))
        p.addQuadCurve(to:CGPoint(x:right-foot,y:bottom),control:CGPoint(x:right,y:bottom))
        p.addLine(to:CGPoint(x:left+foot,y:bottom))
        p.addQuadCurve(to:CGPoint(x:left,y:bottom-foot),control:CGPoint(x:left,y:bottom))
        p.addLine(to:CGPoint(x:left,y:cap+10))
        p.addCurve(to:CGPoint(x:0,y:cap-12),control1:CGPoint(x:left,y:cap-3),
                   control2:CGPoint(x:0,y:cap+2))
        p.closeSubpath()
        return p
    }
}

private struct KeyPreview: View {
    let label:String
    let cap, left, keyWidth:CGFloat
    let fill:Color
    let released, reduceMotion:Bool
    let finished:() -> Void
    @State private var raised = false
    @State private var visible = true

    var body: some View {
        PreviewOutline(cap:cap,left:left,keyWidth:keyWidth)
            .fill(fill)
            .shadow(color:.black.opacity(0.22),radius:3,y:1)
            .overlay(alignment:.top) {
                Text(label).font(.system(size:33)).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(height:cap)
            }
            .scaleEffect(y:raised || reduceMotion ? 1 : 0.91,anchor:.bottom)
            .opacity(visible ? 1 : 0)
            .onAppear {
                if !reduceMotion { withAnimation(.easeOut(duration:0.065)) { raised = true } }
            }
            .onChange(of:released,initial:true) { _,up in
                guard up else { return }
                // Fast rollover can begin and end in a single SwiftUI pass.
                // Preserve a legible first frame even in that case.
                withAnimation(.easeOut(duration:0.055).delay(0.025),completionCriteria:.removed) {
                    visible = false
                } completion: { finished() }
            }
    }
}

private func keyFace(label:String,icon:Bool,fill:Color,portraitExtension:Bool) -> some View {
    Group {
        if icon { Image(systemName:label).font(.system(size:21,weight:.regular)) }
        else { Text(label).font(.system(size:label.count > 1 ? 17 : (label.first?.isLowercase == true ? 25 : 22))) }
    }
    .frame(maxWidth:.infinity,maxHeight:.infinity)
    .environment(\.symbolVariants,.none)
    .contentTransition(.identity)
    .background(fill,in:RoundedRectangle(cornerRadius:7.5,style:.continuous))
    .padding(.horizontal,TapGrid.horizontal).padding(.top,TapGrid.vertical)
    .padding(.bottom,portraitExtension ? 7 : TapGrid.vertical)
    .contentShape(Rectangle())
}

// Prediction publication, fading bubbles and moving swipe trails should
// not rebuild 26 labels. Keep the live UIKit surface and previews outside
// this layer. Only the accessibility action needs the editor reference.
private struct LetterFaces: View, Equatable {
    struct Layout: Equatable {
        let rows:[String]
        let w,h:CGFloat
        let shift,blank,portrait,calibrating:Bool
        let target:Character?
        let pressed:String?
        let key,ink,accent,accentInk:Color
    }

    let typing:Typing
    let layout:Layout

    static func == (lhs:Self,rhs:Self) -> Bool {
        lhs.typing === rhs.typing && lhs.layout == rhs.layout
    }

    var body:some View {
        let l = layout
        // EquatableView needs one layout root to keep all positions in
        // the same coordinate space.
        ZStack(alignment:.topLeading) {
            ForEach(l.rows.indices,id:\.self) { y in
                let row = Array(l.rows[y])
                let layout = TapGrid.Row(index:y,count:row.count)
                ForEach(row.indices,id:\.self) { x in
                    let s = String(row[x])
                    let active = l.target == row[x] || l.pressed == s
                    keyFace(label:l.blank ? "" : (l.shift ? s.uppercased() : s),icon:false,
                            fill:active ? l.accent : l.key,portraitExtension:l.portrait)
                        .foregroundStyle(active ? l.accentInk : l.ink)
                        .frame(width:layout.pitch*l.w,height:l.h)
                        .position(x:layout.center(x)*l.w,y:(Double(y)+0.5)*l.h)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { if !l.calibrating { typing.tap(s) } }
                }
            }
        }
    }
}

#if os(iOS)
// This lives entirely in the bar. Asking for help must neither switch
// keyboards nor put any text in the current field.
private struct CodeHelp:View {
    let compact:Bool
    @Binding var expanded:Bool
    var body:some View {
        Button {
            expanded.toggle()
        } label: {
            HStack(spacing:7) {
                Image(systemName:expanded ? "xmark" : "info.circle")
                if !compact && !expanded {
                    Text("Verification code").lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(minWidth:44,maxWidth:compact || expanded ? 44 : .infinity,minHeight:44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Verification code help")
        .accessibilityHint(expanded ? "Close the hint." : "Show how to fill a code here.")
    }
}

// Mounted only in a oneTimeCode field. The host provides the document
// identity so a pending Paste callback cannot follow focus to a new field.
private struct VerificationBar:View {
    let paste:Bool
    let allowLetters:Bool
    let submit:((()->String?)->Void)?
    @State private var helping = false
    @State private var code:VerificationCode?
    // A pasted line belongs only to the current empty-field session.
    // Never write it to Keychain or replace a pending Share Sheet offer.
    @State private var pasted:VerificationCode?
    @State private var pasteError:LocalizedStringKey?
    private var compatible:VerificationCode? {
        guard let code, allowLetters || !code.requiresLetters else { return nil }
        return code
    }
    private func label(_ text:Text,for preview:VerificationCode.Preview) -> some View {
        let title = text.font(.headline).monospacedDigit().lineLimit(1)
        return ViewThatFits(in:.horizontal) {
            HStack(spacing:8) {
                title.fixedSize()
                CodeCountdown(interval:preview.interval)
                    .font(.caption).foregroundStyle(.secondary)
            }
            title.minimumScaleFactor(0.7)
        }
        .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
    }
    var body:some View {
        let compact = compatible != nil || pasteError != nil || pasted != nil
        HStack(spacing:0) {
            CodeHelp(compact:compact,expanded:$helping)
            if helping {
                Group {
                    if submit == nil { Text("Clear the field to see suggestions.") }
                    else if compatible != nil || pasted != nil { Text("Check the site, then tap the code.") }
                    else if paste { Text("Copy your code, then tap Paste.") }
                    else { Text("Hold the code field, then tap Paste.") }
                }
                .font(.subheadline).lineLimit(2).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity,alignment:.leading)
                .accessibilityIdentifier("ducking.codeHintBar")
                .task {
                    try? await Task.sleep(for:.seconds(5))
                    if !Task.isCancelled { helping = false }
                }
            } else if let pasteError {
                Text(pasteError).font(.subheadline)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
                    .task {
                        try? await Task.sleep(for:.seconds(2))
                        if !Task.isCancelled { self.pasteError = nil }
                    }
            } else if let candidate = pasted, let submit {
                Button {
                    guard pasted?.id == candidate.id else { return }
                    pasted = nil
                    submit {
                        guard candidate.valid(at:Date()) else { return nil }
                        if let code { CodeHandoff.discardIfMatching(code.id,value:candidate.value) }
                        return candidate.value
                    }
                } label: {
                    label(Text("Paste \(candidate.value)"),for:candidate.preview)
                        .privacySensitive()
                }
                .accessibilityLabel("Paste code ending in \(candidate.preview.ending)")
                .accessibilityHint("Fill the code from the copied line.")
                .id(candidate.id)
                Button { pasted = nil } label: {
                    Image(systemName:"xmark").frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Cancel pasted code")
            } else if let code = compatible, let submit {
                Button {
                    submit { CodeHandoff.redeem(code.id,allowLetters:allowLetters) }
                    self.code = CodeHandoff.keyboardOffer()
                } label: {
                    label(Text(verbatim:code.value),for:code.preview)
                        .privacySensitive()
                }
                .accessibilityLabel("Insert code ending in \(code.preview.ending)")
                .id(code.id)
                Button {
                    CodeHandoff.discard(code.id)
                    self.code = CodeHandoff.keyboardOffer()
                } label: {
                    Image(systemName:"xmark").frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Discard code")
                .id("discard-"+code.id.uuidString)
            }
            if paste && pasted == nil && !helping, let submit {
                PasteButton(payloadType:String.self) { items in
                    guard items.count == 1, let selection = SharedCodeSelection(text:items[0]) else {
                        pasteError = allowLetters ? "Copy only the code" : "Copy 4–8 digits"
                        return
                    }
                    let selected = selection.code
                    guard allowLetters || !selected.requiresLetters else {
                        pasteError = "Copy 4–8 digits"
                        return
                    }
                    pasteError = nil
                    if selection.fromLine {
                        pasted = selected
                        return
                    }
                    submit {
                        // Pasting the offered code also uses that offer.
                        // Leave any unrelated pending code alone.
                        if let code { CodeHandoff.discardIfMatching(code.id,value:selected.value) }
                        return selected.value
                    }
                }.labelStyle(CodePasteLabel(compact:compact)).buttonStyle(.plain).frame(minWidth:44,minHeight:44)
                .accessibilityLabel("Paste verification code")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(height:44)
        .onChange(of:code?.id) { _,id in
            if id != nil { helping = false; pasteError = nil }
        }
        .task {
            guard submit != nil else { return }
            let changes = CodeHandoff.changes()
            code = CodeHandoff.keyboardOffer()
            for await _ in changes {
                guard !Task.isCancelled else { return }
                code = CodeHandoff.keyboardOffer()
            }
        }
        .task(id:code?.id) {
            guard let preview = code?.preview else { return }
            await preview.waitForExpiry()
            if !Task.isCancelled { code = CodeHandoff.keyboardOffer() }
        }
        .task(id:pasted?.id) {
            guard let preview = pasted?.preview else { return }
            await preview.waitForExpiry()
            if !Task.isCancelled && pasted?.id == preview.id { pasted = nil }
        }
        .onDisappear { code = nil; pasted = nil }
    }
}

private struct CodePasteLabel:LabelStyle {
    let compact:Bool
    func makeBody(configuration:Configuration) -> some View {
        HStack(spacing:5) {
            configuration.icon
            if !compact { configuration.title.lineLimit(1) }
        }
    }
}
#endif

// Keep the tap target in the bottom row while the picker extends over
// the letters. Dragging across it never starts a swipe or a second key.
private struct DomainKey:View {
    let typing:Typing
    let tap:AddressEnding?
    let width, height, boardWidth, trailing:CGFloat
    let fill:Color
    let portrait:Bool
    let feedback:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var touching = false
    @State private var session:UInt?
    @State private var timer:Task<Void,Never>?
    @State private var choice:Int?
    @State private var cancelled = false

    private var title:String { tap?.label ?? "." }
    private var cell:CGFloat { min(84,width*1.25,(boardWidth-24)/5) }
    private var offset:CGFloat { width/2 + trailing - cell*2.5 - 12 }
    @Environment(\.colorScheme) private var scheme
    private var backgroundFill:Color { scheme == .dark ? Color(white:0.23) : .white }
    private var picker:some View {
        HStack(spacing:0) {
            ForEach(AddressEnding.allCases.indices,id:\.self) { i in
                Text(AddressEnding.allCases[i].label)
                    .font(.system(size:17)).lineLimit(1).minimumScaleFactor(0.75)
                    .frame(width:cell,height:height-12)
                    .background(choice == i ? Color.primary.opacity(0.13) : .clear,
                                in:RoundedRectangle(cornerRadius:10))
            }
        }
        .padding(10)
        .background(backgroundFill,in:RoundedRectangle(cornerRadius:19))
        .shadow(color:.black.opacity(0.16),radius:6,y:1)
        .offset(x:offset,y:-height-1)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func update(_ drag:DragGesture.Value) {
        if session == nil {
            session = typing.addressSession
            timer = Task { @MainActor in
                do { try await Task.sleep(for:.milliseconds(390)) } catch { return }
                guard !cancelled, session == typing.addressSession else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration:0.08)) { choice = 2 }
                feedback()
            }
        }
        let delta = drag.translation
        guard choice != nil else {
            if hypot(delta.width,delta.height) > 24 { cancelled = true; timer?.cancel() }
            return
        }
        // When the finger moves up into the popup follow its actual location.
        // A sideways slide along the key row starts from the default .com.
        let inPopup = drag.location.y < 0
        let x = inPopup ? drag.location.x-width/2-offset : delta.width
        let next = max(0,min(4,Int((x/cell).rounded())+2))
        cancelled = abs(x) > cell*3 || delta.height > height || delta.height < -height*2
        if !cancelled && next != choice { choice = next; feedback() }
    }

    private func reset() {
        timer?.cancel()
        timer = nil
        session = nil
        cancelled = false
        choice = nil
    }

    var body:some View {
        keyFace(label:title,icon:false,fill:touching ? .secondary.opacity(0.25) : fill,portraitExtension:portrait)
            .frame(width:width,height:height)
            .overlay { if choice != nil && !cancelled { picker } }
            .gesture(DragGesture(minimumDistance:0)
                .updating($touching) { _,state,_ in state = true }
                .onChanged(update)
                .onEnded { drag in
                    defer { reset() }
                    guard let session else { return }
                    update(drag)
                    if !cancelled {
                        typing.addressKey(choice.map { AddressEnding.allCases[$0] } ?? tap,session:session)
                    }
                })
            .onChange(of:touching) { _,down in if !down { reset() } }
            .onDisappear { reset() }
            .accessibilityLabel(title).accessibilityAddTraits(.isButton)
            .accessibilityAction { typing.addressKey(tap,session:typing.addressSession) }
            .accessibilityActions {
                ForEach(AddressEnding.allCases,id:\.self) { ending in
                    Button(ending.label) { typing.addressKey(ending,session:typing.addressSession) }
                }
            }
    }
}

// The miniature lesson and the live letter grid use the same path. The
// second L needs no loop, pause or lift.
struct HelloStroke:View {
    let diameter:CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress:CGFloat = 0
    @State private var showingContact = true
    private static let letters = Array("HELO")
    private static let stroke = Layout.path("helo")

    var body:some View {
        GeometryReader { bounds in
            let points = Self.stroke.map { CGPoint(x:$0.x*bounds.size.width/10,y:$0.y*bounds.size.height/3) }
            let path = Path { $0.addLines(points) }
            path.trim(from:0,to:reduceMotion ? 1 : progress)
                .stroke(Color.blue.opacity(0.78),style:StrokeStyle(lineWidth:diameter/6,lineCap:.round,lineJoin:.round))
            if !reduceMotion && showingContact {
                // Trim the same path at its leading edge. The round cap tracks
                // the gesture through both turns without a per-frame timer.
                let start = progress * 0.999
                let contact = path.trim(from:start,to:start + 0.001)
                ZStack {
                    contact.stroke(.blue.opacity(0.24),style:StrokeStyle(lineWidth:diameter*1.5,lineCap:.round))
                    contact.stroke(.blue,style:StrokeStyle(lineWidth:diameter*0.54,lineCap:.round))
                    contact.stroke(.white,style:StrokeStyle(lineWidth:diameter*0.30,lineCap:.round))
                }
                .transition(.opacity)
            }
            ForEach(points.indices,id:\.self) { index in
                Text(String(Self.letters[index]))
                    .font(.system(size:diameter*0.59,weight:.semibold))
                    .foregroundStyle(.white)
                    .frame(width:diameter,height:diameter)
                    .background(.blue,in:Circle())
                    .position(points[index])
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id:reduceMotion) {
            guard !reduceMotion else { return }
            progress = 0
            showingContact = true
            do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            withAnimation(.easeInOut(duration:1.55)) { progress = 1 }
            do { try await Task.sleep(for:.milliseconds(1550)) } catch { return }
            withAnimation(.easeOut(duration:0.18)) { showingContact = false }
        }
    }
}

#if os(iOS)
// Separate from the editor and gesture recognizers. No demonstration
// samples reach the swipe decoder, haptics, learning or the host field.
@MainActor @Observable final class PracticePlayback {
    let field:PracticeField
    init(field:PracticeField) { self.field = field }
    var id:UUID?
    func cancel() { if id != nil { id = nil } }
}

private struct PracticeOverlay:View {
    let playback:PracticePlayback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pitch:CGFloat

    var body:some View {
        // A trim animation can keep its outgoing view alive. Hide the
        // entire container on touch, even during a second replay.
        ZStack {
            if let id = playback.id {
                HelloStroke(diameter:min(34,pitch*0.86))
                    .id(id)
                    .transition(.identity)
                    .task(id:id) {
                        do { try await Task.sleep(for:.seconds(3)) } catch { return }
                        if playback.id == id {
                            withAnimation(reduceMotion ? nil : .easeOut(duration:0.16)) { playback.cancel() }
                        }
                    }
            }
        }
        .opacity(playback.id == nil ? 0 : 1)
    }
}
#endif

struct Board: View {
    @ObservedObject var typing: Typing
    var switcher: AnyView? = nil
    var selectionFeedback: () -> Void = {}
    var systemBackdrop = false
    // A temporary editor in setup. Keep typing and Undo, but don't
    // bring in app handoffs, personal tools or their persistent settings.
    var localTrial = false
    var allowPaste = false
    var autoFillSwitch: ((Bool) -> AnyView)? = nil
    @AppStorage("ducking.hand") private var hand = 0
    // A search lives through a writing preview, only while the palette is open.
    @State private var palette = false
    @State private var paletteQuery = ""
    @State private var writingChoice:WritingChoice?
    @State private var toolsOpen = false
    @State private var selectionActive = false
    @State private var sentenceAvailable = false
    @State private var showingActionsFor:UUID?
    @State private var showingGIFs = false
    var searchHeader: AnyView? = nil
    @State private var choosingShortcut = false
    private enum ToolNotice {
        case snippets, paste, selection, length

        var content:(title:String, icon:String, heading:String, detail:String) {
            switch self {
            case .snippets:
                return ("Snippets","text.badge.plus","No saved snippets",
                        "In Ducking, open Personalize keyboard and tap Saved snippets.")
            case .paste:
                return ("Paste","clipboard","Paste without Full Access",
                        "Touch and hold the text field, then tap Paste.")
            case .selection:
                return ("Edit selection","text.cursor","Selection changed",
                        "Select the text again before editing.")
            case .length:
                return ("Edit selection","textformat","Select a shorter passage",
                        "Try editing one paragraph at a time.")
            }
        }
    }
    @State private var toolNotice:ToolNotice?
    @AppStorage("ducking.shortcut") private var shortcut: SuggestionBar.Shortcut = .automatic
    @State private var showSnippets = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    var practicePlayback:PracticePlayback? = nil
    var registerGrid: (UIView) -> Void = { _ in }
    #endif
    @State private var showMargins = false
    @AppStorage("ducking.edgeGuideHidden") private var guideHidden = true
    private var marginGuideVisible: Bool {
        systemBackdrop ? !guideHidden : showMargins
    }
    var target: Character?
    var calibrationTap: ((Point,Double)->Void)?
    var calibrationUndo: (() -> Void)?
    var calibrationFooter:CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var pending: Transfer?
    @State private var emoji = false
    @State private var trail = [CGPoint]()
    @State private var dragStart = 0.0
    @State private var gridControl: GridHit?
    // Freeze the effective hit at touchdown for both preview and commit.
    @State private var contactLetter: Character?
    private let outerInset = TapGrid.outerInset
    private let topSlop = 4.0
    @State private var holding: Task<Void,Never>?
    @State private var bubble: Bubble?
    @State private var choices = [String]()
    @State private var choice = 0
    @State private var spaceTimer: Task<Void,Never>?
    @State private var trackpad = false
    @State private var anchor = 0.0
    @State private var offset = 0
    @State private var repeating: Task<Void,Never>?
    @State private var spaceDown = false
    @GestureState private var deleteDown = false
    private struct Bubble {
        let id = DispatchTime.now().uptimeNanoseconds
        let label: String
        let center: CGPoint
        let pitch:CGFloat
        var released = false
    }
    private var calibrating: Bool { calibrationTap != nil }
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? .white : .black }
    @Environment(\.colorSchemeContrast) private var contrast
    private var colors: KeyboardColors { typing.preferences.colors }
    private var accent: Color { colors.actionFill }
    private var key: Color { dark ? Color(white:0.31) : .white }
    private var control: Color { key }
    private let stripHeight = SuggestionBar.height
    private var portraitExtension: Bool {
        #if os(iOS)
        (systemBackdrop || calibrating || localTrial) && verticalSizeClass != .compact
        #else
        false
        #endif
    }
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif
    private var keyFill: Color {
        if colors.keys != nil {
            let base = colors.keyTint(dark:dark,contrast:contrast == .increased)
            return reduceTransparency || contrast == .increased ? base : base.opacity(0.91)
        }
        if reduceTransparency { return key }
        if dark && systemBackdrop { return .white.opacity(0.16) }
        return key.opacity(dark ? 0.85 : 0.88)
    }
    private struct SymbolSlide:Equatable {
        let key:Character?
    }
    @GestureState private var symbolSlide:SymbolSlide?
    private var showingSymbols:Bool { typing.symbols || symbolSlide != nil }
    private var rows: [String] {
        if !showingSymbols { return Layout.rows }
        return typing.symbols && typing.alternate ? TapGrid.moreSymbols : TapGrid.digits
    }
    private func symbolGesture(_ w:CGFloat,_ pitch:CGFloat) -> some Gesture {
        let grid = TapGrid(width:w,height:pitch,areas:typing.preferences.tapAreas,rows:TapGrid.digits)
        let session = typing.addressSession
        return DragGesture(minimumDistance:12)
            .updating($symbolSlide) { drag, state, transaction in
                guard !emoji, !typing.symbols, !calibrating, !trackpad,
                      session == typing.addressSession else { return }
                transaction.disablesAnimations = true
                let next = SymbolSlide(key:grid.slideKey(at:drag.location))
                if state != next { state = next }
            }
            .onEnded { drag in
                guard !emoji, !typing.symbols, !calibrating, !trackpad,
                      session == typing.addressSession,
                      let key = grid.slideKey(at:drag.location) else { return }
                typing.tap(String(key))
            }
    }
    private func tile(_ label: String, icon: Bool = false, fill: Color? = nil) -> some View {
        keyFace(label:label,icon:icon,fill:fill == key ? keyFill : (fill ?? keyFill),
                portraitExtension:portraitExtension)
    }
    private func tapGrid(_ w:CGFloat, _ h:CGFloat) -> TapGrid {
        TapGrid(width:w,height:h,areas:typing.preferences.tapAreas,rows:rows)
    }
    private func letter(at p: CGPoint, width: CGFloat, height: CGFloat) -> String {
        switch tapGrid(width,height).resolve(Point(p.x/width,p.y/height)) {
        case .key(let value): return String(value)
        case .shift,.delete,.ignored: return ""
        }
    }
    private func shiftKey() {
        typing.inputClick()
        if typing.symbols { typing.alternate.toggle() } else { typing.toggleShift() }
    }
    private func contact(_ path:[CGPoint], _ w:CGFloat, _ h:CGFloat) {
        guard let start = path.first else {
            if gridControl == .delete { stopDelete() }
            gridControl = nil
            contactLetter = nil
            show([],w,h)
            return
        }
        if trail.isEmpty && gridControl == nil {
            #if os(iOS)
            practicePlayback?.cancel()
            #endif
            let hit = tapGrid(w,h).resolve(Point(start.x/w,start.y/h))
            if hit == .ignored { return }
            if hit == .delete || hit == .shift {
                bubble = nil
                gridControl = hit
            }
        }
        if gridControl == .delete && !calibrating && !trackpad {
            deleteChanged(start.x - (path.last?.x ?? start.x))
        } else if gridControl == nil {
            show(path,w,h)
        }
    }
    private func show(_ path:[CGPoint], _ w:CGFloat, _ h:CGFloat) {
        guard let start = path.first, let end = path.last else {
            holding?.cancel()
            trail = []
            if choices.isEmpty && typing.preferences.previews && !trackpad {
                bubble?.released = true
            } else {
                // Cancelling an accent menu must not flash the original key.
                bubble = nil
            }
            choices = []
            return
        }
        if trail.isEmpty {
            let grid = tapGrid(w,h)
            let point = Point(start.x/w,start.y/h)
            guard case .key(let literal) = grid.resolve(point) else { return }
            let c = calibrating ? literal : typing.tapTarget(literal,at:point,now:ProcessInfo.processInfo.systemUptime,grid:grid)
            contactLetter = c
            let raw = String(c)
            guard let y = rows.firstIndex(where:{ $0.contains(c) }) else { return }
            let row = Array(rows[y])
            guard let x = row.firstIndex(of:c) else { return }
            let layout = TapGrid.Row(index:y,count:row.count)
            let center = CGPoint(x:layout.center(x)*w,y:(Double(y)+0.5)*h)
            let shifted = typing.shift && !typing.symbols
            bubble = Bubble(label:shifted ? raw.uppercased() : raw,center:center,pitch:layout.pitch*w)
            let items = Editing.alternatives(raw,shifted:shifted)
            holding?.cancel()
            if !calibrating && !items.isEmpty {
                holding = Task { @MainActor in
                    try? await Task.sleep(for:.milliseconds(390))
                    guard !Task.isCancelled else { return }
                    choice = 0
                    choices = items
                    selectionFeedback()
                }
            }
        }
        #if os(iOS)
        // UIKit keeps all samples for recognition. SwiftUI only needs the
        // current key and preview, not a copy of every point every frame.
        if trail.isEmpty || trail.last.map({ letter(at:$0,width:w,height:h) }) != letter(at:end,width:w,height:h) {
            trail = [end]
        }
        #else
        trail = path
        #endif
        if choices.isEmpty {
            if hypot(start.x-end.x,start.y-end.y) > 0.43*w {
                holding?.cancel()
                bubble = nil
            }
        } else if let bubble {
            let direction = bubble.center.x > 5*w ? -1.0 : 1.0
            let next = min(choices.count-1,max(0,Int(((end.x-start.x)*direction/w).rounded())))
            if next != choice { choice = next; selectionFeedback() }
        }
    }
    @ViewBuilder private func preview(_ w:CGFloat, _ h:CGFloat) -> some View {
        if let bubble, !trackpad {
            let center = bubble.center
            let height = min(stripHeight+6,h+4)
            let y = center.y-h/2+6-height/2
            if !choices.isEmpty {
                let reverse = center.x > 5*w
                let width = Double(choices.count)*w+8
                let x = center.x + (reverse ? -1.0 : 1.0)*(width-w-8)/2
                HStack(spacing:0) {
                    ForEach(choices.indices,id:\.self) { i in
                        let index = reverse ? choices.count-1-i : i
                        Text(choices[index]).font(.title2).frame(width:w,height:height-8)
                            .foregroundStyle(index == choice ? colors.actionText : ink)
                            .background(index == choice ? accent : .clear,in:RoundedRectangle(cornerRadius:8))
                    }
                }.padding(4).background(key,in:RoundedRectangle(cornerRadius:12))
                 .shadow(color:.black.opacity(0.24),radius:4,y:2)
                 .position(x:min(10*w-width/2,max(width/2,x)),y:y)
            } else if typing.preferences.previews {
                // Keep a shoulder on wider tablet and landscape keys as well.
                let pitch = bubble.pitch
                let width = min(pitch*1.6,max(62,pitch+14))
                let x = min(10*w-width/2-2,max(width/2+2,center.x))
                let stem = h-6-(portraitExtension ? 7 : TapGrid.vertical)
                KeyPreview(label:bubble.label,cap:height,
                           left:(width-pitch)/2+center.x-x+TapGrid.horizontal,
                           keyWidth:pitch-2*TapGrid.horizontal,fill:key,
                           released:bubble.released,reduceMotion:reduceMotion) {
                    if self.bubble?.id == bubble.id { self.bubble = nil }
                }
                .frame(width:width,height:height+stem)
                .position(x:x,y:y+stem/2)
                // A repeated letter is a fresh touch too. Never interpolate
                // positions or let a previous release hide the new preview.
                .id(bubble.id)
            }
        }
    }
    private func commit(_ path:[CGPoint], _ w:CGFloat, _ h:CGFloat, _ time:Double, _ duration:Double, rollover:Bool = false, motion:SwipeMotion? = nil) {
        guard let start = path.first, !trackpad else { return }
        if let gridControl {
            if calibrating {
                if gridControl == .delete { calibrationUndo?() }
                return
            }
            if gridControl == .shift { shiftKey() }
            if gridControl == .delete { stopDelete() }
            return
        }
        let grid = tapGrid(w,h)
        guard case .key(let letter) = grid.resolve(Point(start.x/w,start.y/h)) else { return }
        let first = String(letter)
        let points = path.map { Point($0.x/w,$0.y/h) }
        if let calibrationTap { calibrationTap(points[0],time); return }
        if !choices.isEmpty {
            show(path,w,h)
            typing.tap(choices[choice])
            bubble = nil
        } else if !typing.symbols, !typing.field.literal,
                  typing.preferences.swipeSensitivity.accepts(points,duration:duration,midWord:typing.midWord,
                                                              rollover:rollover,movingFor:motion?.movingTime(until:duration),
                                                              times:motion?.times ?? []) {
            typing.swipe(points,fallback:first)
        } else {
            let selected = contactLetter ?? typing.tapTarget(letter,at:points[0],now:time,grid:grid)
            typing.tap(first,at:points[0],target:selected,now:time)
        }
    }
    private func drag(_ w:CGFloat, _ h:CGFloat) -> some Gesture {
        func position(_ p:CGPoint) -> CGPoint {
            CGPoint(x:p.x-outerInset,y:p.y-topSlop)
        }
        return DragGesture(minimumDistance:0).onChanged { value in
            if trail.isEmpty { dragStart = ProcessInfo.processInfo.systemUptime }
            contact((trail.isEmpty ? [position(value.startLocation)] : trail)+[position(value.location)],w,h)
        }.onEnded { value in
            commit((trail.isEmpty ? [position(value.startLocation)] : trail)+[position(value.location)],w,h,dragStart,ProcessInfo.processInfo.systemUptime-dragStart)
            contact([],w,h)
        }
    }
    private func marginGuide(_ grid:TapGrid) -> some View {
        let shift = grid.rowShift
        return VStack(spacing:0) {
            ForEach(0..<2,id:\.self) { row in
                let margin = grid.sideMargin(row:row)
                HStack(spacing:0) {
                    Rectangle().frame(width:margin.active)
                    Spacer()
                    Rectangle().frame(width:margin.active)
                }
                .padding(.horizontal,margin.blank-margin.active)
                .frame(height:grid.height + (row == 0 ? shift : 0))
            }
        }
        .foregroundStyle(accent.opacity(0.38))
        .padding(.top,topSlop)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func grid(_ w:CGFloat, _ h:CGFloat,narrow:Bool) -> some View {
        ZStack(alignment:.topLeading) {
            let pressed = bubble == nil || !typing.preferences.previews
                ? trail.last.map { letter(at:$0,width:w,height:h) } : nil
            LetterFaces(typing:typing,layout:.init(rows:rows,w:w,h:h,shift:typing.shift,blank:trackpad,
                portrait:portraitExtension,calibrating:calibrating,target:target,pressed:symbolSlide?.key.map { String($0) } ?? pressed,
                key:keyFill,ink:ink,accent:accent == key ? keyFill : accent,accentInk:colors.actionText))
                .equatable()
                .accessibilityHidden(calibrating)
            #if !os(iOS)
            if typing.preferences.swipeSensitivity != .off && trail.count > 3 && bubble == nil && choices.isEmpty && !typing.symbols && !typing.field.literal && !calibrating {
                Path { path in path.addLines(Array(trail.suffix(55))) }
                    .stroke(typing.preferences.trailColor.color.opacity(0.72),style:StrokeStyle(lineWidth:CGFloat(typing.preferences.trailWidth),lineCap:.round,lineJoin:.round))
                    .allowsHitTesting(false)
            }
            #endif
        }
        .frame(width:10*w,height:3*h)
        .contentShape(calibrating ? [] : .interaction,Rectangle())
        .overlay(alignment:.bottom) {
            HStack(spacing:0) {
                Button(action:shiftKey) {
                    tile(showingSymbols ? (typing.alternate ? "123" : "#+=") : (typing.capsLock ? "capslock.fill" : (typing.shift ? "shift.fill" : "shift")),
                         icon:!showingSymbols,fill:typing.shift && !showingSymbols && dark ? Color.white : control)
                        .foregroundStyle(typing.shift && !showingSymbols ? Color.black : ink)
                        .padding(.trailing,TapGrid.controlSpacing*w)
                }.frame(width:1.5*w).contentShape(Rectangle()).disabled(calibrating)
                    .accessibilityHidden(calibrating)
                Spacer()
                Group {
                    if calibrating {
                        // The contact surface commits one undo per lift. Never
                        // start the editor's delete timer or its word gesture.
                        Button { calibrationUndo?() } label: {
                            tile(gridControl == .delete ? "delete.left.fill" : "delete.left",icon:true,fill:control)
                                .foregroundStyle(calibrationUndo == nil ? Color.secondary : ink)
                        }
                        .accessibilityLabel("Undo last calibration tap")
                        .accessibilityIdentifier("ducking.undoCalibration")
                        .disabled(calibrationUndo == nil)
                    } else {
                        deleteKey
                    }
                }.padding(.leading,TapGrid.controlSpacing*w).frame(width:1.5*w)
            }.frame(height:h).disabled(trackpad)
        }
        #if os(iOS)
        .overlay {
            if let practicePlayback, !showingSymbols, !trackpad {
                PracticeOverlay(playback:practicePlayback,pitch:min(w,h))
                    .allowsHitTesting(false)
            }
        }
        #endif
        .overlay { preview(w,h).allowsHitTesting(false).accessibilityHidden(true) }
        .frame(width:10*w+2*outerInset,height:3*h+topSlop,alignment:.bottom)
        // During calibration Delete is the grid's only accessible button.
        // A grid-wide interaction shape would move its activation to G/H.
        // Raw taps still go through the full-size contact surface below.
        .contentShape(calibrating ? [] : .interaction,Rectangle())
        .overlay(alignment:.top) {
            if showMargins && !systemBackdrop { marginGuide(tapGrid(w,h)) }
        }
        #if os(iOS)
        .overlay {
            ContactSurface(narrow:narrow,isCalibration:calibrating,calibrationFeedback:calibrating || localTrial ? typing.preferences.keyImpact : nil,
                           swipeImpact:(systemBackdrop || localTrial) && !calibrating && !showingSymbols && !typing.field.literal &&
                               !typing.protectedInput && choices.isEmpty && !trackpad ? typing.preferences.swipeImpact : nil,
                           origin:CGPoint(x:outerInset,y:topSlop),grid:tapGrid(w,h),register:registerGrid,
                           highlightMargins:systemBackdrop && marginGuideVisible,
                           ink:calibrating || showingSymbols || typing.field.literal || !choices.isEmpty ||
                               typing.preferences.swipeSensitivity == .off ? .hidden : typing.preferences.trailColor,
                           width:CGFloat(typing.preferences.trailWidth),reduceMotion:reduceMotion,
                           show:{ contact($0,w,h) },commit:{ commit($0,w,h,$1,$2,rollover:$3,motion:$4) })
                .frame(width:10*w+2*outerInset,height:3*h+topSlop)
        }
        #else
        .overlay {
            Color.clear.contentShape(Rectangle()).gesture(drag(w,h))
        }
        #endif
        .zIndex(1)
    }

    private var deleteKey: some View {
        let down = deleteDown || gridControl == .delete
        return tile(down ? "delete.left.fill" : "delete.left",icon:true,
                    fill:down ? Color.secondary.opacity(0.5) : typing.field.numeric ? .clear : control)
            .accessibilityLabel("Delete").accessibilityAddTraits(.isButton)
            .accessibilityAction { typing.deleteFeedback(); typing.backspace() }
            .accessibilityAction(named:"Delete word") { typing.deleteWord() }
            .gesture(DragGesture(minimumDistance:0).updating($deleteDown) { _,down,_ in down = true }
                .onChanged { deleteChanged(-$0.translation.width) }
                .onEnded { _ in stopDelete() })
            .onChange(of:deleteDown) { _,down in if !down { stopDelete() } }
    }
    private func deleteChanged(_ distance:CGFloat) {
        if repeating == nil {
            typing.beginDelete()
            let delay = typing.preferences.deleteDelay
            repeating = Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(delay))
                while !Task.isCancelled, let next = typing.repeatDelete() {
                    try? await Task.sleep(for:.milliseconds(next))
                }
            }
        }
        let steps = Editing.deleteSteps(distance)
        if steps > 0 {
            repeating?.cancel()
            typing.dragDelete(steps:steps)
        }
    }
    private func stopDelete() {
        repeating?.cancel()
        repeating = nil
        typing.endDelete()
    }
    private var spaceKey: some View {
        tile(" ",fill:spaceDown ? Color.secondary.opacity(0.5) : key)
            .overlay {
                if systemBackdrop && marginGuideVisible && !trackpad {
                    Text("Ducking · \(typing.preferences.tapAreas.edgeReach)%")
                        .font(.caption).foregroundStyle(.secondary)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .accessibilityLabel("Space").accessibilityAddTraits(.isButton)
            .accessibilityAction { typing.tap(" ") }
            .accessibilityAdjustableAction { typing.moveCursor($0 == .increment ? 1 : -1) }
            #if os(iOS)
            .overlay {
                SpaceContact(change:spaceChanged,end:spaceEnded)
                    .accessibilityHidden(true)
            }
            #else
            .gesture(DragGesture(minimumDistance:0)
                .onChanged { spaceChanged($0.translation.width) }
                .onEnded { _ in spaceEnded(false,ProcessInfo.processInfo.systemUptime) })
            #endif
    }
    private func spaceChanged(_ translation:CGFloat) {
        if spaceTimer == nil {
            spaceDown = true
            spaceTimer = Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(320))
                guard !Task.isCancelled else { return }
                trackpad = true
                if typing.preferences.cursorImpact != nil { selectionFeedback() }
            }
        }
        if !trackpad { anchor = translation; return }
        let steps = Editing.cursorSteps(translation-anchor)
        if steps != offset { typing.moveCursor(steps-offset,trackpad:true); offset = steps }
    }
    private func spaceEnded(_ cancelled:Bool,_ timestamp:Double) {
        if !cancelled && !trackpad && spaceDown { typing.tap(" ",now:timestamp) }
        stopSpace()
    }
    private func stopSpace() {
        spaceDown = false
        spaceTimer?.cancel()
        spaceTimer = nil
        trackpad = false
        offset = 0
    }
    private func suggestionButtons(_ row:Typing.SuggestionRow,atEdge:Bool) -> some View {
        ForEach(row.words.indices,id:\.self) { i in
            let word = row.words[i]
            let best = word == row.highlighted
            let edge = i == 0 && atEdge
            Button {
                if let offer = row.offer, word == offer.trigger || word == offer.output { typing.chooseSystem(offer,keepLiteral:word == offer.trigger) }
                else { typing.choose(word) }
            } label: {
                Text(word == row.literal ? "“"+word+"”" : word)
                    .font(.system(size:18,weight:best ? .medium : .regular))
                    .foregroundStyle(ink.opacity(best ? 1 : (dark ? 0.75 : 0.88)))
                    .lineLimit(1).fixedSize(horizontal:true,vertical:false)
                    .padding(.leading,edge ? 17 : 9).padding(.trailing,9)
                    .frame(minWidth:0,maxWidth:.infinity,maxHeight:.infinity)
                    .background {
                        if best {
                            SuggestionHighlight(colors:colors,leadingEdge:edge,animateEntry:row.literal != nil)
                        }
                    }
            }
            .buttonStyle(SuggestionPress())
            .accessibilityAddTraits(best ? .isSelected : [])
            .overlay(alignment:.leading) {
                if i > 0 {
                    Rectangle().fill(ink.opacity(dark ? 0.10 : 0.09))
                        .frame(width:1,height:24).offset(x:-0.5).allowsHitTesting(false)
                }
            }
        }
    }
    private func emojiButton(_ match:EmojiSuggestion) -> some View {
        Button { typing.chooseEmoji(match) } label: {
            Text(match.emoji).font(.system(size:25))
                .frame(minWidth:46,maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }
        .accessibilityLabel(match.suffix.isEmpty ? "Insert \(match.emoji)" : "Replace \(match.suffix) with \(match.emoji)")
    }

    private func suggestionRow(_ row:Typing.SuggestionRow,atEdge:Bool,emoji:EmojiSuggestion?) -> some View {
        SuggestionColumns {
            suggestionButtons(row,atEdge:atEdge)
            if let emoji {
                emojiButton(emoji).overlay(alignment:.leading) {
                    Rectangle().fill(ink.opacity(dark ? 0.10 : 0.09))
                        .frame(width:1,height:24).offset(x:-0.5).allowsHitTesting(false)
                }
            }
        }
    }

    private var snippets: some View {
        HStack(spacing:6) {
            ForEach(typing.preferences.snippets,id:\.self) { snippet in
                Button {
                    showSnippets = false
                    typing.insertVerbatim(snippet)
                } label: {
                    Text(verbatim:snippet).lineLimit(1).padding(.horizontal,12)
                        .frame(maxWidth:220,minHeight:36)
                        .background(.quaternary,in:Capsule())
                }
            }
        }
    }
    @ViewBuilder private var autoFillBar:some View {
        #if os(iOS)
        if let session = typing.codeSession {
            VerificationBar(paste:allowPaste,allowLetters:typing.acceptsCodeLetters) { read in
                typing.insertCode(session:session,read:read)
            }.id(session)
        } else if typing.oneTimeCode {
            VerificationBar(paste:false,allowLetters:false,submit:nil)
        } else {
            autoFillSwitch?(false).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        #else
        EmptyView()
        #endif
    }

    private func openTools() {
        stopGestures()
        choosingShortcut = false
        toolNotice = nil
        refreshWritingTarget()
        toolsOpen = true
    }

    private func refreshWritingTarget() {
        selectionActive = typing.hasSelection
        sentenceAvailable = !selectionActive && typing.canWriteSentence && typing.sentenceDocumentIsCurrent()
    }

    private var toolsButton:some View {
        Button(action:openTools) {
            Image(systemName:"square.grid.2x2.fill")
                .font(.system(size:17))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel("Keyboard tools")
    }

    private func selectionAction(_ title:String,_ symbol:String,action:@escaping ()->Void) -> some View {
        Button {
            openTools()
            guard selectionActive else { toolNotice = .selection; return }
            action()
        } label: {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:6) {
                    Image(systemName:symbol).font(.system(size:15))
                    Text(title)
                }.fixedSize()
                Text(title)
            }
            .font(.system(size:16,weight:.medium))
            .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(SuggestionPress()).accessibilityLabel(title)
    }

    private var selectionActions:some View {
        HStack(spacing:0) {
            selectionAction("Case","textformat") {
                if !typing.previewCase() { toolNotice = typing.hasSelection ? .length : .selection }
            }
            Divider().frame(height:22)
            selectionAction("Format","list.bullet") {
                if !typing.previewFormat() { toolNotice = typing.hasSelection ? .length : .selection }
            }
            #if os(iOS)
            Divider().frame(height:22)
            selectionAction("Write","pencil.line") {
                writingChoice = nil
                typing.openAgent()
            }
            #endif
        }
    }

    private func selectedWords(_ offer:Typing.SelectionSpelling) -> some View {
        SuggestionColumns(centerSecond:false) {
            ForEach(offer.words,id:\.self) { word in
                let best = word == offer.words.first
                Button {
                    if typing.replaceSelection(with:word,id:offer.id) { selectionFeedback() }
                } label: {
                    Text(verbatim:word)
                        .font(.system(size:18,weight:best ? .medium : .regular))
                        .foregroundStyle(ink.opacity(best ? 1 : 0.8))
                        .lineLimit(1).fixedSize(horizontal:true,vertical:false)
                        .padding(.horizontal,12)
                        .frame(minWidth:0,maxWidth:.infinity,maxHeight:.infinity)
                        .background {
                            if best {
                                SuggestionHighlight(colors:colors,leadingEdge:false,animateEntry:true)
                                    .frame(maxWidth:offer.words.count == 1 ? 200 : .infinity)
                            }
                        }
                }
                .buttonStyle(SuggestionPress())
                .accessibilityLabel("Replace with "+word)
                .accessibilityHint("Replaces the selected word. Delete restores the original.")
                .overlay(alignment:.leading) {
                    if !best { Divider().frame(height:22).allowsHitTesting(false) }
                }
            }
        }
    }

    @ViewBuilder private func selectedStrip(_ offer:Typing.SelectionSpelling) -> some View {
        let actions = showingActionsFor == offer.id
        HeaderIcon(symbol:actions ? "text.badge.checkmark" : "textformat",
                   label:actions ? "Spelling suggestions" : "Selection actions") {
            showingActionsFor = actions ? nil : offer.id
        }
        if actions {
            selectionActions
        } else {
            ViewThatFits(in:.horizontal) {
                selectedWords(offer)
                ScrollView(.horizontal,showsIndicators:false) { selectedWords(offer) }
                    .scrollEdgeEffectHidden().id(offer.id)
            }
        }
    }

    private var strip: some View {
        HStack(spacing:0) {
            if calibrating {
                if let target {
                    Text("Tap "+String(target).uppercased()).font(.headline)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .accessibilityIdentifier("ducking.tapPrompt")
                }
            } else if trackpad {
                Image(systemName:"arrow.left.and.right").foregroundStyle(.secondary)
            } else if typing.reviewing || typing.review != nil || typing.reviewError {
                if typing.reviewError { Text("Review unavailable") }
                if typing.reviewing { ProgressView().controlSize(.small); Text("Checking…").padding(.leading,8) }
                if let review = typing.review {
                    if review.isEmpty { Text("No suggested edits") }
                    else {
                        ReviewPreview(text:review)
                        Button { typing.acceptReview() } label: {
                            Image(systemName:"checkmark.circle.fill").frame(width:44,height:44)
                        }.foregroundStyle(accent).accessibilityLabel("Apply edit")
                    }
                }
                Button { typing.cancelReview() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44)
                }.accessibilityLabel("Cancel review")
            } else if typing.protectedInput {
                autoFillBar
            } else if !typing.permitsTextTools {
                Color.clear
            } else if showSnippets && !typing.preferences.snippets.isEmpty {
                ViewThatFits(in:.horizontal) {
                    snippets.fixedSize(horizontal:true,vertical:false)
                    ScrollView(.horizontal,showsIndicators:false) { snippets }
                        .scrollEdgeEffectHidden()
                }
                .padding(.leading,6)
                .frame(maxWidth:.infinity,alignment:.leading)
                Button { showSnippets = false } label: {
                    Image(systemName:"xmark").frame(width:44,height:40)
                }.accessibilityLabel("Close snippets")
            } else if let pending {
                Button {
                    if typing.permitsTextTools, let fresh = Transfer.read(), fresh.id == pending.id {
                        UserDefaults.standard.set(fresh.id.uuidString,forKey:"ducking.dismissed")
                        typing.insertVerbatim(fresh.text)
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
            } else if typing.showsSelectionActions {
                if let offer = typing.selectionSpelling { selectedStrip(offer) }
                else { selectionActions }
                toolsButton
            } else if let paste = typing.recentPaste, allowPaste, !localTrial, !typing.canUndo,
                      typing.inlineActions.isEmpty {
                #if os(iOS)
                recentPasteBar(paste)
                toolsButton
                #endif
            } else {
                let action = (localTrial ? SuggestionBar.Shortcut.automatic : shortcut).visible(pasteEnabled:allowPaste,
                        hasSnippets:!typing.preferences.snippets.isEmpty,canUndo:typing.canUndo,
                        canReview:shortcut == .quickFix && typing.canReview)
                if let action {
                    shortcutButton(action)
                }
                let actions = typing.inlineActions
                let row = typing.suggestionRow
                let words = row.words
                // Use the third column for an emoji when there are only
                // two labels. Don't reserve an empty slot beside it.
                let match = typing.emojiSuggestion
                let third = words.count == 2 && actions.isEmpty ? match : nil
                if !actions.isEmpty {
                    HStack(spacing:0) {
                        ForEach(Array(actions.enumerated()),id:\.offset) { i,item in
                            if i > 0 { Divider().frame(height:24) }
                            Button { typing.perform(item) } label: {
                                Text(verbatim:item.label).font(.system(size:17))
                                    .lineLimit(1).minimumScaleFactor(0.72)
                                    .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                            }
                            .buttonStyle(SuggestionPress())
                            .accessibilityHint(item.trigger.isEmpty ? "Insert "+item.suffix : "Expand snippet")
                        }
                    }
                } else if words.isEmpty { Color.clear }
                else {
                    ViewThatFits(in:.horizontal) {
                        suggestionRow(row,atEdge:action == nil,emoji:third)
                        ScrollView(.horizontal,showsIndicators:false) {
                            suggestionRow(row,atEdge:action == nil,emoji:third)
                        }
                        .scrollEdgeEffectHidden()
                        .defaultScrollAnchor(.center)
                        .id(words)
                    }
                }
                if let match, third == nil {
                    Divider().frame(height:24)
                    emojiButton(match).frame(width:46)
                }
                if !localTrial { toolsButton }
            }
        }.frame(maxWidth:.infinity).frame(height:stripHeight)
    }

    #if os(iOS)
    @ViewBuilder private func recentPasteBar(_ offer:RecentPaste) -> some View {
        if offer.kind == .image {
            // UITextDocumentProxy cannot send an attachment or invoke
            // the host's Paste command. Never decode the image here.
            Label("Image copied · Hold field → Paste",systemImage:"photo")
                .font(.system(size:15)).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity).padding(.leading,8)
                .accessibilityLabel("Image copied. Touch and hold the field and choose Paste.")
        } else {
            let link = offer.kind != .text
            Label(link ? "Link copied" : "Text copied",systemImage:link ? "link" : "doc.on.doc")
                .font(.system(size:16)).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity).padding(.leading,6)
            Group {
                if offer.kind == .urlOnly {
                    PasteButton(payloadType:URL.self) { items in
                        typing.finishPaste(offer,items.first?.absoluteString)
                    }
                } else {
                    PasteButton(payloadType:String.self) { items in
                        typing.finishPaste(offer,items.first)
                    }
                }
            }
            .labelStyle(.titleOnly).buttonStyle(.glassProminent).controlSize(.regular)
            .accessibilityLabel(link ? "Paste link" : "Paste text")
            .id(offer.id)
        }
        Button { typing.finishPaste(offer,nil) } label: {
            Image(systemName:"xmark").font(.system(size:15,weight:.medium)).frame(width:44,height:44)
        }.accessibilityLabel("Dismiss paste suggestion")
    }

    private var pasteButton: some View {
        PasteButton(payloadType:String.self) { values in
            guard let first = values.first else { return }
            toolsOpen = false
            typing.insertVerbatim(first)
        }.accessibilityLabel("Paste text")
    }
    #endif

    @ViewBuilder private func shortcutButton(_ action:SuggestionBar.Action) -> some View {
        switch action {
        case .paste:
            #if os(iOS)
            pasteButton.labelStyle(.iconOnly).buttonStyle(.plain).frame(width:44,height:44)
            #endif
        case .snippets:
            Button { showSnippets = true } label: {
                Image(systemName:"text.badge.plus").frame(width:44,height:44)
            }.accessibilityLabel("Saved snippets")
        case .quickFix:
            Button { typing.proofread() } label: {
                Image(systemName:"text.badge.checkmark").frame(width:44,height:44)
            }.accessibilityLabel("Quick Fix").accessibilityHint("Preview a sentence edit")
        case .undo:
            Button { typing.undoLast() } label: {
                Image(systemName:"arrow.uturn.backward").font(.system(size:18)).frame(width:44,height:44)
            }.accessibilityLabel("Undo last edit")
        }
    }

    private func tool(_ title:String,_ icon:String,selected:Bool = false,action:@escaping () -> Void) -> some View {
        Button(action:action) {
            VStack(spacing:5) {
                Image(systemName:icon).font(.system(size:19))
                Text(title).font(.system(size:14,weight:.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
            .overlay(alignment:.topTrailing) {
                if selected {
                    Image(systemName:"checkmark.circle.fill")
                        .font(.system(size:17,weight:.medium))
                        .foregroundStyle(Color.accentColor).padding(6)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius:16))
    }

    private func pin(_ choice:SuggestionBar.Shortcut,_ title:String,_ icon:String) -> some View {
        tool(title,icon,selected:shortcut == choice) {
            shortcut = choice
            choosingShortcut = false
            selectionFeedback()
        }
        .accessibilityAddTraits(shortcut == choice ? .isSelected : [])
    }

    private func casePanel(_ edit:Typing.SelectionEdit) -> some View {
        VStack(spacing:8) {
            HStack {
                HeaderIcon(symbol:"chevron.left",label:"Back to tools") { typing.cancelSelectionEdit() }
                Text("Change case").font(.headline).frame(maxWidth:.infinity)
                HeaderIcon(symbol:"keyboard",label:"Back to keyboard") { resetPanels() }
            }
            GlassEffectContainer(spacing:6) {
                ForEach([[Typing.LetterCase.upper,.lower],[.words,.sentence]],id:\.self) { row in
                    HStack(spacing:8) {
                        ForEach(row,id:\.self) { style in
                            Button {
                                if typing.changeCase(style,id:edit.id) { toolsOpen = false }
                                else { toolNotice = .selection }
                            } label: {
                                VStack(spacing:3) {
                                    Text(style.rawValue).font(.system(size:14,weight:.semibold))
                                    Text(verbatim:style.apply(edit.source)).font(.system(size:13))
                                        .foregroundStyle(.secondary).privacySensitive()
                                }
                                .lineLimit(1).frame(maxWidth:.infinity,maxHeight:.infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius:16))
                            .accessibilityLabel(style.rawValue)
                        }
                    }
                }
            }
            .modifier(PanelEntrance())
        }.padding(.horizontal,12).padding(.bottom,10)
    }

    @ViewBuilder private var toolsPanel: some View {
        if let notice = toolNotice {
            let info = notice.content
            VStack(spacing:0) {
                HStack {
                    HeaderIcon(symbol:"chevron.left",label:"Back to tools") {
                        refreshWritingTarget()
                        toolNotice = nil
                    }
                    Text(info.title).font(.headline).frame(maxWidth:.infinity)
                    HeaderIcon(symbol:"keyboard",label:"Back to keyboard") { resetPanels() }
                }
                VStack(spacing:8) {
                    Image(systemName:info.icon).font(.system(size:30))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(info.heading).font(.headline)
                    Text(info.detail).font(.system(size:15)).foregroundStyle(.primary.opacity(0.75))
                        .frame(maxWidth:310)
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children:.combine)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .padding(.bottom,16)
                .modifier(PanelEntrance())
            }.padding(.horizontal,12)
        } else {
            toolsGrid
        }
    }

    private var toolsGrid: some View {
        VStack(spacing:10) {
            HStack(spacing:6) {
                HeaderIcon(symbol:choosingShortcut ? "chevron.left" : "keyboard",
                           label:choosingShortcut ? "Back to tools" : "Back to keyboard") {
                    if choosingShortcut { choosingShortcut = false } else { toolsOpen = false }
                }
                #if os(iOS)
                if !choosingShortcut && typing.permitsTextTools {
                    Button(selectionActive || sentenceAvailable ? "Write" : "Ask") {
                        writingChoice = nil
                        typing.openAgent()
                    }
                        .font(.system(size:15,weight:.semibold))
                        .frame(width:44,height:44).contentShape(Rectangle())
                        .accessibilityLabel(selectionActive ? "Edit selection" :
                                            sentenceAvailable ? "Write last sentence" : "Ask your agent")
                }
                #endif
                if choosingShortcut {
                    Text("Pin a shortcut").frame(maxWidth:.infinity)
                } else {
                    #if os(iOS)
                    Button { palette = true } label: {
                        Label("Tools",systemImage:"magnifyingglass")
                            .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                    }.accessibilityLabel("Search tools")
                    #else
                    Text("Keyboard tools").frame(maxWidth:.infinity)
                    #endif
                }
                #if os(iOS)
                if !choosingShortcut && !typing.field.literal {
                    Button { showingGIFs = true } label: {
                        Text("GIF").font(.system(size:15,weight:.semibold))
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel("Search GIFs")
                }
                #endif
                HeaderIcon(symbol:choosingShortcut ? "xmark" : "pin",
                           label:choosingShortcut ? "Cancel" : "Choose shortcut") {
                    choosingShortcut.toggle()
                }
            }
            .buttonStyle(.plain)
            .frame(height:44)
            GlassEffectContainer(spacing:6) {
                if choosingShortcut {
                    HStack(spacing:10) {
                        pin(.automatic,"Automatic","sparkles")
                        pin(.quickFix,"Quick Fix","text.badge.checkmark")
                        pin(.hidden,"None","eye.slash")
                    }
                    HStack(spacing:10) {
                        pin(.snippets,"Snippets","text.badge.plus")
                        #if os(iOS)
                        pin(.paste,"Paste","clipboard")
                        #endif
                    }
                } else {
                    HStack(spacing:10) {
                        if selectionActive {
                            tool("Change case","textformat") {
                                if !typing.previewCase() {
                                    toolNotice = typing.hasSelection ? .length : .selection
                                }
                            }
                        } else {
                            tool("Review","wand.and.stars") {
                                toolsOpen = false
                                typing.proofread()
                            }.disabled(!typing.canReview).opacity(typing.canReview ? 1 : 0.45)
                        }
                        tool("Snippets","text.badge.plus") {
                            if typing.preferences.snippets.isEmpty {
                                toolNotice = .snippets
                            } else {
                                toolsOpen = false
                                showSnippets = true
                            }
                        }
                        #if os(iOS)
                        if allowPaste {
                            pasteButton.buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius:16))
                                .frame(maxWidth:.infinity,maxHeight:.infinity)
                        } else {
                            tool("Paste","clipboard") {
                                toolNotice = .paste
                            }
                        }
                        #endif
                    }
                    HStack(spacing:10) {
                        tool("Undo","arrow.uturn.backward") {
                            toolsOpen = false
                            typing.undoLast()
                        }.disabled(!typing.canUndo).opacity(typing.canUndo ? 1 : 0.45)
                        tool("Cursor left","arrow.left.to.line") { typing.moveCursor(-1) }
                        tool("Cursor right","arrow.right.to.line") { typing.moveCursor(1) }
                    }
                }
            }
            .modifier(PanelEntrance())
            .id(choosingShortcut)
        }
        .padding(.horizontal,12).padding(.bottom,10)
    }

    private func openEmoji() {
        typing.inputClick()
        stopGestures()
        emoji = true
    }

    private func changeLayout() {
        typing.inputClick()
        if emoji {
            // A second thumb can press ABC while Delete is still held.
            // The disappearing button may never deliver its touch-up.
            stopGestures()
            emoji = false
            typing.symbols = false
        } else {
            typing.symbols.toggle()
        }
        typing.alternate = false
    }

    private func domainKey(_ tap:AddressEnding?,width:CGFloat,height:CGFloat,w:CGFloat,actionWidth:CGFloat) -> some View {
        DomainKey(typing:typing,tap:tap,width:width,height:height,boardWidth:10*w+2*outerInset,
                  trailing:actionWidth,fill:keyFill,portrait:portraitExtension,feedback:selectionFeedback)
    }

    private func bottom(_ w:CGFloat, _ h:CGFloat, pitch:CGFloat) -> some View {
        let address = typing.emailKeys || typing.field == .url || (typing.webKeys && !emoji)
        let leading = address ? 2.5*w - (switcher == nil ? 0 : 1.12*w) : 1.25*w
        let actionWidth = (typing.webKeys && !emoji ? 1.75 : 2.5)*w + outerInset
        return HStack(spacing:0) {
            // A Button's expanded release region reaches into #+=. A
            // completed slide (including cancellation) must consume the tap.
            tile(typing.symbols || emoji ? "ABC" : "123",fill:control)
                .transaction { $0.animation = nil }
                .padding(.leading,outerInset).contentShape(Rectangle())
                .frame(width:leading+outerInset)
                .gesture(symbolGesture(w,pitch).exclusively(before:TapGesture().onEnded { changeLayout() }))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { changeLayout() }
                .id(typing.addressSession)
            .contextMenu {
                if typing.webKeys && !emoji && searchHeader == nil {
                    Button("Emoji",systemImage:"face.smiling",action:openEmoji)
                }
                Button(marginGuideVisible ? "Hide side tap areas" : "Show side tap areas") {
                    if systemBackdrop { guideHidden.toggle() } else { showMargins.toggle() }
                }
                if !localTrial {
                    Button("Reset touch learning",role:.destructive) { typing.resetTouchLearning() }
                    Button("Reset typing habits",role:.destructive) { typing.resetTypingHabits() }
                    Button("Reset correction memory",role:.destructive) { typing.resetPreferences() }
                }
            }
            if let switcher { switcher.frame(width:w*1.12) }
            if !address && !typing.field.literal && searchHeader == nil {
                if emoji {
                    deleteKey.frame(width:1.25*w)
                } else {
                    Button(action:openEmoji) {
                        tile("face.smiling",icon:true,fill:control)
                    }.frame(width:1.25*w).accessibilityLabel("Emoji")
                }
            }
            if typing.field == .url {
                Button { typing.tap(".") } label: { tile(".") }
                Button { typing.tap("/") } label: { tile("/") }
                domainKey(.com,width:w*5/3,height:h,w:w,actionWidth:actionWidth)
            } else {
                spaceKey
                if typing.emailKeys {
                    Button { typing.tap("@") } label: { tile("@") }.frame(width:1.25*w)
                    domainKey(nil,width:1.25*w,height:h,w:w,actionWidth:actionWidth)
                } else if typing.webKeys && !emoji {
                    domainKey(nil,width:w,height:h,w:w,actionWidth:actionWidth)
                } else if typing.field == .normal && typing.inputLayout == .social {
                    Button { typing.tap("@") } label: { tile("@") }.frame(width:w)
                    Button { typing.tap("#") } label: { tile("#") }.frame(width:w)
                }
            }
            let action = typing.returnAction
            let prominent = action.prominent && !typing.returnDisabled
            Button { typing.tap("\n") } label: {
                tile(action.symbol,icon:true,fill:prominent ? (action == .emergency ? Color.red : accent) : control)
                    .foregroundStyle(prominent ? (action == .emergency ? Color.white : colors.actionText) : ink)
                    .padding(.trailing,outerInset).contentShape(Rectangle())
            }
            .frame(width:actionWidth)
            .accessibilityLabel(action.label)
            .disabled(typing.returnDisabled)
        }.frame(height:h).disabled(calibrating)
            .opacity(calibrating ? 0.55 : 1)
            .accessibilityHidden(calibrating)
        // The grid uses zIndex 1 for letter previews. Lift the address row
        // above it so the domain picker can cover the bottom letter row.
        .zIndex(address ? 2 : 0)
    }
    private static let dialLetters = ["","","ABC","DEF","GHI","JKL","MNO","PQRS","TUV","WXYZ"]
    private func digitKey(_ digit:Int, height:CGFloat) -> some View {
        let value = String(digit)
        // Keep the full cell tappable. Only the key face is inset. Match
        // the system's shared baseline even for 0 and 1 without letters.
        let dial = height >= 48 && typing.field == .number
        return Button { typing.tap(value) } label: {
            ZStack {
                Text(value).font(.system(size:22)).offset(y:dial ? -5 : 0)
                if dial && digit >= 2 {
                    Text(Self.dialLetters[digit]).font(.system(size:9,weight:.bold))
                        .tracking(2).offset(y:14)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(keyFill,in:RoundedRectangle(cornerRadius:7.5,style:.continuous))
            .padding(.horizontal,3).padding(.top,2).padding(.bottom,4)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(value))
    }
    private func numbers(_ h:CGFloat) -> some View {
        VStack(spacing:0) {
            ForEach(0..<3,id:\.self) { y in
                HStack(spacing:0) {
                    ForEach(1..<4,id:\.self) { x in
                        digitKey(y*3+x,height:h)
                    }
                }.frame(height:h)
            }
            HStack(spacing:0) {
                if typing.field == .decimal {
                    let decimal = Locale.current.decimalSeparator ?? "."
                    Button { typing.tap(decimal) } label: { tile(decimal,fill:.clear) }
                } else if let switcher { switcher.frame(maxWidth:.infinity) }
                else { Color.clear }
                digitKey(0,height:h)
                deleteKey
            }.frame(height:h)
        }
        .padding(.horizontal,2)
    }

    @ViewBuilder private var activeTool:some View {
        if let edit = typing.selectionEdit {
            switch edit.tool {
            case .changeCase: casePanel(edit)
            case .format:
                FormatPanel(edit:edit,back:typing.cancelSelectionEdit,keyboard:resetPanels) { style in
                    if typing.applyFormat(style,id:edit.id) { toolsOpen = false }
                    else { toolNotice = .selection }
                }.id(edit.id)
            }
        } else {
            otherTools
        }
    }

    @ViewBuilder private var otherTools:some View {
        #if os(iOS)
        if let session = typing.agentSession, typing.permitsTextTools {
            // A search or Ask request must never inherit a draft.
            let sentence = sentenceAvailable && !palette && !selectionActive
            AgentPanel(fullAccess:allowPaste,settings:typing.preferences,
                       writingFirst:palette,preferred:writingChoice,close:{
                           typing.closeAgent()
                           refreshWritingTarget()
                       },
                       sentence:sentence ? { typing.writingSentence(session:session) } : nil,
                       replaceSentence:{ answer,source in
                           guard typing.replaceSentence(answer,session:session,replacing:source) else { return false }
                           toolsOpen = false
                           writingChoice = nil
                           return true
                       },
                       selection:{ typing.agentSelection(session:session,onDevice:$0) }) { answer,selection,local in
                guard typing.agentSession == session else { return }
                palette = false
                writingChoice = nil
                toolsOpen = false
                typing.insertAnswer(answer,session:session,replacing:selection,onDevice:local)
            }.id(session)
        } else if palette {
            CommandPalette(settings:typing.preferences,fullAccess:allowPaste,hand:$hand,query:$paletteQuery,
                           close:{ palette = false },keyboard:{ resetPanels() },
                           insert:{ value in
                guard toolsOpen, palette, typing.permitsTextTools else { return }
                resetPanels()
                typing.insertVerbatim(value)
            },write:{ choice in
                writingChoice = choice
                typing.openAgent()
            },action:{ name in
                palette = false
                switch name {
                case "Quick Fix": toolsOpen = false; typing.proofread()
                case "GIFs": showingGIFs = true
                default: break
                }
            },canReview:typing.canReview,canGIF:!typing.field.literal)
        } else if showingGIFs && !typing.field.literal {
            GIFPanel(key:typing.preferences.giphyKey,fullAccess:allowPaste,
                     settings:typing.preferences) { showingGIFs = false }
        } else { toolsPanel }
        #else
        toolsPanel
        #endif
    }

    @ViewBuilder private func numberPanel(_ h:CGFloat, reserve:CGFloat) -> some View {
        HStack {
            if typing.field == .decimal, let switcher { switcher.frame(width:44) }
            if typing.protectedInput {
                autoFillBar
            } else {
                #if os(iOS)
                if let practicePlayback {
                    // The sample has no access to VerificationBar,
                    // pending handoffs, Paste or the document.
                    Button {
                        practicePlayback.field.replay()
                    } label: {
                        Text(verbatim:PracticeField.example.value)
                            .monospacedDigit()
                            .frame(maxWidth:.infinity,minHeight:44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Fill sample code ending in 59")
                    .accessibilityIdentifier("ducking.sampleKey")
                } else { Spacer() }
                #else
                Spacer()
                #endif
            }
            Button { typing.tap("\n") } label: {
                Image(systemName:typing.returnAction.symbol).font(.system(size:21))
                    .frame(width:60,height:44).contentShape(Rectangle())
            }
            .accessibilityLabel(typing.returnAction.label)
            .disabled(typing.returnDisabled)
        }.frame(height:reserve)
        numbers(h)
    }

    @ViewBuilder private func emojiPanel(_ h:CGFloat, width:CGFloat) -> some View {
        // Show complete columns at rest, including after a scroll.
        let columns = max(1,floor(width/44))
        let cell = width/columns
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHGrid(rows:Array(repeating:GridItem(.fixed(h),spacing:0),count:3),spacing:0) {
                ForEach(Array("😂❤️😭🤣🥹😍😊🙏🔥🥰💀✨🙌🤔🫶😅😎🥲😄😬😔😘😁🥳😌😜😮‍💨🫡😩🙃🤦‍♀️💯👍👀💪🤝🎉👏👌🤷‍♂️😏👋✅😆😳🤗🥺🌹🫠😇💙💕😢🤍🥶😋🫣🤞🌎☕️🚀🍕🎵⚡️"),id:\.self) { c in
                    Button { typing.tap(String(c)) } label: {
                        Text(String(c)).font(.system(size:30))
                            .frame(width:cell,height:h).contentShape(Rectangle())
                    }
                }
            }
            .scrollTargetLayout()
        }
        .frame(height:h*3)
        .scrollTargetBehavior(.viewAligned)
        .scrollEdgeEffectHidden()
        .modifier(PanelEntrance())
    }

    var body: some View {
        GeometryReader { bounds in
            let narrow = hand != 0 && portraitExtension && !typing.field.numeric && !toolsOpen &&
                !calibrating && !localTrial && searchHeader == nil && !emoji && bounds.size.width >= 360
            let gap = narrow ? min(68,bounds.size.width-312) : 0
            let w = max(1,(bounds.size.width-gap-2*outerInset)/10)
            let reserve = portraitExtension ? SuggestionBar.portraitReserve : stripHeight
            // Emoji replaces only the three letter rows. Preserve the
            // bottom-row height and inset on 253 pt keyboards.
            let regular = portraitExtension && abs(bounds.size.height-SuggestionBar.regularHeight) < 0.5
                && !typing.field.numeric
            let h = regular ? SuggestionBar.regularPitch : max(1,(bounds.size.height-reserve)/4)
            // Keep the types of inactive panels out of the letter grid's
            // first layout. Erase only whole alternate panels so keys,
            // suggestions and their gestures retain their SwiftUI identity.
            VStack(spacing:0) {
                if typing.field.numeric {
                    AnyView(numberPanel(h,reserve:reserve))
                } else if toolsOpen && !calibrating && typing.permitsTextTools {
                    AnyView(activeTool)
                } else {
                    Group {
                        if let searchHeader { searchHeader } else { strip }
                    }.frame(height:reserve)
                        .padding(.bottom,emoji && !typing.field.literal ? 0 : -topSlop)
                    if emoji && !typing.field.literal {
                        AnyView(emojiPanel(h,width:bounds.size.width))
                    } else { grid(w,h,narrow:narrow) }
                    // Reclaim the unused padding beneath the spacebar.
                    // The host owns everything below the extension edge.
                    bottom(w,regular ? h-4 : h,pitch:h)
                        .padding(.bottom,regular ? -7 : 0)
                }
            }
            .frame(width:max(1,bounds.size.width-gap))
            .frame(maxWidth:.infinity,alignment:hand < 0 ? .leading : .trailing)
            .overlay(alignment:hand < 0 ? .trailing : .leading) {
                if narrow {
                    Button { hand = 0 } label: {
                        Image(systemName:hand < 0 ? "chevron.right" : "chevron.left")
                            .frame(width:gap,height:100).contentShape(Rectangle())
                    }.accessibilityLabel("Full width keyboard")
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(ink)
        .padding(.bottom,calibrating || localTrial ? calibrationFooter : systemBackdrop ? 0 : 3)
        // The light calibration screen has a white background behind white keycaps.
        .modifier(KeyboardMaterial(opaque:reduceTransparency || ((calibrating || localTrial) && !dark),
                                   dark:dark,systemBackdrop:systemBackdrop))
        .task(id:typing.permitsTextTools) {
            guard !calibrating, !localTrial, searchHeader == nil, typing.permitsTextTools else {
                pending = nil
                return
            }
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
        #if os(iOS)
        .onChange(of:practicePlayback?.id) { _,request in
            guard request != nil else { return }
            // Show the letter grid for an explicit replay. Keep any in-progress
            // question or GIF search intact and never cover it with the lesson.
            guard !showingGIFs, typing.agentSession == nil else {
                practicePlayback?.cancel()
                return
            }
            if typing.symbols { typing.symbols = false; typing.alternate = false }
            if emoji || toolsOpen { resetPanels() }
        }
        #endif
        .onChange(of:palette) { _,open in if !open { paletteQuery = "" } }
        .onChange(of:typing.field) { _,_ in resetPanels() }
        .onChange(of:typing.inputLayout) { _,_ in resetPanels() }
        .onChange(of:typing.options) { _,_ in showSnippets = false }
        .onDisappear { resetPanels(); showMargins = false }
    }
    private func resetPanels() {
        typing.cancelSelectionEdit()
        typing.closeAgent()
        toolsOpen = false
        showingGIFs = false
        palette = false
        paletteQuery = ""
        writingChoice = nil
        emoji = false
        showSnippets = false
        stopGestures()
    }
    private func stopGestures() {
        stopDelete()
        gridControl = nil
        contactLetter = nil
        stopSpace()
        holding?.cancel()
        holding = nil
        bubble = nil
        trail = []
        choices = []
    }
}

#if os(iOS)
import UIKit

// Preserve individual lifts and their hardware timestamps even when
// two Space taps land in the same SwiftUI update.
private struct SpaceContact: UIViewRepresentable {
    let change:(CGFloat)->Void
    let end:(Bool,Double)->Void
    func makeUIView(context:Context) -> Surface { Surface() }
    func updateUIView(_ view:Surface, context:Context) {
        view.change = change
        view.end = end
    }
    final class Surface: UIView {
        var change:((CGFloat)->Void)?
        var end:((Bool,Double)->Void)?
        private var start = CGFloat.zero
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
            guard let touch = touches.first else { return }
            start = touch.location(in:self).x
            change?(0)
        }
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
            if let touch = touches.first { change?(touch.location(in:self).x-start) }
        }
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
            if let touch = touches.first { end?(false,touch.timestamp) }
        }
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
            end?(true,0)
        }
    }
}

// A second thumb often lands before the first lifts. Commit the older
// contact first, then start a new path instead of merging the two strokes.
@MainActor protocol GridTouchFiltering {
    var narrow:Bool { get }
    func accepts(_ touch:UITouch) -> Bool
    func finish(at end:Double, rollover:Bool)
}

private struct ContactSurface: UIViewRepresentable {
    let narrow:Bool
    let isCalibration: Bool
    let calibrationFeedback: CGFloat?
    let swipeImpact:CGFloat?
    let origin: CGPoint
    let grid: TapGrid
    let register: (UIView) -> Void
    let highlightMargins: Bool
    let ink: SwipeInk
    let width: CGFloat
    let reduceMotion: Bool
    let show: ([CGPoint]) -> Void
    let commit: ([CGPoint],Double,Double,Bool,SwipeMotion) -> Void
    func makeUIView(context: Context) -> Contacts {
        let v = Contacts()
        v.isMultipleTouchEnabled = true
        v.isAccessibilityElement = false
        return v
    }
    func updateUIView(_ v: Contacts, context: Context) {
        v.origin = origin
        v.grid = grid
        v.updateTargets(highlight:highlightMargins)
        v.configureTrail(ink,width:width,reduce:reduceMotion)
        v.narrow = narrow
        v.isCalibration = isCalibration
        v.calibrationFeedback = calibrationFeedback
        v.swipeImpact = swipeImpact
        v.show = show
        v.commit = commit
        register(v)
    }
    // Use a real control for each letter and side strip. Forward the same touches to
    // the grid so swipes and two-thumb rollover still use a single path.
    final class GridPad: UIControl {
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
            isHighlighted = true
            superview?.touchesBegan(touches,with:event)
        }
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
            superview?.touchesMoved(touches,with:event)
        }
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
            isHighlighted = false
            superview?.touchesEnded(touches,with:event)
        }
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
            isHighlighted = false
            superview?.touchesCancelled(touches,with:event)
        }
        override var isHighlighted:Bool {
            didSet { layer.opacity = isHighlighted ? 0.35 : 1 }
        }
    }

    final class Contacts: UIView, GridTouchFiltering {
        private let line = CAShapeLayer()
        private var trailInk = SwipeInk.hidden
        private var reduced = false
        private var canDraw = false
        func configureTrail(_ ink:SwipeInk, width:CGFloat, reduce:Bool) {
            reduced = reduce
            guard ink != trailInk || width != line.lineWidth else { return }
            trailInk = ink
            if line.superlayer == nil {
                line.fillColor = nil
                line.lineJoin = .round
                line.lineCap = .round
                line.zPosition = 1
                line.actions = ["path":NSNull(),"opacity":NSNull(),"strokeColor":NSNull(),"lineWidth":NSNull()]
                layer.addSublayer(line)
            }
            line.lineWidth = width
            line.strokeColor = UIColor(ink.color).withAlphaComponent(0.74).cgColor
            if ink == .hidden { line.path = nil }
        }
        private func drawTrace() {
            guard canDraw, trailInk != .hidden, path.count > 3, let first = path.first,
                  let end = path.last, let grid else { return }
            if line.path == nil && hypot(first.x-end.x,first.y-end.y) < 0.6*grid.width { return }
            // Smooth only the visual path. Use a bounded tail, independent
            // of total swipe duration, and keep the finger endpoint exact.
            let trace = CGMutablePath()
            var previous = path[max(0,path.count-48)]
            trace.move(to:previous)
            for point in path.suffix(47) {
                trace.addQuadCurve(to:CGPoint(x:(point.x+previous.x)/2,y:(point.y+previous.y)/2),control:previous)
                previous = point
            }
            trace.addLine(to:end)
            line.position = origin
            line.opacity = 1
            line.path = trace
        }
        private func endTrace() {
            guard line.path != nil else { return }
            if !reduced {
                let fade = CABasicAnimation(keyPath:"opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.115
                line.add(fade,forKey:"lift")
            }
            line.opacity = 0
        }

        private lazy var margins = (0..<4).map { _ in makePad() }
        private lazy var letters = (0..<26).map { _ in makePad() }
        private func makePad() -> GridPad {
            let pad = GridPad()
            pad.isAccessibilityElement = false
            // The backdrop supplies continuous coverage for remote hits.
            // Painting the overlapping controls leaves seams between keys.
            pad.backgroundColor = .clear
            pad.isMultipleTouchEnabled = true
            addSubview(pad)
            return pad
        }
        private var lastLayout: [CGFloat] = []
        func updateTargets(highlight:Bool) {
            guard let grid else { return }
            let layout:[CGFloat] = [grid.width,grid.height,origin.x,origin.y,
                CGFloat(grid.areas.upperShare),CGFloat(grid.areas.edgeReach),
                CGFloat(grid.areas.leftShare),CGFloat(grid.areas.letterShare),highlight ? 1 : 0,
                CGFloat(grid.rows[1].count),CGFloat(grid.rows[2].count)]
            guard lastLayout != layout else { return }
            lastLayout = layout
            let shift = grid.rowShift
            var index = 0
            for row in grid.rows.indices {
                for column in 0..<grid.rows[row].count {
                    // Overlap the native capture surfaces by a point on each
                    // side. The shared grid still decides the exact cutoff.
                    letters[index].frame = grid.keyFrame(row:row,column:column,top:origin.y)
                        .insetBy(dx:-1,dy:-1)
                    index += 1
                }
            }
            for unused in letters.dropFirst(index) { unused.frame = .zero }
            for i in 0..<4 {
                let row = i/2
                let margin = grid.sideMargin(row:row)
                let pad = margins[i]
                let x = i.isMultiple(of:2) ? margin.blank-margin.active : 10*grid.width+2*origin.x-margin.blank
                let y = row == 0 ? 0 : origin.y+grid.height+shift
                let height = row == 0 ? origin.y+grid.height+shift : grid.height
                pad.frame = CGRect(x:x,y:y,width:margin.active,height:height)
                pad.backgroundColor = highlight ? UIColor.systemBlue.withAlphaComponent(0.45)
                                               : .clear
            }
        }
        var grid: TapGrid?
        func accepts(_ touch:UITouch) -> Bool {
            guard let grid, grid.areas.edgeReach < 100 else { return true }
            let p = position(touch)
            return grid.resolve(Point(p.x/grid.width,p.y/grid.height)) != .ignored
        }
        var origin = CGPoint.zero
        private func position(_ touch:UITouch) -> CGPoint {
            let p = touch.location(in:self)
            return CGPoint(x:p.x-origin.x,y:p.y-origin.y)
        }
        var narrow = false
        var isCalibration = false
        var calibrationFeedback: CGFloat?
        var swipeImpact:CGFloat?
        private var ticks:SwipeTicks?
        private lazy var generator = UIImpactFeedbackGenerator(style:.light,view:self)
        var show: (([CGPoint]) -> Void)?
        var commit: (([CGPoint],Double,Double,Bool,SwipeMotion) -> Void)?
        private var roll = ThumbRoll<ObjectIdentifier>()
        private var active: UITouch?
        private var path = [CGPoint]()
        private var began = 0.0
        private var overlapped = false
        private var motion = SwipeMotion()
        func finish(at end:Double, rollover:Bool = false) {
            guard active != nil else { return }
            ticks = nil
            endTrace()
            let samples = path
            path.removeAll()
            active = nil
            roll.committed()
            commit?(samples,began,max(0,end-began),rollover || overlapped,motion)
            motion = SwipeMotion()
            overlapped = false
            show?([])
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            // A simultaneous event may be split across UIControls. Read its
            // grid contacts together so callback order cannot reorder letters.
            var batch = touches
            for touch in event?.allTouches ?? [] where touch.phase == .began {
                if touch.view === self || touch.view?.superview === self { batch.insert(touch) }
            }
            for touch in batch.sorted(by:{ $0.timestamp < $1.timestamp }) {
                guard accepts(touch), let grid else { continue }
                let id = ObjectIdentifier(touch)
                let p = position(touch)
                let hit = grid.resolve(Point(p.x/grid.width,p.y/grid.height))
                let letter:Bool
                if case .key(let key) = hit { letter = key.isLetter } else { letter = false }
                guard !roll.contains(id) else { continue }
                if let calibrationFeedback {
                    generator.impactOccurred(intensity:calibrationFeedback,at:touch.location(in:self))
                    generator.prepare()
                }
                let rolling = active != nil
                finish(at:touch.timestamp,rollover:rolling)
                guard let quickPair = roll.begin(id,time:touch.timestamp,letter:letter) else { continue }
                overlapped = rolling || quickPair
                active = touch
                began = touch.timestamp
                canDraw = letter
                if swipeImpact != nil, letter, !overlapped, case .key(let key) = hit {
                    ticks = SwipeTicks(start:Point(p.x/grid.width,p.y/grid.height),key:key,time:began)
                }
                line.removeAnimation(forKey:"lift")
                line.path = nil
                path = [p]
                show?(path)
                if quickPair && !isCalibration {
                    finish(at:began,rollover:true)
                }
            }
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let t = active, touches.contains(t) else { return }
            // Coalesced samples recover corners between display frames.
            for sample in event?.coalescedTouches(for:t) ?? [t] {
                let point = position(sample)
                if let last = path.last, hypot(point.x-last.x,point.y-last.y) < 1 { continue }
                guard path.count < 512 else { break }
                if let grid, let start = path.first {
                    motion.observe(start:Point(start.x/grid.width,start.y/grid.height),
                                   point:Point(point.x/grid.width,point.y/grid.height),at:sample.timestamp-began)
                }
                path.append(point)
            }
            drawTrace()
            if let swipeImpact, let grid, path.count > 3, let end = path.last,
               ticks?.crossed(Point(end.x/grid.width,end.y/grid.height),at:t.timestamp,grid:grid) == true {
                generator.impactOccurred(intensity:swipeImpact,at:t.location(in:self))
                generator.prepare()
            }
            show?(path)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches where roll.lift(ObjectIdentifier(touch)) {
                path.append(position(touch))
                finish(at:touch.timestamp)
            }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches where roll.lift(ObjectIdentifier(touch)) {
                ticks = nil
                endTrace()
                path = []
                motion = SwipeMotion()
                active = nil
                roll.committed()
                show?([])
            }
        }
    }
}
#endif

// Short edits need no scrolling. Keep the system scroll-edge blur
// out of the single line of text when a longer edit needs scrolling.
struct ReviewPreview: View {
    let text: String

    var body: some View {
        let label = Text(text).font(.body).lineLimit(1).fixedSize()
        ViewThatFits(in:.horizontal) {
            label
            ScrollView(.horizontal,showsIndicators:false) {
                label.frame(height:SuggestionBar.height)
            }
            .scrollEdgeEffectHidden()
            .id(text)
        }
        .padding(.horizontal,10)
        .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct SuggestionColumns: SwiftUI.Layout {
    var centerSecond = true
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        if let width = proposal.width, width.isFinite {
            return CGSize(width:width,height:SuggestionBar.height)
        }
        let ideal = subviews.map { Double($0.sizeThatFits(.unspecified).width) }
        return CGSize(width:SuggestionBar.requiredWidth(ideal:ideal),height:SuggestionBar.height)
    }

    func placeSubviews(in bounds:CGRect, proposal:ProposedViewSize, subviews:Subviews, cache:inout ()) {
        let ideal = subviews.map { Double($0.sizeThatFits(.unspecified).width) }
        let widths = centerSecond ? SuggestionBar.columnWidths(available:bounds.width,ideal:ideal)
                                  : SuggestionBar.widths(available:bounds.width,ideal:ideal)
        var x = bounds.minX
        for (view,width) in zip(subviews,widths) {
            view.place(at:CGPoint(x:x,y:bounds.midY),anchor:.leading,
                       proposal:ProposedViewSize(width:width,height:bounds.height))
            x += CGFloat(width)
        }
    }
}

private struct KeyboardMaterial: ViewModifier {
    let opaque: Bool
    let dark: Bool
    let systemBackdrop: Bool
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:26,style:.continuous)
        if systemBackdrop {
            // The remote keyboard host can drop taps over fully transparent
            // pixels before UIKit hit testing. Use a uniform wash so the
            // entire button frames work without drawing individual badges.
            content.background(Color.primary.opacity(0.02))
        } else if opaque {
            content.background(dark ? Color(white:0.15) : Color(white:0.87),in:shape)
        } else {
            content.background { Color.clear.glassEffect(.regular,in:shape) }
        }
    }
}

#if os(iOS)
import MapKit

private struct ToolResult {
    let title:String
    let detail:String
    let insertion:String
}

private struct CommandPalette:View {
    let settings:Preferences
    let fullAccess:Bool
    @Binding var hand:Int
    @Binding var query:String
    let close:()->Void
    let keyboard:()->Void
    let insert:(String)->Void
    let write:(WritingChoice?)->Void
    let action:(String)->Void
    let canReview,canGIF:Bool
    @State private var searching = false
    private enum Page {
        case commands
        case loading(ToolLookup)
        case results(ToolLookup,[ToolResult])
        case empty(ToolLookup,String)

        var service:ToolLookup? {
            switch self {
            case .commands: nil
            case .loading(let service), .results(let service,_), .empty(let service,_): service
            }
        }
        var request:ToolLookup? {
            if case .loading(let service) = self { return service }
            return nil
        }
    }
    @State private var page = Page.commands
    @State private var showingLinks = false
    private func finishSearch(_ text:String) {
        query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        showingLinks = false
        searching = false
    }
    private func row(_ name:String,_ icon:String, detail:String? = nil,_ tap:@escaping ()->Void) -> some View {
        Button(action:tap) {
            HStack {
                Image(systemName:icon).frame(width:26).foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:2) {
                    Text(verbatim:name).lineLimit(3)
                    if let detail {
                        Text(verbatim:detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                }.multilineTextAlignment(.leading).padding(.vertical,detail == nil ? 0 : 6)
                Spacer(minLength:0)
                if detail != nil {
                    Image(systemName:"chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }.frame(minHeight:44).contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim:name))
        .accessibilityHint(Text(verbatim:detail ?? ""))
    }
    private func back() {
        if case .commands = page { close() } else { page = .commands }
    }
    private func resultRow(_ item:ToolResult, service:ToolLookup) -> some View {
        Button { insert(item.insertion) } label: {
            HStack(spacing:12) {
                Image(systemName:service.icon).font(.title3).foregroundStyle(.tint)
                    .frame(width:26).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text(verbatim:item.title).font(.body.weight(.medium)).lineLimit(2)
                    if !item.detail.isEmpty {
                        Text(verbatim:item.detail).font(.footnote)
                            .foregroundStyle(.primary.opacity(0.72)).lineLimit(2)
                    }
                }.multilineTextAlignment(.leading)
                Spacer(minLength:0)
                Image(systemName:service.isLink ? "link" : "text.insert")
                    .font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            }.padding(.vertical,6).frame(minHeight:48).contentShape(Rectangle())
        }
        .accessibilityHint(service.isLink ? "Insert the title and link" : "Insert this result")
        .accessibilityIdentifier("ducking.result."+service.rawValue)
        .privacySensitive()
    }

    @ViewBuilder private var content:some View {
        switch page {
        case .commands: commands
        case .loading(let service):
            ProgressView("Searching "+service.rawValue).padding(.vertical,26)
        case .empty(let service,let reason):
            VStack(spacing:8) {
                Text(reason).multilineTextAlignment(.center).font(.subheadline)
                if service != .paste {
                    Button("Edit search") {
                        page = .commands
                        searching = true
                    }.frame(minHeight:44)
                }
            }.padding(.vertical,12)
        case .results(let service,let items):
            ForEach(Array(items.enumerated()),id:\.offset) { index,item in
                if index > 0 { Divider().padding(.leading,38) }
                resultRow(item,service:service)
            }
        }
    }

    var body:some View {
        if searching {
            PanelQuery(text:query,settings:settings,previewWriting:{ text,choice in
                finishSearch(text)
                write(choice)
            },cancel:{ searching = false },submit:finishSearch)
        } else {
            VStack(spacing:0) {
                HStack {
                    HeaderIcon(symbol:"chevron.left",label:"Back") { back() }
                    if let service = page.service {
                        VStack(spacing:1) {
                            Text(service.rawValue).font(.subheadline.weight(.semibold))
                            if case .results = page {
                                Text(service.isLink ? "Tap to insert title and link" : "Tap to insert")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth:.infinity)
                    } else {
                        Button { searching = true } label: {
                            Label(query.isEmpty ? "Search or enter a value" : query,systemImage:"magnifyingglass")
                                .lineLimit(1).frame(maxWidth:.infinity,minHeight:44)
                        }.accessibilityLabel("Search commands")
                        if !query.isEmpty { HeaderIcon(symbol:"xmark",label:"Clear search") { finishSearch("") } }
                    }
                    HeaderIcon(symbol:"keyboard",label:"Back to keyboard",action:keyboard)
                }
                ScrollView {
                    LazyVStack(spacing:2) { content }.padding(.horizontal,12)
                }.scrollEdgeEffectHidden().id(page.service)
            }.padding(.horizontal,8).modifier(PanelEntrance())
            .task(id:page.request) {
                guard let service = page.request, fullAccess else { return }
                do {
                    let output = try await service.fetch(query)
                    guard !Task.isCancelled, page.request == service else { return }
                    page = output.isEmpty ? .empty(service,service.emptyHint) : .results(service,output)
                } catch {
                    guard !Task.isCancelled, page.request == service else { return }
                    page = .empty(service,"Couldn’t reach "+service.rawValue+". Check your connection and try again.")
                }
            }
        }
    }

    @ViewBuilder private func command(_ item:ToolSearch.Item) -> some View {
        switch item {
        case .layout:
            HStack {
                ForEach([-1,0,1],id:\.self) { side in
                    Button {
                        hand = side
                        keyboard()
                    } label: {
                        HStack(spacing:5) {
                            if side < 0 { Image(systemName:"chevron.left") }
                            Text(side == 0 ? "Full" : side < 0 ? "Left" : "Right")
                            if side > 0 { Image(systemName:"chevron.right") }
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                        .background {
                            if side == hand { Capsule().fill(.quaternary).padding(.vertical,5) }
                        }
                    }.accessibilityLabel(side == 0 ? "Full width" : side < 0 ? "Left hand" : "Right hand")
                        .accessibilityAddTraits(hand == side ? .isSelected : [])
                }
            }
        case .keys(let keys):
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(keys,id:\.self) { value in
                        Button(value) { insert(value) }.frame(minWidth:44,minHeight:44)
                    }
                }
            }
        case .paste:
            if fullAccess {
                HStack {
                    PasteButton(payloadType:String.self) { values in
                        guard let text = values.first else { return }
                        let fields = SmartPaste.fields(text)
                        page = fields.isEmpty ? .empty(.paste,"No address, date or reference found.") :
                            .results(.paste,fields.map { ToolResult(title:$0,detail:"",insertion:$0) })
                    }.labelStyle(.iconOnly).accessibilityLabel("Smart Paste")
                    Text("Extract dates, addresses and references").font(.footnote)
                    Spacer()
                }.frame(minHeight:44)
            } else {
                Text("Smart Paste needs Full Access.").font(.footnote).foregroundStyle(.secondary)
            }
        case .writing:
            row("Writing actions","textformat") { write(nil) }
        case .preview(let choice):
            row(choice.title(target:settings.translateTo ?? "English"),choice.icon,
                detail:choice.detail(from:settings.translateFrom)) { write(choice) }
        case .review:
            row("Quick Fix","textformat") { action("Quick Fix") }
        case .gifs:
            row("GIFs","photo") { action("GIFs") }
        case .snippet(let text):
            row(text,"text.badge.plus") { insert(text) }.privacySensitive()
        }
    }

    @ViewBuilder private var commands:some View {
        let matches = ToolSearch(query,target:settings.translateTo ?? "English",
                                 custom:settings.writingCommands ?? [],keys:settings.customKeys ?? [],
                                 snippets:settings.snippets,canReview:canReview,canGIF:canGIF)
        ForEach(matches.items,id:\.self) { item in command(item) }
        if !query.isEmpty && !matches.items.isEmpty {
            Button { showingLinks.toggle() } label: {
                HStack {
                    Image(systemName:"globe").frame(width:26)
                    Text(fullAccess ? "Links and lookups" : "Search links")
                    Spacer()
                    Image(systemName:showingLinks ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }.font(.subheadline).foregroundStyle(.secondary)
                    .frame(minHeight:44).contentShape(Rectangle())
            }
            .accessibilityValue(showingLinks ? "Expanded" : "Collapsed")
            if showingLinks { links }
        } else {
            links
        }
    }

    @ViewBuilder private var links:some View {
        ForEach(settings.quicklinks ?? [],id:\.self) { template in
            if !template.contains("{query}") || !query.isEmpty,
               let url = ToolLink.make(template,query:query) {
                row(url,"link") { insert(url) }
            }
        }
        if query.isEmpty {
            Text("Enter a place, a web search or an amount like 25 USD EUR. Choose a service to look it up.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            if fullAccess {
                let services:[ToolLookup] = CurrencyQuery(query) == nil ? [.maps,.weather,.wiki] : [.exchange]
                ForEach(services,id:\.self) { service in
                    row(service.label,service.icon) { page = .loading(service) }
                }
            }
            if let url = ToolLink.make("https://www.google.com/search?q={query}",query:query) {
                row("Insert web search link","link") { insert(url) }
            }
            if let url = ToolLink.make("https://maps.apple.com/?q={query}",query:query) {
                row("Insert Maps link","map") { insert(url) }
            }
            if !fullAccess { Text("Online lookups need Full Access.").font(.footnote) }
        }
    }
}
#endif

#if os(iOS)
private enum ToolLookup:String {
    case maps = "Apple Maps", weather = "Open-Meteo", exchange = "Frankfurter", wiki = "Wikipedia", paste = "Smart Paste"
    var label:String {
        switch self {
        case .maps: "Places · Apple Maps"
        case .weather: "Weather · Open-Meteo"
        case .exchange: "Exchange · Frankfurter"
        case .wiki: "Articles · Wikipedia"
        case .paste: rawValue
        }
    }
    var icon:String {
        switch self {
        case .maps: "mappin.and.ellipse"
        case .weather: "cloud.sun"
        case .exchange: "arrow.left.arrow.right"
        case .wiki: "book"
        case .paste: "clipboard"
        }
    }
    var isLink:Bool { self == .maps || self == .wiki }
    var emptyHint:String {
        self == .exchange ? "No rate for this pair. Try 25 USD EUR." : "No matches. Try a different search."
    }
    private struct Rate:Decodable { let rate:Decimal; let date:String }
    private struct City:Decodable { let name:String; let latitude,longitude:Double; let country:String? }
    private struct Places:Decodable { let results:[City]? }
    private struct Weather:Decodable {
        struct Current:Decodable { let temperature_2m:Double }
        let current:Current
    }
    private struct Articles:Decodable {
        struct Entry:Decodable { let title:String; let pageid:Int }
        struct Results:Decodable { let search:[Entry] }
        let query:Results
    }
    private static func get<T:Decodable>(_ path:String) async throws -> T {
        guard let url = URL(string:path) else { throw URLError(.badURL) }
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        request.setValue("DuckingKeyboard/1.0 (https://github.com/yajasmalhotra/ducking)",forHTTPHeaderField:"User-Agent")
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 128_000 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try JSONDecoder().decode(T.self,from:data)
    }
    func fetch(_ query:String) async throws -> [ToolResult] {
        guard !query.isEmpty, let q = query.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else { return [] }
        switch self {
        case .maps:
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            let response = try await MKLocalSearch(request:request).start()
            return response.mapItems.prefix(5).map { item in
                let point = item.location.coordinate
                let name = item.name ?? query
                let address = item.address?.fullAddress ?? ""
                let link = "https://maps.apple.com/?ll=\(point.latitude),\(point.longitude)&q="+(name.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? q)
                return ToolResult(title:name,detail:address == name ? "" : address,insertion:name+" "+link)
            }
        case .weather:
            let cities:Places = try await Self.get("https://geocoding-api.open-meteo.com/v1/search?name="+q+"&count=1")
            guard let city = cities.results?.first else { return [] }
            try Task.checkCancellation()
            let weather:Weather = try await Self.get("https://api.open-meteo.com/v1/forecast?latitude=\(city.latitude)&longitude=\(city.longitude)&current=temperature_2m")
            let place = [city.name,city.country].compactMap { $0 }.joined(separator:", ")
            let temperature = "\(weather.current.temperature_2m) °C"
            return [ToolResult(title:temperature,detail:place,insertion:"\(place) · \(temperature) (Open-Meteo)")]
        case .exchange:
            guard let pair = CurrencyQuery(query) else { return [] }
            let rates:[Rate] = try await Self.get("https://api.frankfurter.dev/v2/rates?base=\(pair.base)&quotes=\(pair.quote)")
            guard let rate = rates.first, rate.rate > 0 else { return [] }
            let converted = pair.converted(at:rate.rate)
            let original = pair.amount.formatted(.number.precision(.fractionLength(0...4)))+" "+pair.base
            return [ToolResult(title:converted,detail:"\(original) · \(rate.date)",
                               insertion:"\(original) ≈ \(converted) · \(rate.date)")]
        case .wiki:
            let articles:Articles = try await Self.get("https://en.wikipedia.org/w/api.php?action=query&format=json&list=search&srlimit=5&srprop=&srsearch="+q)
            return articles.query.search.map {
                ToolResult(title:$0.title,detail:"en.wikipedia.org",insertion:"\($0.title) https://en.wikipedia.org/?curid=\($0.pageid)")
            }
        case .paste: return []
        }
    }
}
#endif
