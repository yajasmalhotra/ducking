import SwiftUI

// Grouped forms need more contrast than the default footer color.
extension Color {
    static let duckingDetail = Color.primary.opacity(0.73)
}

struct Personalization: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings = Preferences.load()
    @State private var entry = ""
    @State private var calibrating = false
    @State private var failed = false

    @discardableResult private func update(_ edit:(inout Preferences)->Void) -> Bool {
        var next = settings
        edit(&next)
        do {
            try next.save()
            settings = next
            return true
        } catch { failed = true; return false }
    }
    private func binding<T>(_ path:WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get:{ settings[keyPath:path] },set:{ value in update { $0[keyPath:path] = value } })
    }
    private func add() {
        guard Preferences.clean(entry) != nil else { return }
        if update({ $0.add(entry) }) { entry = "" }
    }
    private var delayControls: some View {
        HStack(spacing:8) {
            Text("\(settings.deleteDelay) ms").monospacedDigit().foregroundStyle(Color.duckingDetail)
                .fixedSize()
            HStack(spacing:0) {
                delayButton(-25)
                Divider().frame(height:22)
                delayButton(25)
            }
            .background(.quaternary,in:Capsule())
        }
        .fixedSize()
    }
    private func delayButton(_ change:Int) -> some View {
        Button { update { $0.deleteDelay += change } } label: {
            Image(systemName:change < 0 ? "minus" : "plus")
                .font(.system(size:16,weight:.medium)).frame(width:48,height:44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!Preferences.delayRange.contains(settings.deleteDelay+change))
        .accessibilityLabel(change < 0 ? "Decrease delete delay" : "Increase delete delay")
        .accessibilityValue("\(settings.deleteDelay) milliseconds")
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Emoji suggestions",isOn:binding(\.emojiSuggestions))
                    Toggle("Character preview",isOn:binding(\.previews))
                    Toggle("Double-space period",isOn:binding(\.doubleSpace))
                    #if os(iOS)
                    Toggle("Haptic feedback",isOn:binding(\.haptics))
                    #endif
                } footer: {
                    #if os(iOS)
                    Text("Haptics depend on device and system settings. Try without Full Access first. Enabling it in Settings also permits network access.").foregroundStyle(Color.duckingDetail)
                    #endif
                }
                Section {
                    NavigationLink {
                        KeyboardColorSettings(colors:binding(\.colors))
                    } label: {
                        Label("Keyboard colors",systemImage:"paintpalette")
                    }
                    #if os(iOS)
                    NavigationLink {
                        GIFSettings(key:binding(\.giphyKey))
                    } label: {
                        Label("GIFs",systemImage:"photo.on.rectangle")
                    }
                    #endif
                    NavigationLink {
                        SnippetList(settings:settings,save:{ next in update { $0 = next } })
                    } label: {
                        Label("Saved snippets",systemImage:"text.badge.plus")
                    }
                    NavigationLink {
                        Form {
                            Section {
                                ForEach(SwipeInk.allCases,id:\.self) { ink in
                                    Button { update { $0.trailColor = ink } } label: {
                                        HStack(spacing:12) {
                                            Image(systemName:ink == .hidden ? "eye.slash" : "circle.fill")
                                                .foregroundStyle(ink == .hidden ? Color.secondary : ink.color)
                                                .frame(width:24)
                                            Text(ink.rawValue.capitalized).foregroundStyle(.primary)
                                            Spacer()
                                            if settings.trailColor == ink {
                                                Image(systemName:"checkmark").fontWeight(.semibold).foregroundStyle(Color.blue)
                                            }
                                        }.contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(settings.trailColor == ink ? .isSelected : [])
                                }
                            }
                            Section {
                                if settings.trailColor != .hidden {
                                    Stepper("Width · \(settings.trailWidth) pt",value:binding(\.trailWidth),in:2...10)
                                    Path { path in
                                        path.move(to:CGPoint(x:12,y:42))
                                        path.addCurve(to:CGPoint(x:226,y:15),control1:CGPoint(x:70,y:-42),control2:CGPoint(x:130,y:105))
                                    }
                                    .stroke(settings.trailColor.color.opacity(0.78),style:StrokeStyle(lineWidth:CGFloat(settings.trailWidth),lineCap:.round))
                                    .frame(width:238,height:58).frame(maxWidth:.infinity)
                                    .accessibilityHidden(true)
                                }
                            } footer: {
                                Text("Hiding the line keeps swipe typing on. Reopen the keyboard to apply changes.").foregroundStyle(Color.duckingDetail)
                            }
                        }.navigationTitle("Swipe trail")
                    } label: {
                        LabeledContent("Swipe trail",value:settings.trailColor.rawValue.capitalized)
                    }
                    NavigationLink("Tap areas") {
                        TapAreaSettings(areas:binding(\.tapAreas))
                    }
                    Picker("Swipe sensitivity",selection:binding(\.swipeSensitivity)) {
                        ForEach(SwipeSensitivity.allCases,id:\.self) { mode in
                            Text(mode.rawValue.capitalized).tag(mode)
                        }
                    }
                    .frame(minHeight:44)
                    .contentShape(Rectangle())
                    ViewThatFits(in:.horizontal) {
                        HStack {
                            Text("Delete delay").fixedSize()
                            Spacer()
                            delayControls
                        }
                        VStack(alignment:.leading) {
                            Text("Delete delay")
                            delayControls
                        }
                    }
                } header: {
                    Text("Gestures").foregroundStyle(Color.duckingDetail)
                } footer: {
                    Text("Choose Low if taps turn into swipes. Delete removes one character immediately. The delay sets when it starts repeating. Keep holding to erase one word at a time, then two. Reopen the keyboard to use changes.").foregroundStyle(Color.duckingDetail)
                }
                Section {
                    Toggle("Limit swipes to common words",isOn:binding(\.preferCommon))
                    Toggle("Learn from normal typing",isOn:binding(\.learnFromTyping))
                    Toggle("Learn from swipe corrections",isOn:binding(\.learnSwipes))
                } header: {
                    Text("Swipe predictions").foregroundStyle(Color.duckingDetail)
                } footer: {
                    Text("The limit favors everyday words, slang and your dictionary. Repeated typing helps Ducking predict swipes and suggest familiar phrases after Space. Correct a swipe by picking a word or phrase, or by retyping. With both learning options on, tap a quoted new name to swipe it again in this draft. Hold 123 to reset either history.").foregroundStyle(Color.duckingDetail)
                }
                Section {
                    Button { calibrating = true } label: {
                        Label(settings.calibration == nil ? "Calibrate touch" : "Recalibrate touch",systemImage:"hand.tap")
                    }
                    if settings.calibration != nil {
                        Button("Clear calibration",role:.destructive) { update { $0.calibrate(nil) } }
                    }
                } footer: {
                    Text("Type \(Calibration.text.count) letters to tune the keyboard to your thumbs. Applying or clearing a calibration replaces the current touch profile.").foregroundStyle(Color.duckingDetail)
                }
                Section {
                    HStack {
                        TextField("Name, slang or acronym",text:$entry)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .onSubmit(add)
                        Button("Add",action:add).disabled(Preferences.clean(entry) == nil)
                    }
                    if !entry.isEmpty && Preferences.clean(entry) == nil {
                        Text("Start with a letter. Use up to 40 letters, numbers or apostrophes.")
                            .font(.caption).foregroundStyle(Color.duckingDetail)
                    }
                    ForEach(settings.words,id:\.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button(role:.destructive) {
                                update { $0.words.removeAll { $0 == word } }
                            } label: { Image(systemName:"minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("Remove "+word)
                        }
                    }
                } header: {
                    Text("Personal dictionary · \(settings.words.count)").foregroundStyle(Color.duckingDetail)
                } footer: {
                    Text("Ducking preserves the words you type. Pick a suggestion to use your saved capitalization. To change capitalization, add the word again. Changes apply when you reopen the keyboard.").foregroundStyle(Color.duckingDetail)
                }
                Section("Sentence review") {
                    Text(SentenceReview.available
                         ? "Choose Review in Keyboard Tools to check the last sentence with Apple’s on-device model. Ducking includes close alternatives from recent swipes. Tap the checkmark to apply the edit."
                         : "Review in Keyboard Tools can check questions and reconsider recent swipes locally. Apple’s language model is unavailable here.")
                }
            }
            .navigationTitle("Personalize")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button { dismiss() } label: { Text("Done").frame(minWidth:44,minHeight:44) } } }
            .sheet(isPresented:$calibrating) {
                CalibrationView(settings:settings) { profile in
                    calibrating = false
                    update { $0.calibrate(profile) }
                }
            }
            .alert("Couldn’t save settings",isPresented:$failed) {
                Button("OK",role:.cancel) {}
            } message: { Text("Check that Ducking and the keyboard share the same App Group.") }
        }
        #if os(macOS)
        .frame(width:450,height:600)
        #endif
    }
}

#if os(iOS)
private struct GIFSettings:View {
    @Binding var key:String?
    @State private var entry = ""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        Form {
            Section {
                SecureField(key == nil ? "GIPHY API key" : "Replace GIPHY API key",text:$entry)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save key") {
                    key = entry.trimmingCharacters(in:.whitespacesAndNewlines)
                    entry = ""
                    dismiss()
                }.disabled(entry.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if key != nil {
                    Button("Remove key",role:.destructive) { key = nil; entry = "" }
                }
            } footer: {
                Text("Use a GIPHY API key for iOS. Ducking stores it on this device and shares it with the keyboard.")
            }
            Section {
                Link("GIPHY developer dashboard",destination:URL(string:"https://developers.giphy.com/dashboard/")!)
            } footer: {
                Text("Turn on Allow Full Access for Ducking, then reopen the keyboard and tap Tools → GIF. Opening GIFs loads trending results. GIPHY receives submitted GIF searches and requests for results. Your message stays in the app where you’re typing.")
            }
        }.navigationTitle("GIFs")
    }
}
#endif

private struct KeyboardColorSettings: View {
    @Binding var saved: KeyboardColors
    @State private var colors: KeyboardColors
    @Environment(\.scenePhase) private var scene
    @Environment(\.colorScheme) private var scheme

    init(colors: Binding<KeyboardColors>) {
        _saved = colors
        _colors = State(initialValue:colors.wrappedValue)
    }

    private func picker(_ title:String,_ path:WritableKeyPath<KeyboardColors,KeyboardColors.Tint?>,
                        fallback:Color) -> some View {
        ColorPicker(title,selection:Binding(get:{
            colors[keyPath:path]?.color ?? fallback
        },set:{ color in
            let value = color.resolve(in:EnvironmentValues())
            func byte(_ value:Float) -> UInt8 { UInt8((min(1,max(0,value))*255).rounded()) }
            colors[keyPath:path] = .init(red:byte(value.red),green:byte(value.green),blue:byte(value.blue))
        }),supportsOpacity:false)
        .frame(minHeight:44)
    }

    private func save() {
        if saved != colors { saved = colors }
    }

    var body: some View {
        Form {
            Section {
                ForEach([ColorScheme.light,.dark],id:\.self) { mode in
                    ColorSample(colors:colors)
                        .environment(\.colorScheme,mode)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top:4,leading:0,bottom:4,trailing:0))
                        .listRowSeparator(.hidden)
                        .accessibilityHidden(true)
                }
            }
            Section {
                picker("Best suggestion",\.suggestion,fallback:.blue)
                picker("Key tint",\.keys,fallback:scheme == .dark ? Color(white:0.31) : .white)
                picker("Action keys",\.action,fallback:.blue)
            } footer: {
                Text("Key tints adapt to light and dark mode. Reopen the keyboard to see your changes.")
                    .foregroundStyle(Color.duckingDetail)
            }
            Button("Restore default colors") { colors = KeyboardColors() }
                .disabled(colors == KeyboardColors())
        }
        .navigationTitle("Keyboard colors")
        .task(id:colors) {
            do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            save()
        }
        .onChange(of:scene) { _,phase in if phase != .active { save() } }
        .onDisappear { save() }
    }
}

private struct ColorSample: View {
    let colors:KeyboardColors
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        VStack(spacing:3) {
            HStack(spacing:0) {
                Text("Hello").fontWeight(.medium).padding(.leading,8)
                    .frame(maxWidth:.infinity,minHeight:44)
                    .background { SuggestionHighlight(colors:colors,leadingEdge:true) }
                Divider().frame(height:24)
                Text("Hey").frame(maxWidth:.infinity)
                Divider().frame(height:24)
                Text("Hi").frame(maxWidth:.infinity)
                Image(systemName:"square.grid.2x2.fill").frame(width:44)
            }
            .font(.system(size:18))
            HStack(spacing:6) {
                ForEach(["A","S","D","F"],id:\.self) { letter in
                    Text(letter).font(.system(size:21)).frame(maxWidth:.infinity,minHeight:41)
                        .background(colors.keyTint(dark:dark,contrast:contrast == .increased),
                                    in:RoundedRectangle(cornerRadius:7.5))
                }
                Text("Send").font(.system(size:17)).frame(minWidth:72,minHeight:41)
                    .foregroundStyle(colors.actionText)
                    .background(colors.actionFill,in:RoundedRectangle(cornerRadius:7.5))
            }.padding(.horizontal,9).padding(.bottom,9)
        }
        .foregroundStyle(dark ? Color.white : .black)
        .background(Color(white:dark ? 0.14 : 0.87),in:RoundedRectangle(cornerRadius:23))
    }
}

private struct TapAreaSettings: View {
    @Binding var areas: TapAreas

    var body: some View {
        Form {
            Section {
                AreaSlider(title:"Side margins",value:$areas.edgeReach) { "\($0)% active" }
            } footer: {
                Text("At 100%, taps all the way to the screen edges type Q, P, A or L. Lower this to ignore part of each margin, starting at the screen edge.").foregroundStyle(Color.duckingDetail)
            }
            Section {
                AreaSlider(title:"Between letters",value:$areas.leftShare) { "\($0)% left · \(100-$0)% right" }
                AreaSlider(title:"Between rows",value:$areas.upperShare) { "\($0)% upper · \(100-$0)% lower" }
            } footer: {
                Text("Every tap in a gap counts. At 50%, the boundary is halfway between the two keys.").foregroundStyle(Color.duckingDetail)
            }
            Section {
                AreaSlider(title:"Beside Shift and Delete",value:$areas.letterShare) { "\($0)% to Z and M" }
            } footer: {
                Text("Raise this if you hit Shift or Delete when aiming for Z or M. The visible keys stay the same size.").foregroundStyle(Color.duckingDetail)
            }
            Section {
                Button("Reset tap areas") { areas = TapAreas() }.disabled(areas == TapAreas())
            } footer: {
                Text("Switch away from Ducking and back to apply changes.").foregroundStyle(Color.duckingDetail)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Tap areas")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct AreaSlider: View {
    let title: String
    @Binding var value: Int
    let summary: (Int) -> String
    @State private var draft: Int?

    var body: some View {
        let amount = draft ?? value
        VStack(alignment:.leading,spacing:5) {
            ViewThatFits(in:.horizontal) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(summary(amount)).foregroundStyle(Color.duckingDetail).monospacedDigit()
                }.fixedSize(horizontal:true,vertical:false)
                VStack(alignment:.leading) {
                    Text(title)
                    Text(summary(amount)).foregroundStyle(Color.duckingDetail).monospacedDigit()
                }
            }
            Slider(value:Binding(get:{ Double(draft ?? value) },set:{ draft = Int($0.rounded()) }),
                   in:0...100,step:1) { editing in
                if !editing, let draft {
                    value = draft
                    self.draft = nil
                }
            }
            .labelsHidden()
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(title)
        .accessibilityValue(summary(amount))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(100,value+1)
            case .decrement: value = max(0,value-1)
            @unknown default: break
            }
        }
    }
}

extension Calibration {
    var prompt: Text {
        var text = AttributedString()
        var index = 0
        for letter in Calibration.prompts.joined(separator:" ") {
            var part = AttributedString(String(letter))
            if letter != " " {
                if index < count { part.foregroundColor = .primary.opacity(0.6) }
                if index == count {
                    part.foregroundColor = .blue
                    part.underlineStyle = .single
                }
                index += 1
            }
            text.append(part)
        }
        return Text(text)
    }
}

private struct CalibrationView: View {
    let settings: Preferences
    let apply: (TouchProfile)->Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var keyboard = Typing(url:nil,defaults:nil)
    @State private var session = Calibration()
    @State private var retry = false

    var body: some View {
        NavigationStack {
            VStack(spacing:12) {
                ScrollView {
                    VStack(spacing:16) {
                        ProgressView(value:Double(session.count),total:Double(Calibration.text.count))
                        session.prompt.font(.system(.title2,design:.rounded,weight:.medium)).multilineTextAlignment(.center)
                        if session.finished {
                            Label("Calibration complete",systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                            Text("Save these touch offsets and keep adapting as you type.")
                            Button("Apply calibration") { apply(session.profile) }.buttonStyle(.glassProminent)
                            Button("Start over") { session = Calibration() }
                        } else {
                            Text(retry ? "Try the highlighted key again." : "Tap the highlighted letters at your usual pace. Skip spaces.")
                                .foregroundStyle(Color.duckingDetail).multilineTextAlignment(.center)
                            Text("\(session.count) of \(Calibration.text.count)").font(.caption.monospacedDigit())
                        }
                    }.padding()
                }
                if !session.finished {
                    Board(typing:keyboard,target:session.target,calibrationTap:{ point,time in
                        let before = session.count
                        session.accept(point,now:time)
                        retry = before == session.count
                    }).frame(height:251)
                }
            }
            .navigationTitle("Calibrate touch")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                keyboard.capitalize = false
                keyboard.apply(settings)
            }
        }
        #if os(macOS)
        .frame(width:418,height:552)
        #endif
    }
}


private struct SnippetList: View {
    @State var settings: Preferences
    let save: (Preferences)->Bool
    @State private var draft = ""
    @State private var editing: String?
    @State private var failed = false
    private var pending: Preferences? {
        var next = settings
        return next.saveSnippet(draft,replacing:editing) ? next : nil
    }
    private func write(_ next:Preferences) {
        guard save(next) else { failed = true; return }
        settings = next
        editing = nil
        draft = ""
    }
    var body: some View {
        List {
            Section {
                TextField("Text to insert",text:$draft,axis:.vertical)
                    .lineLimit(2...6).autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                Button(editing == nil ? "Save snippet" : "Save changes") {
                    if let pending { write(pending) }
                }.disabled(pending == nil)
                if editing != nil {
                    Button("Cancel edit") { editing = nil; draft = "" }
                }
            } footer: {
                Text("Save up to 16 short texts on this device. Reopen the keyboard and tap the snippets icon to insert one. Keep passwords and codes in your password manager.").foregroundStyle(Color.duckingDetail)
                if draft.utf8.count > 1024 { Text("Shorten this snippet to 1,024 bytes.").foregroundStyle(.red) }
            }
            if !settings.snippets.isEmpty {
                Section("Saved snippets") {
                    ForEach(settings.snippets,id:\.self) { text in
                        HStack {
                            Button { editing = text; draft = text } label: {
                                Text(verbatim:text).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading)
                            }.buttonStyle(.borderless)
                            Button(role:.destructive) {
                                var next = settings
                                next.removeSnippet(text)
                                write(next)
                            } label: { Image(systemName:"trash").frame(width:44,height:44) }
                            .buttonStyle(.borderless).accessibilityLabel("Remove snippet")
                        }
                    }
                }
            }
        }
        .navigationTitle("Saved snippets")
        .alert("Couldn’t save snippets",isPresented:$failed) { Button("OK",role:.cancel) {} }
    }
}
