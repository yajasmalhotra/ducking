import SwiftUI

@main struct DuckingApp: App {
    @StateObject private var speech = Dictation()
    @Environment(\.scenePhase) private var scene
    @State private var showingSettings = false
    @State private var shared = false
    @State private var draft = ""
    @FocusState private var practicing: Bool
    @AppStorage("ducking.setup") private var setup: SetupStep =
        Preferences.load().calibrationID == nil ? .welcome : .done
    var body: some Scene {
        WindowGroup {
            Group {
                if setup == .done {
                    home
                } else {
                    Welcome(step:$setup)
                }
            }
            .onChange(of:setup) { _, stage in
                if stage == .done { practicing = true }
            }
        }
    }

    private var home: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Try swiping hello world",text:$draft,axis:.vertical)
                        .lineLimit(3...6)
                        .focused($practicing)
                        .accessibilityIdentifier("ducking.practice")
                } header: {
                    Text("Practice")
                }
                Section {
                    Button { showingSettings = true } label: {
                        Label("Personalize keyboard",systemImage:"slider.horizontal.3")
                    }
                    NavigationLink { voiceDraft } label: {
                        Label("Voice draft",systemImage:"waveform")
                    }
                }
                Section {
                    Button { setup = .instructions } label: {
                        Label("Keyboard setup",systemImage:"keyboard")
                    }
                    NavigationLink { help } label: {
                        Label("Help & privacy",systemImage:"questionmark.circle")
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Ducking")
            .toolbar {
                if !draft.isEmpty {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { draft = "" } label: {
                            Label("Clear sample",systemImage:"eraser")
                        }
                    }
                }
                if practicing {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { practicing = false } label: {
                            Label("Dismiss keyboard",systemImage:"keyboard.chevron.compact.down")
                        }
                    }
                }
            }
        }
        .sheet(isPresented:$showingSettings) { Personalization() }
        .onChange(of:scene,initial:true) { _, phase in
            if phase == .background { speech.cancel() }
            if phase == .active {
                #if targetEnvironment(simulator)
                // The dedicated simulator already completed setup. Let its
                // launcher reopen Practice without changing device onboarding.
                if ProcessInfo.processInfo.arguments.contains("--ducking-practice") {
                    practicing = true
                }
                #endif
                shared = Transfer.read() != nil
                if !shared { Transfer.clear() }
            }
        }
        .task(id:shared) {
            while shared && !Task.isCancelled {
                try? await Task.sleep(for:.seconds(1))
                if !Task.isCancelled && Transfer.read() == nil {
                    shared = false
                    Transfer.clear()
                    speech.message = ""
                }
            }
        }
    }
    private var voiceDraft: some View {
        List {
            Section {
                TextField("Speak or type a message",text:$speech.text,axis:.vertical)
                    .lineLimit(3...8).disabled(speech.phase != .idle)
                HStack {
                    SpeechButton(speech:speech)
                    Spacer()
                    Button("Clear") {
                        speech.text = ""
                        speech.message = ""
                        shared = false
                        Transfer.clear()
                    }.buttonStyle(.glass).disabled(speech.phase != .idle)
                }
                if !speech.message.isEmpty { Text(speech.message).font(.callout) }
                Button {
                    do {
                        try Transfer(id:UUID(),text:speech.text,created:Date()).save()
                        shared = true
                        speech.message = "Switch to Ducking in your destination app and tap Insert dictation."
                    } catch {
                        speech.message = "Sharing is unavailable. Check the App Group or copy your text manually."
                    }
                } label: {
                    Label("Send to keyboard",systemImage:"keyboard")
                }.disabled(speech.phase != .idle || speech.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if shared {
                    Button("Withdraw dictation") {
                        Transfer.clear()
                        shared = false
                        speech.message = ""
                    }
                }
            } footer: {
                Text("Use this editor if you want to review a draft before sending it. Speech in this editor stays on this device. Sent text is available to the keyboard for two minutes. Clear removes it immediately.").foregroundStyle(Color.duckingDetail)
            }
            Section("Dictate in any supported field") {
                Label("Tap the iPhone microphone below the keys to dictate where you’re typing.",systemImage:"mic.fill")
                Text("If the microphone is missing, check Settings → General → Keyboard → Enable Dictation. iOS controls availability.")
            }
        }
        .navigationTitle("Voice draft")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { speech.cancel() }
    }

    private var help: some View {
        List {
            Section("Editing") {
                Label("Hold Space and slide to move the cursor.",systemImage:"cursorarrow.motionlines")
                Label("Hold Delete to erase faster, or slide left on Delete to erase words.",systemImage:"delete.left")
                Label("Tap Undo to restore an edit.",systemImage:"arrow.uturn.backward")
            }
            Section("Keyboard tools") {
                Text("Tap the four squares to the right of suggestions for Review, Paste, snippets and cursor controls. Use the pin to choose a shortcut.")
            }
            Section("Privacy") {
                Text("The keyboard keeps tap statistics, up to 128 correction preferences and 64 swipe examples on this device. It also keeps up to 1,024 frequency counts for words and short phrases you tap. It uses keyed fingerprints for these counts, corrected and rejected words, up to two preceding words entered with Ducking, and approximate swipe shapes. It doesn’t save raw swipe paths or a text history of edits. Saved words and calibration stay on this device. Full Access is optional and permits network access. The GIF picker sends searches and media requests to GIPHY. Ask sends questions you submit to your chosen AI provider. Neither automatically sends the message you’re typing. Ducking never records audio in the keyboard or monitors the clipboard. Apple handles system dictation.")
                Text("Ducking uses the vocabulary iOS makes available while the keyboard is open. In Personalize → Import from Apple, you can turn this off or choose names and text replacements to keep on this device. Only the entries you approve are copied. Removing them leaves the originals on your Apple devices.")
                Text("With Full Access, tap Paste on the keyboard to insert text. Otherwise, use the app’s Paste menu. Ducking keeps only snippets you save in Personalize keyboard.")
                Text("Choose Apple Passwords or another provider in Settings → General → AutoFill & Passwords. iOS uses its own keyboard in secure fields. If AutoFill isn’t visible, hold the globe or Switch for AutoFill and choose Apple’s keyboard.")
                Text("iOS can suggest verification codes from Messages and Apple Mail. For Gmail, add your Google account in Settings → Apps → Mail → Mail Accounts → Add Account and enable Mail. Ducking has no direct inbox access. If you connect an AI agent, its own permissions apply.")
            }
            Section("Vocabulary") {
                Text("Includes English, texting slang and technical terms. Uppercase acronyms and mixed-case words keep their spelling.")
                Link("FrequencyWords by Hermit Dave • English 2018",destination:URL(string:"https://github.com/hermitdave/FrequencyWords")!)
                Link("Filtered and sorted list • CC BY-SA 4.0",destination:URL(string:"https://creativecommons.org/licenses/by-sa/4.0/")!)
                Link("Tatoeba English sentences • CC0",destination:URL(string:"https://tatoeba.org/en/downloads")!)
                Link("Google Books word list • filtered from david47k",destination:URL(string:"https://github.com/david47k/top-english-wordlists")!)
                Link("Word list license • CC BY 3.0",destination:URL(string:"https://creativecommons.org/licenses/by/3.0/")!)
                Link("FUTO swipe training data • MIT",destination:URL(string:"https://huggingface.co/datasets/futo-org/swipe.futo.org")!)
            }
        }
        .navigationTitle("Help & privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

}

private enum SetupStep: String {
    case welcome, calibrated, instructions, done
}

private struct Welcome: View {
    @Binding var step: SetupStep
    @StateObject private var keyboard = Typing(url:nil,defaults:nil)
    @State private var session = Calibration()
    @State private var retry = false
    @State private var saveFailed = false
    @Environment(\.openURL) private var openURL
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func save() {
        var settings = Preferences.load()
        settings.calibrate(session.profile)
        do {
            try settings.save()
            step = .calibrated
        } catch { saveFailed = true }
    }

    private func mark(_ size: CGFloat) -> some View {
        Image("WelcomeMark").resizable().frame(width:size,height:size)
            .clipShape(RoundedRectangle(cornerRadius:size*0.225,style:.continuous))
            .accessibilityHidden(true)
    }

    var body: some View {
        Group {
            if step == .welcome {
                exercise
            } else {
                instructions
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration:0.24),value:step)
        .alert("Couldn’t save calibration",isPresented:$saveFailed) {
            Button("Try again",action:save)
            Button("Continue without saving",role:.cancel) { step = .instructions }
        } message: {
            Text("Your existing settings are unchanged. You can calibrate again in Personalize keyboard.")
        }
    }

    private var exercise: some View {
        GeometryReader { bounds in
            let compact = bounds.size.height < 720
            let sideways = verticalSize == .compact
            VStack(spacing:0) {
                HStack {
                    if compact { mark(40) }
                    Spacer()
                    Button { step = .instructions } label: {
                        Text("Skip calibration").frame(minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("ducking.skipCalibration")
                }.padding(.horizontal,22)
                ScrollView {
                    VStack(spacing:compact ? 12 : 22) {
                        if !compact { mark(84) }
                        Text("Welcome to Ducking")
                            .font(compact ? .title.bold() : .largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("Tap the highlighted letters at your usual pace. Skip spaces. Ducking learns where your thumbs land.")
                            .font(.body).foregroundStyle(Color.duckingDetail)
                            .frame(maxWidth:350)
                        session.prompt
                            .font(.system(.title2,design:.rounded,weight:.semibold))
                            .padding(.top,compact ? 6 : 20)
                            .accessibilityLabel("Next letter, " + String(session.target ?? " "))
                        ProgressView(value:Double(session.count),total:Double(Calibration.text.count))
                            .frame(maxWidth:286)
                            .accessibilityHidden(true)
                        Text(retry ? "Try the highlighted key again" : "\(session.count) of \(Calibration.text.count) letters")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Color.duckingDetail)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal,26).padding(.vertical,compact ? 10 : 26)
                    .frame(maxWidth:.infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                Board(typing:keyboard,target:session.target,calibrationTap:{ point,time in
                    let before = session.count
                    session.accept(point,now:time)
                    retry = before == session.count
                    if session.finished { save() }
                })
                .frame(height:sideways ? 210 : 264)
            }
        }
        .onAppear {
            keyboard.capitalize = false
            keyboard.apply(.load())
        }
    }

    private var instructions: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                if step == .calibrated {
                    Label("Calibration saved",systemImage:"checkmark.circle.fill")
                        .foregroundStyle(.green).font(.headline)
                } else {
                    mark(64)
                }
                Text("Add Ducking to your keyboards")
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                instruction(1,"Open Settings and go to General → Keyboard → Keyboards.")
                instruction(2,"Tap Add New Keyboard, then choose Ducking.")
                instruction(3,"Come back to Practice. Hold the globe key and choose Ducking.")
                Text("Calibration stays on this device. You can use Ducking without Full Access.")
                    .foregroundStyle(Color.duckingDetail).font(.subheadline)
            }
            .frame(maxWidth:440,alignment:.leading)
            .padding(.horizontal,28).padding(.vertical,32)
            .frame(maxWidth:.infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:8) {
                Button {
                    if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings").frame(maxWidth:.infinity)
                }.buttonStyle(.glassProminent).controlSize(.large)
                Button { step = .done } label: {
                    Text("Open Practice").frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("ducking.openPractice")
            }
            .frame(maxWidth:440).padding(.horizontal,24).padding(.vertical,10)
            .background(.regularMaterial)
        }
    }

    private func instruction(_ number:Int, _ text:LocalizedStringKey) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:14) {
            Image(systemName:"\(number).circle.fill").font(.title2).foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(text).font(.body)
        }
    }
}
