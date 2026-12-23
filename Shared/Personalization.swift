import SwiftUI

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
    private func binding(_ path:WritableKeyPath<Preferences,Bool>) -> Binding<Bool> {
        Binding(get:{ settings[keyPath:path] },set:{ value in update { $0[keyPath:path] = value } })
    }
    private func add() {
        guard Preferences.clean(entry) != nil else { return }
        if update({ $0.add(entry) }) { entry = "" }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Character preview",isOn:binding(\.previews))
                    Toggle("Double-space period",isOn:binding(\.doubleSpace))
                    #if os(iOS)
                    Toggle("Haptic feedback",isOn:binding(\.haptics))
                    #endif
                } footer: {
                    #if os(iOS)
                    Text("Haptics depend on device and system settings. Try without Full Access first. Enabling it in Settings also permits network access.")
                    #endif
                }
                Section {
                    Button { calibrating = true } label: {
                        Label(settings.calibration == nil ? "Calibrate touch" : "Recalibrate touch",systemImage:"hand.tap")
                    }
                    if settings.calibration != nil {
                        Button("Clear calibration",role:.destructive) { update { $0.calibrate(nil) } }
                    }
                } footer: {
                    Text("Type \(Calibration.text.count) letters to tune the keyboard to your thumbs. Applying or clearing a calibration replaces the current touch profile.")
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
                            .font(.caption).foregroundStyle(.secondary)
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
                    Text("Personal dictionary · \(settings.words.count)")
                } footer: {
                    Text("Ducking preserves the words you type. Pick a suggestion to use your saved capitalization. To change capitalization, add the word again. Changes apply when you reopen the keyboard.")
                }
                Section("Sentence review") {
                    Text(SentenceReview.available
                         ? "Tap the wand to check your last sentence on this device. Review the suggestion and tap the checkmark to apply it."
                         : "On-device sentence review is unavailable here. Regular autocorrect and swipe still work.")
                }
            }
            .navigationTitle("Personalize")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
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

private struct CalibrationView: View {
    let settings: Preferences
    let apply: (TouchProfile)->Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var keyboard = Typing(url:nil,defaults:nil)
    @State private var session = Calibration()
    @State private var retry = false

    private var prompt: Text {
        var text = AttributedString()
        var index = 0
        for letter in Calibration.prompts.joined(separator:" ") {
            var part = AttributedString(String(letter))
            if letter != " " {
                if index < session.count { part.foregroundColor = .secondary }
                if index == session.count {
                    part.foregroundColor = .blue
                    part.underlineStyle = .single
                }
                index += 1
            }
            text.append(part)
        }
        return Text(text)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:12) {
                ScrollView {
                    VStack(spacing:16) {
                        ProgressView(value:Double(session.count),total:Double(Calibration.text.count))
                        prompt.font(.system(.title2,design:.rounded,weight:.medium)).multilineTextAlignment(.center)
                        if session.finished {
                            Label("Calibration complete",systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                            Text("Save these touch offsets and keep adapting as you type.")
                            Button("Apply calibration") { apply(session.profile) }.buttonStyle(.glassProminent)
                            Button("Start over") { session = Calibration() }
                        } else {
                            Text(retry ? "Try the highlighted key again." : "Tap the highlighted letters at your usual pace. Skip spaces.")
                                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Text("\(session.count) of \(Calibration.text.count)").font(.caption.monospacedDigit())
                        }
                    }.padding()
                }
                if !session.finished {
                    Board(typing:keyboard,target:session.target,calibrationTap:{ point,time in
                        let before = session.count
                        session.accept(point,now:time)
                        retry = before == session.count
                    }).frame(height:266)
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
