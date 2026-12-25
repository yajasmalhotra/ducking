import SwiftUI
import AppIntents
import AuthenticationServices

// A foreground shortcut is a navigation request for this launch only.
@MainActor @Observable private final class AutoFillRoute {
    static let shared = AutoFillRoute()
    var presented = false
}

@main struct DuckingApp: App {
    @StateObject private var speech = Dictation()
    @Environment(\.scenePhase) private var scene
    @State private var showingSettings = false
    @State private var autoFill = AutoFillRoute.shared
    @State private var shared = false
    @State private var draft = ""
    private enum PracticeTip { case swipe, type, success }
    @State private var practiceTip: PracticeTip?
    @State private var keyboardShown = false
    @FocusState private var practicing: Bool
    @AppStorage("ducking.setup") private var setup: SetupStep =
        Preferences.load().calibrationID == nil ? .welcome : .done
    #if targetEnvironment(simulator)
    init() {
        // Seed the persisted value once. An NSArgumentDomain override
        // would pin the app to Welcome even after completing setup.
        if ProcessInfo.processInfo.arguments.contains("--ducking-first-launch") {
            UserDefaults.standard.set(SetupStep.welcome.rawValue,forKey:"ducking.setup")
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                if setup == .done {
                    home
                } else {
                    Welcome(step:$setup)
                }
            }
            .sheet(isPresented:$autoFill.presented) {
                NavigationStack {
                    AutoFillGuide()
                        .toolbar {
                            ToolbarItem(placement:.confirmationAction) {
                                Button("Done") { autoFill.presented = false }
                            }
                        }
                }
            }
            .onChange(of:setup) { _, stage in
                if stage == .done {
                    keyboardShown = false
                    practiceTip = draft.isEmpty ? (Preferences.load().swipeSensitivity == .off ? .type : .swipe) : nil
                    practicing = true
                }
            }
        }
    }

    private var home: some View {
        NavigationStack {
            List {
                Section {
                    TextField(practiceTip == .type ? "Type hello" : practiceTip == .swipe ? "Swipe hello" : "Try swiping hello world",text:$draft,axis:.vertical)
                        .lineLimit(3...6)
                        .focused($practicing)
                        .accessibilityIdentifier("ducking.practice")
                } header: {
                    Text("Practice")
                } footer: {
                    if let practiceTip {
                        Group {
                            switch practiceTip {
                            case .swipe where !keyboardShown, .type where !keyboardShown:
                                Label("Select Ducking to practice.",systemImage:"globe")
                            case .swipe:
                                Label("Swipe H → E → L → O. If needed, hold the globe to choose Ducking.",systemImage:"hand.draw")
                            case .type:
                                Label("Type hello. If needed, hold the globe to choose Ducking.",systemImage:"keyboard")
                            case .success:
                                Label("Hello! Try another word.",systemImage:"checkmark.circle.fill")
                            }
                        }
                        .foregroundStyle(Color.duckingDetail)
                        .accessibilityElement(children:.combine)
                        .accessibilityIdentifier(practiceTip == .success ? "ducking.hello" :
                                                    keyboardShown ? "ducking.practiceTip" : "ducking.waiting")
                        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidShowNotification)) { note in
                            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                            if (frame?.height ?? 0) > 140 { keyboardShown = true }
                        }
                        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidHideNotification)) { _ in
                            keyboardShown = false
                        }
                    }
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
                    Button { autoFill.presented = true } label: {
                        Label("AutoFill & codes",systemImage:"key")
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
        .onChange(of:draft) { _,text in
            guard practiceTip != nil else { return }
            let word = text.prefix(16).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            if word == "hello" {
                practiceTip = .success
            } else if practiceTip == .success || !"hello".hasPrefix(word) {
                practiceTip = nil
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

// Draw a single stroke on entry, then stay still until replayed. The path
// visits L once, the same gesture used to produce the double letter.
private struct SwipeLesson: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var replay = 0
    private static let letters = "helo"
    private let stroke = Layout.path(SwipeLesson.letters)

    var body: some View {
        VStack(spacing:10) {
            GeometryReader { bounds in
                let pitch = bounds.size.width / 10
                let height = bounds.size.height / 3
                let trace = Path { path in
                    path.addLines(stroke.map { CGPoint(x:$0.x*pitch,y:$0.y*height) })
                }
                ZStack {
                    ForEach(Layout.rows.flatMap { Array($0) },id:\.self) { letter in
                        if let key = Layout.centers[letter] {
                            RoundedRectangle(cornerRadius:6)
                                .fill(Color.primary.opacity(0.055))
                                .frame(width:pitch-3,height:height-4)
                                .overlay {
                                    Text(String(letter).uppercased())
                                        .font(.system(size:14))
                                        .foregroundStyle(.secondary)
                                }
                                .position(x:key.x*pitch,y:key.y*height)
                        }
                    }
                    trace.trim(from:0,to:reduceMotion ? 1 : progress)
                        .stroke(Color.accentColor.opacity(0.75),style:StrokeStyle(lineWidth:4,lineCap:.round,lineJoin:.round))
                    ForEach(Array(Self.letters),id:\.self) { letter in
                        if let key = Layout.centers[letter] {
                            Text(String(letter).uppercased())
                                .font(.system(size:14,weight:.bold))
                                .foregroundStyle(.white)
                                .frame(width:24,height:24)
                                .background(.tint,in:Circle())
                                .position(x:key.x*pitch,y:key.y*height)
                        }
                    }
                }
                .accessibilityHidden(true)
            }.frame(height:102)
            if !reduceMotion {
                Button { replay += 1 } label: {
                    Label("Replay swipe",systemImage:"arrow.clockwise")
                        .font(.subheadline.weight(.medium)).frame(minHeight:44)
                }.accessibilityIdentifier("ducking.replay")
            }
        }
        .task(id:replay) {
            guard !reduceMotion else { return }
            progress = 0
            try? await Task.sleep(for:.milliseconds(320))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration:1.55)) { progress = 1 }
        }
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

    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var didOpenSettings = false
    @State private var returned = false
    @State private var swipeEnabled = true
    @State private var showMark = false
    @Namespace private var cursor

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

    var body:some View {
        Group {
            if step == .welcome {
                exercise.transition(reduceMotion ? .identity : .opacity)
            } else {
                instructions.transition(reduceMotion ? .identity : .move(edge:.trailing).combined(with:.opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration:0.32),value:step)
        .onAppear { swipeEnabled = Preferences.load().swipeSensitivity != .off }
        .sensoryFeedback(.success,trigger:step) { _,new in new == .calibrated }
        .onChange(of:scene) { _,phase in
            if phase == .active && didOpenSettings { returned = true }
        }
        .alert("Couldn’t save calibration",isPresented:$saveFailed) {
            Button("Try again",action:save)
            Button("Continue without saving",role:.cancel) { step = .instructions }
        } message: {
            Text("Your existing settings are unchanged. You can calibrate again in Personalize keyboard.")
        }
    }

    private var word:some View {
        let prompt = session.currentPrompt
        return HStack(spacing:2) {
            ForEach(Array(prompt.word.enumerated()),id:\.offset) { i,letter in
                Text(String(letter))
                    .foregroundStyle(i == prompt.offset ? Color.accentColor : i < prompt.offset ? Color.secondary : Color.primary)
                    .overlay(alignment:.bottom) {
                        if i == prompt.offset {
                            Capsule().fill(Color.accentColor).frame(height:3)
                                .matchedGeometryEffect(id:"letter",in:cursor)
                        }
                    }
            }
        }
        .font(.system(.largeTitle,design:.rounded,weight:.semibold))
        .lineLimit(1).minimumScaleFactor(0.55)
        .animation(reduceMotion ? nil : .snappy(duration:0.16),value:session.count)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("\(prompt.word), next letter \(String(session.target ?? " "))")
    }

    private var progress:some View {
        VStack(spacing:10) {
            ProgressView(value:Double(session.count),total:Double(Calibration.text.count))
                .animation(reduceMotion ? nil : .smooth(duration:0.16),value:session.count)
                .accessibilityHidden(true)
            Text(retry ? "Try \(String(session.target ?? " ").uppercased()) again" : "\(session.count) of \(Calibration.text.count) letters")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(retry ? Color.primary : Color.duckingDetail)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown:false))
                .animation(reduceMotion ? nil : .snappy(duration:0.16),value:session.count)
                .accessibilityIdentifier("ducking.progress")
        }.frame(maxWidth:264)
    }

    private var skip:some View {
        Button("Skip calibration") { step = .instructions }
            .frame(minHeight:44).accessibilityIdentifier("ducking.skipCalibration")
    }

    private var exercise:some View {
        GeometryReader { bounds in
            let landscape = verticalSize == .compact
            let compact = bounds.size.height < 720 || typeSize.isAccessibilitySize
            let height:CGFloat = landscape ? 198 : 264
            VStack(spacing:0) {
                if landscape {
                    HStack(spacing:24) {
                        word
                        progress
                        skip
                    }.padding(.horizontal,24).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    HStack {
                        if compact { mark(38) }
                        Spacer()
                        skip
                    }.padding(.horizontal,22)
                    ScrollView {
                        VStack(spacing:0) {
                            Spacer(minLength:compact ? 6 : 16)
                            if !compact {
                                mark(82)
                                    .scaleEffect(showMark || reduceMotion ? 1 : 0.9)
                                    .onAppear {
                                        withAnimation(reduceMotion ? nil : .spring(duration:0.46,bounce:0.22)) { showMark = true }
                                    }
                                    .padding(.bottom,22)
                            }
                            Text("Welcome to Ducking")
                                .font(compact ? .title.bold() : .largeTitle.bold())
                                .minimumScaleFactor(0.84).accessibilityAddTraits(.isHeader)
                            Text("Tap the highlighted keys at your usual pace. Ducking learns where your thumbs land.")
                                .font(.body).foregroundStyle(Color.duckingDetail)
                                .frame(maxWidth:338).padding(.top,10)
                            Spacer(minLength:compact ? 14 : 24)
                            word
                            progress.padding(.top,compact ? 12 : 20)
                            Spacer(minLength:compact ? 12 : 26)
                        }
                        .multilineTextAlignment(.center).padding(.horizontal,22)
                        .frame(maxWidth:.infinity,minHeight:max(0,bounds.size.height-height-44))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                Board(typing:keyboard,target:session.target,calibrationTap:{ point,time in
                    let before = session.count
                    session.accept(point,now:time)
                    retry = before == session.count
                    if session.finished { save() }
                })
                .frame(height:height)
            }
        }
        .onAppear {
            keyboard.capitalize = false
            keyboard.apply(.load())
        }
    }

    private var instructions:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                if step == .calibrated {
                    Label("Calibration saved",systemImage:"checkmark.circle.fill")
                        .foregroundStyle(.green).font(.headline)
                } else {
                    mark(62)
                }
                Text(returned ? "Try Ducking" : "Add your keyboard")
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                if returned {
                    instruction("globe","Open Practice. If another keyboard appears, hold the globe and choose Ducking.")
                    if swipeEnabled {
                        instruction("hand.draw","Slide from H to E to L to O without lifting your finger. One L is enough for “hello”.")
                        SwipeLesson()
                    } else {
                        instruction("keyboard","Type “hello” to try your keyboard.")
                    }
                } else {
                    instruction("gear","From the main Settings screen, go to General → Keyboard → Keyboards.")
                    instruction("keyboard","Tap Add New Keyboard and choose Ducking.")
                    instruction("globe","Come back here to practice. Hold the globe key to switch keyboards.")
                }
                DisclosureGroup(returned ? "Can’t find Ducking?" : "Settings opened somewhere else?") {
                    Text(returned
                         ? "Go to Settings → General → Keyboard → Keyboards → Add New Keyboard and choose Ducking."
                         : "On Ducking’s settings page, tap Keyboards and turn on Ducking. On any other page, go back to the main Settings screen and follow the steps above.")
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
                }.font(.callout)
                Label("Your touch profile stays on this iPhone. Full Access is optional.",systemImage:"lock.fill")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth:440,alignment:.leading)
            .padding(.horizontal,28).padding(.vertical,28)
            .frame(maxWidth:.infinity)
        }
        .animation(reduceMotion ? nil : .smooth(duration:0.28),value:returned)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:8) {
                Button {
                    if returned { step = .done } else { openSettings() }
                } label: {
                    Text(returned ? "Open Practice" : "Open Settings").frame(maxWidth:.infinity)
                }.buttonStyle(.glassProminent).controlSize(.large)
                    .accessibilityIdentifier(returned ? "ducking.openPractice" : "ducking.settings")
                Button {
                    if returned { openSettings() } else { step = .done }
                } label: {
                    Text(returned ? "Open Settings" : "Open Practice")
                        .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier(returned ? "ducking.settings" : "ducking.openPractice")
            }
            .frame(maxWidth:440).padding(.horizontal,24).padding(.vertical,10)
            .background(.bar)
        }
    }

    private func openSettings() {
        guard let url = URL(string:UIApplication.openSettingsURLString) else { return }
        openURL(url) { opened in didOpenSettings = opened }
    }

    private func instruction(_ symbol:String, _ text:LocalizedStringKey) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:14) {
            Image(systemName:symbol).font(.title2).foregroundStyle(.tint).frame(width:30)
                .accessibilityHidden(true)
            Text(text).font(.body)
        }
    }
}

struct OfferCodeIntent:AppIntent {
    static let title:LocalizedStringResource = "Offer Verification Code"
    static let description = IntentDescription("Offer one 4–8 digit code for a minute in a verification field. Only pass the digits, never a message.")
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable = true
    @Parameter(title:"Code") var code:String

    func perform() async throws -> some IntentResult {
        try CodeHandoff.offer(code)
        return .result()
    }
}

// Only the help page has a spoken invocation. Keep the secret out of
// suggested phrases, Siri responses, notifications and intent results.
struct OpenDuckingAutoFill:AppIntent {
    static let title:LocalizedStringResource = "Open AutoFill Guide"
    static let supportedModes:IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        AutoFillRoute.shared.presented = true
        return .result()
    }
}
struct DuckingShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:OpenDuckingAutoFill(),
                    phrases:["Show \(.applicationName) AutoFill help","Open the \(.applicationName) AutoFill guide"],
                    shortTitle:"AutoFill guide",systemImageName:"key.fill")
    }
}

private struct AutoFillGuide:View {
    @State private var active:VerificationCode?
    @State private var settingsFailed = false
    @Environment(\.scenePhase) private var scene
    var body:some View {
        List {
            Section {
                Label("Messages and Mail",systemImage:"message")
                Text("Tap the code above the keys. iOS may switch to Apple’s keyboard during sign-in. If Ducking is still visible, hold Switch for AutoFill or the globe and choose Apple’s keyboard.")
                DisclosureGroup("Use Gmail with Apple Mail") {
                    Text("Open Settings → Apps → Mail → Mail Accounts → Add Account. Choose Google, sign in and turn on Mail.")
                }
                DisclosureGroup("Paste a copied code") {
                    Text("Use the app’s Paste menu. With Full Access, tap the paste icon on Ducking in an empty verification field. Copy just the 4–8 digits.")
                }
            } header: {
                Text("Verification codes")
            }
            Section {
                Button {
                    Task {
                        do { try await ASSettingsHelper.openCredentialProviderAppSettings() }
                        catch { settingsFailed = true }
                    }
                } label: {
                    Label("AutoFill & Passwords",systemImage:"key")
                }.accessibilityIdentifier("ducking.providers")
            } header: {
                Text("iOS Settings")
            } footer: {
                Text("Choose a password manager or change how iOS handles used codes. Ducking can’t read your inbox or password vault.")
            }
            Section {
                DisclosureGroup("Offer a code with Shortcuts") {
                    Text("Add Ducking’s Offer Verification Code action to a shortcut. Pass only the 4–8 digits as text. The offer appears on Ducking in an empty verification field. Check the app and the last two digits before tapping.")
                    Text("The shortcut can’t verify the site. Use Apple AutoFill for site-specific codes. Never forward entire messages or speak a code to Siri.")
                    ShortcutsLink()
                }
                if let active {
                    Button("Discard code ending in \(active.digits.suffix(2))",role:.destructive) {
                        CodeHandoff.discard(active.id)
                        self.active = nil
                    }
                }
            } header: {
                Text("Optional shortcut")
            } footer: {
                Text("A shortcut code stays in this iPhone’s Keychain for one use. It expires in 60 seconds and is deleted on the next check. Codes stay out of learning and Ask.")
            }
        }
        .navigationTitle("AutoFill")
        .alert("Open Settings manually",isPresented:$settingsFailed) {
            Button("OK",role:.cancel) {}
        } message: {
            Text("Go to Settings → General → AutoFill & Passwords.")
        }
        .task(id:scene) {
            guard scene == .active else { active = nil; return }
            let changes = CodeHandoff.changes()
            active = CodeHandoff.current()
            for await _ in changes {
                guard !Task.isCancelled else { return }
                active = CodeHandoff.current()
            }
        }
        .task(id:active?.id) {
            guard let active else { return }
            await active.waitForExpiry()
            if !Task.isCancelled { self.active = CodeHandoff.current() }
        }
    }
}
