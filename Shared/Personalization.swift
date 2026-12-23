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
                    Text("The limit keeps everyday words, texting slang and your dictionary. Turn it off for the full vocabulary. Ducking can also learn from words and phrases you type repeatedly, alternatives you pick and swipes you delete and retype. Hold 123 to reset either learning history.").foregroundStyle(Color.duckingDetail)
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
                         ? "Tap the wand to check your last sentence on this device. Review the suggestion and tap the checkmark to apply it."
                         : "On-device sentence review is unavailable here. Regular autocorrect and swipe still work.")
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
