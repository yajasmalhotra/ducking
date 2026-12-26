import SwiftUI
import AppIntents
import EventKit
import AuthenticationServices

// A foreground shortcut is a navigation request for this launch only.
@MainActor @Observable private final class SetupRoute {
    static let shared = SetupRoute()
    enum Page:String, Identifiable {
        case autoFill, writing
        var id:String { rawValue }
    }
    var page:Page?
    // A second invocation can arrive while the guide is several screens
    // deep. Reset only its navigation, leaving the editor behind it alone.
    var autoFillVisit = UUID()
    func openAutoFill() {
        if page == .autoFill { autoFillVisit = UUID() }
        page = .autoFill
    }
}

@MainActor @Observable private final class PracticeLesson {
    static let word = "hello"
    enum Step { case choose, prompt, retry, success }
    let field = PracticeField()
    var swipe = Preferences.load().swipeSensitivity != .off
    @ObservationIgnored private var observation:PracticeField.Observation?
    var selected = false
    private(set) var hasSeenDucking = false
    var attempt:Step = .prompt
    var step:Step { selected || attempt == .success ? attempt : .choose }

    init(previewOnSelection:Bool = false) {
        // Subscribe before the field takes focus, including on a warm launch.
        var previewPending = previewOnSelection
        observation = PracticeField.Observation(field) { [weak self] visible in
            guard let self else { return }
            selected = visible
            if visible { hasSeenDucking = true }
            // Play only in response to the lesson button, once the live
            // keyboard is listening. Switching back later must stay quiet.
            if visible && previewPending {
                previewPending = false
                if swipe && attempt == .prompt { field.replay() }
            }
        }
    }

    var placeholder:String {
        if !selected { return "Try Ducking here" }
        return swipe ? "Swipe hello" : "Type hello"
    }
}

// Use the window's traits here. The keyboard can change the available
// height without a rotation, so don't infer orientation from the list.
private struct PracticeLayout<Content:View>:View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vertical
    @ViewBuilder let content:(_ compact:Bool, _ landscape:Bool) -> Content

    var body:some View {
        let compact = vertical == .compact || typeSize.isAccessibilitySize
        NavigationStack {
            content(compact,vertical == .compact)
                .navigationBarTitleDisplayMode(compact ? .inline : .automatic)
        }
    }
}

private struct PracticeLetters:View {
    private static let target = Array(PracticeLesson.word.uppercased())
    let prefix:String
    @Namespace private var letters
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body:some View {
        // Text and lesson state can change in separate rendering passes.
        let target = Self.target
        let count = min(target.count-1,prefix.count)
        HStack(spacing:12) {
            Image(systemName:"keyboard")
            HStack(spacing:5) {
                ForEach(target.indices,id:\.self) { index in
                    Text(String(target[index]))
                        .foregroundStyle(index == count ? Color.accentColor : index < count ? Color.secondary : Color.primary)
                        .overlay(alignment:.bottom) {
                            if index == count {
                                Capsule().fill(.tint).frame(height:2).offset(y:2)
                                    .matchedGeometryEffect(id:"letter",in:letters)
                            }
                        }
                }
            }
            .font(.system(.headline,design:.rounded))
            .animation(reduceMotion ? nil : .smooth(duration:0.16),value:count)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Next letter \(String(target[count])), \(count + 1) of \(target.count)")
        .accessibilityIdentifier("ducking.practiceTip")
    }
}

@main struct DuckingApp: App {
    @StateObject private var speech = Dictation()
    @Environment(\.scenePhase) private var scene
    @State private var showingSettings = false
    @State private var practiceAfterHelp = false
    @State private var route = SetupRoute.shared
    @State private var shared = false
    @State private var draft = ""
    @State private var lesson:PracticeLesson?
    @Environment(\.openURL) private var openURL
    @State private var returningToPractice = false
    @State private var settingsUnavailable = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var practicing: Bool
    @AppStorage("ducking.setup") private var setup: SetupStep =
        Preferences.load().calibrationID == nil ? .welcome : .done
    init() {
        DuckingShortcuts.updateAppShortcutParameters()
        #if targetEnvironment(simulator)
        // Seed the persisted value once. An NSArgumentDomain override
        // would pin the app to Welcome even after completing setup.
        if ProcessInfo.processInfo.arguments.contains("--ducking-first-launch") {
            Calibration.discardCheckpoint()
            UserDefaults.standard.removeObject(forKey:"ducking.openedSettings")
            UserDefaults.standard.set(SetupStep.welcome.rawValue,forKey:"ducking.setup")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if setup == .done || setup == .practice {
                    home
                } else {
                    Welcome(step:$setup)
                        #if targetEnvironment(simulator)
                        .transformEnvironment(\.dynamicTypeSize) { size in
                            if ProcessInfo.processInfo.arguments.contains("--ducking-welcome-large-text") {
                                size = .accessibility5
                            }
                        }
                        #endif
                }
            }
            .sheet(item:guideBinding(inSettings:false),content:guide)
            .onChange(of:setup,initial:true) { previous,stage in
                if stage == .practice {
                    // A cold launch restores only a quiet invitation. Drafts
                    // and the extension's field identifier stay in memory.
                    let session = PracticeLesson()
                    if !draft.isEmpty { session.attempt = .retry }
                    lesson = session
                    if previous != stage { practicing = true }
                } else if stage != .done {
                    lesson = nil
                    practicing = false
                }
            }
            .onChange(of:lesson?.selected) { _,selected in
                // Visiting Settings or typing with another keyboard says
                // nothing about whether Ducking has actually appeared.
                if selected == true && setup == .practice { setup = .done }
            }
        }
    }

    // Present on the visible sheet so an App Intent can open help without
    // dismissing Personalize or losing its navigation stack and drafts.
    private func guideBinding(inSettings:Bool) -> Binding<SetupRoute.Page?> {
        Binding(get:{ showingSettings == inSettings ? route.page : nil },
                set:{ if showingSettings == inSettings { route.page = $0 } })
    }

    @ViewBuilder private func guide(_ page:SetupRoute.Page) -> some View {
        let content = NavigationStack {
            Group {
                switch page {
                case .autoFill: AutoFillGuide()
                case .writing: AgentSettings()
                }
            }
                .toolbar {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("Done") { route.page = nil }
                    }
                }
        }
        .id(page == .autoFill ? route.autoFillVisit : nil)
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--ducking-guide-large-text") {
            content.dynamicTypeSize(.accessibility5)
        } else { content }
        #else
        content
        #endif
    }

    private func practiceHint(_ lesson:PracticeLesson, inline:Bool = false) -> some View {
        Group {
            switch lesson.step {
            case .success:
                let ready = Label {
                    Text("Ducking is ready").fontWeight(.medium).foregroundStyle(.primary)
                } icon: {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)
                        .transition(reduceMotion ? .identity : .scale(scale:0.6).combined(with:.opacity))
                }.accessibilityIdentifier("ducking.hello")
                hintRow(ready,inline:inline,action:Button {
                    route.page = .autoFill
                } label: {
                    Text("AutoFill & codes").fontWeight(.medium).frame(minHeight:44)
                }.accessibilityIdentifier("ducking.practiceAutoFill"))
            case .choose:
                if practicing {
                    if !lesson.hasSeenDucking {
                        hintRow(switchHint,inline:inline,action:addKeyboard)
                    } else {
                        switchHint
                    }
                } else if setup == .practice {
                    HStack {
                        Button { practicing = true } label: {
                            Label("Resume setup",systemImage:"keyboard")
                                .frame(minHeight:44)
                        }
                        .accessibilityIdentifier("ducking.resumeSetup")
                        Spacer(minLength:0)
                        Button {
                            setup = .done
                            self.lesson = nil
                        } label: {
                            Image(systemName:"xmark").frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Dismiss setup reminder")
                        .accessibilityIdentifier("ducking.dismissSetup")
                    }
                }
            case .retry:
                Button {
                    draft = ""
                    practicing = true
                } label: {
                    Label("Clear and try again",systemImage:"arrow.counterclockwise")
                        .frame(minHeight:44)
                }.accessibilityIdentifier("ducking.retry")
            case .prompt:
                if lesson.swipe && draft.isEmpty {
                    let hint = Label {
                        ViewThatFits(in:.horizontal) {
                            Text("Swipe H → E → L → O.").fixedSize()
                            // Keep the path together at the largest text
                            // sizes without shrinking the action below it.
                            Text("H → E → L → O").lineLimit(1).minimumScaleFactor(0.75)
                        }
                    } icon: { Image(systemName:"hand.draw") }
                    .accessibilityLabel("Swipe from H to E to L to O")
                    .accessibilityIdentifier("ducking.practiceTip")
                    hintRow(hint,inline:inline,action:Button {
                        lesson.field.replay()
                    } label: {
                        Text("Show swipe").fontWeight(.medium).frame(minHeight:44)
                    }.accessibilityIdentifier("ducking.showSwipe"))
                } else {
                    let prefix = draft.prefix(17).trimmingCharacters(in:.whitespacesAndNewlines)
                    PracticeLetters(prefix:prefix)
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth:.infinity,minHeight:44,alignment:inline ? .trailing : .leading)
        .animation(reduceMotion ? nil : .smooth(duration:0.22),value:lesson.step)
    }

    @ViewBuilder private func hintRow(_ hint:some View,inline:Bool,action:some View) -> some View {
        if inline {
            HStack(spacing:10) { hint.labelStyle(.iconOnly); action }
        } else {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { hint.fixedSize(); Spacer(minLength:0); action.fixedSize() }
                VStack(alignment:.leading,spacing:0) { hint; action }
            }
        }
    }

    private var switchHint:some View {
        Label("Hold the globe for Ducking.",systemImage:"globe")
            .fixedSize(horizontal:false,vertical:true)
            .accessibilityIdentifier("ducking.chooseKeyboard")
    }

    private var addKeyboard:some View {
        Button {
            guard let url = URL(string:UIApplication.openSettingsURLString) else {
                settingsUnavailable = true
                return
            }
            returningToPractice = true
            practicing = false
            openURL(url) { opened in
                if !opened {
                    returningToPractice = false
                    settingsUnavailable = true
                }
            }
        } label: {
            Text("Add in Settings").fontWeight(.medium).frame(minHeight:44)
        }
        .accessibilityHint("Open Settings to enable Ducking if it’s missing.")
        .accessibilityIdentifier("ducking.addKeyboard")
    }

    private var home: some View {
        PracticeLayout { compact,landscape in
            List {
                Section {
                    // Keep the editor in the same view hierarchy across
                    // rotations so the selection and keyboard stay attached.
                    HStack(spacing:12) {
                        TextField(lesson?.placeholder ?? "Try typing hello world",text:$draft,axis:.vertical)
                            .textContentType(lesson.map { UITextContentType(rawValue:$0.field.identifier) })
                            .lineLimit(compact ? 1...3 : 3...6)
                            .focused($practicing)
                            .accessibilityLabel("Practice")
                            .accessibilityIdentifier("ducking.practice")
                        if landscape, practicing, let lesson {
                            practiceHint(lesson,inline:true)
                                .buttonStyle(.borderless)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                    }
                } header: {
                    if !compact { Text("Practice") }
                } footer: {
                    if let lesson, practicing ? !landscape : setup == .practice {
                        practiceHint(lesson)
                    } else if setup == .done && !practicing && draft.isEmpty {
                        Button {
                            guard draft.isEmpty && !practicing else { return }
                            lesson = PracticeLesson(previewOnSelection:true)
                            practicing = true
                        } label: {
                            Label("First word lesson",systemImage:"play.circle")
                                .fontWeight(.medium).frame(minHeight:44)
                        }
                        .accessibilityHint("Practice typing hello on the keyboard.")
                        .accessibilityIdentifier("ducking.firstWord")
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
                    NavigationLink {
                        KeyboardSetupHelp { practiceAfterHelp = true }
                    } label: {
                        Label("Keyboard setup",systemImage:"keyboard")
                    }
                    if !practicing || lesson?.step != .success {
                        Button { route.page = .autoFill } label: {
                            Label("AutoFill & codes",systemImage:"key")
                        }
                    }
                    NavigationLink { help } label: {
                        Label("Help & privacy",systemImage:"questionmark.circle")
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Ducking")
            .onAppear {
                guard practiceAfterHelp else { return }
                practiceAfterHelp = false
                if lesson == nil && draft.isEmpty {
                    lesson = PracticeLesson(previewOnSelection:true)
                }
                practicing = true
            }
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
        .onChange(of:showingSettings) { _,presented in
            if !presented, let lesson {
                lesson.swipe = Preferences.load().swipeSensitivity != .off
            }
        }
        .onChange(of:draft) { previous,text in
            guard let session = lesson else { return }
            let sample = text.prefix(17)
            let word = sample.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            if !session.hasSeenDucking {
                session.attempt = word.isEmpty ? .prompt : .retry
            } else if session.step == .success || sample.count > 16 || word.contains(where: { $0.isWhitespace }) {
                lesson = nil
            } else if word.isEmpty {
                session.attempt = .prompt
            } else if !session.selected {
                session.attempt = .retry
            } else if word == PracticeLesson.word {
                // A space after a word typed with another keyboard isn't a new attempt.
                if previous.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() != word {
                    session.attempt = .success
                }
            } else {
                session.attempt = PracticeLesson.word.hasPrefix(word) ? .prompt : .retry
            }
        }
        .alert("Add Ducking in Settings",isPresented:$settingsUnavailable) {
            Button("OK",role:.cancel) {}
        } message: {
            Text("Go to General → Keyboard → Keyboards → Add New Keyboard and choose Ducking.")
        }
        .sheet(isPresented:$showingSettings) {
            Personalization().sheet(item:guideBinding(inSettings:true),content:guide)
        }
        .onChange(of:scene,initial:true) { _, phase in
            if phase == .background { speech.cancel() }
            if phase == .active {
                if returningToPractice {
                    returningToPractice = false
                    practicing = lesson != nil
                }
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
                if speech.phase == .idle, !speech.text.isEmpty {
                    DraftCleanup(text:$speech.text)
                }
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
                Text("Tap the four squares to the right of suggestions for Review, Paste, snippets and cursor controls. Pin Quick Fix to preview sentence edits in one tap. Type / and the first letters of a saved snippet to find it. Finish a calculation on its own line with = and tap the result.")
            }
            Section("Privacy") {
                Text("The keyboard keeps tap statistics, up to 128 correction preferences and 64 swipe examples on this device. It also keeps up to 1,024 frequency counts for words and short phrases you tap. It uses keyed fingerprints for these counts, corrected and rejected words, up to two preceding words entered with Ducking, and approximate swipe shapes. It doesn’t save raw swipe paths or a text history of edits. Saved words and calibration stay on this device. Full Access is optional and permits network access. The GIF picker sends searches and media requests to GIPHY. Search tools sends a query only when you choose an online service. Smart Paste extracts fields on device. Ask sends submitted questions to your provider. Edits labeled “On device” stay on this device. Provider actions send the previewed sentence, selection or pasted text, instructions and applicable style preferences to the named provider. Voice cleanup sends the draft when you request a preview. Ducking never automatically sends the surrounding message. With Full Access, recent paste suggestions check clipboard types and link patterns while the keyboard is open. Only a change number and expiry are saved. Ducking receives text when you tap Paste. Apple handles system dictation.")
                Text("Ducking uses the vocabulary iOS makes available while the keyboard is open. In Personalize → Import from Apple, you can turn this off or choose names and text replacements to keep on this device. Only the entries you approve are copied. Removing them leaves the originals on your Apple devices.")
                Text("With Full Access, tap Paste on the keyboard to insert text. Otherwise, use the app’s Paste menu. Ducking keeps only snippets you save in Personalize keyboard.")
                Text("Choose your password provider in Settings → General → AutoFill & Passwords. For sign-in codes, open AutoFill & codes → Suggest codes in Ducking. Set up a filter once, without adding individual senders.")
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
    @State private var replay = 0

    var body: some View {
        VStack(spacing:10) {
            GeometryReader { bounds in
                let pitch = bounds.size.width / 10
                let height = bounds.size.height / 3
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
                    HelloStroke(diameter:24).id(replay)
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
    }
}

private enum SetupStep: String {
    case welcome, calibrated, instructions, practice, done
}

private struct Welcome: View {
    @Binding var step: SetupStep
    @State private var session = Calibration()
    @State private var resumed = false
    @State private var saveFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.scenePhase) private var scene
    @AppStorage("ducking.openedSettings") private var didOpenSettings = false

    private func finish(_ next:SetupStep) {
        Calibration.discardCheckpoint()
        step = next
    }

    private func save() {
        var settings = Preferences.load()
        settings.calibrate(session.profile)
        do {
            try settings.save()
            finish(.calibrated)
        } catch { saveFailed = true }
    }

    var body:some View {
        Group {
            if step == .welcome {
                CalibrationExercise(session:$session,welcome:true,exit:{ finish(.instructions) },
                                    complete:save,restart:resumed ? startOver : nil)
                    .transition(reduceMotion ? .identity : .opacity)
            } else {
                SetupInstructions(calibrated:step == .calibrated,didOpenSettings:$didOpenSettings) {
                    didOpenSettings = false
                    step = .practice
                }
                .transition(reduceMotion ? .identity : .offset(y:12).combined(with:.opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration:0.32),value:step)
        .onAppear {
            if step == .welcome {
                if session.count == 0, let saved = Calibration.resume() {
                    session = saved
                    resumed = true
                }
            }
        }
        .sensoryFeedback(.success,trigger:step) { _,new in new == .calibrated }
        .onChange(of:scene) { _,phase in
            if phase == .inactive && step == .welcome {
                session.breakSequence()
                session.pause()
            }
        }
        .alert("Couldn’t save calibration",isPresented:$saveFailed) {
            Button("Try again",action:save)
            Button("Continue without saving",role:.cancel) { finish(.instructions) }
        } message: {
            Text("Your existing settings are unchanged. You can calibrate again in Personalize keyboard.")
        }
    }

    private func startOver() {
        Calibration.discardCheckpoint()
        session = Calibration()
        resumed = false
    }
}

// Help is a navigation visit, independent of the persisted onboarding stage.
// Only an explicit Open Practice should focus the editor on the way back.
private struct KeyboardSetupHelp:View {
    let practice:()->Void
    @State private var openedSettings = false
    @Environment(\.dismiss) private var dismiss

    var body:some View {
        SetupInstructions(calibrated:false,didOpenSettings:$openedSettings) {
            practice()
            dismiss()
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SetupInstructions:View {
    let calibrated:Bool
    @Binding var didOpenSettings:Bool
    let openPractice:()->Void
    @State private var settingsUnavailable = false
    @State private var returned = false
    @State private var swipeEnabled = true
    @State private var tryingKeyboard = false
    @AccessibilityFocusState(for:.voiceOver) private var titleFocused:Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                if calibrated {
                    Label {
                        Text(typeSize.isAccessibilitySize ? "Saved" : "Calibration saved")
                    } icon: {
                        Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)
                    }
                    .accessibilityLabel("Calibration saved")
                    .font(.headline)
                } else {
                    Image("WelcomeMark").resizable().frame(width:62,height:62)
                        .clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
                        .accessibilityHidden(true)
                }
                Text(returned ? "Try Ducking" : "Add your keyboard")
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .onAppear {
                        if returned { titleFocused = true }
                    }
                if returned {
                    instruction("globe","Open Practice. If another keyboard appears, hold the globe and choose Ducking.")
                    if swipeEnabled {
                        instruction("hand.draw","Slide from H to E to L to O without lifting your finger. One L is enough for “hello”.")
                        SwipeLesson()
                    } else {
                        instruction("keyboard","Type “hello” to try your keyboard.")
                    }
                } else {
                    instruction("1.circle.fill","In Settings, tap General → Keyboard → Keyboards.")
                    instruction("2.circle.fill","Tap **Add New Keyboard**, then **Ducking**.")
                    instruction("3.circle.fill","Return here and tap **Open Practice**. Hold the globe to switch to Ducking.")
                    Button { tryingKeyboard = true } label: {
                        Label("Try before adding",systemImage:"keyboard")
                            .font(.body.weight(.medium)).frame(minHeight:44)
                    }
                    .accessibilityIdentifier("ducking.tryLocal")
                    .accessibilityHint("Opens a temporary keyboard here without going to Settings.")
                }
                DisclosureGroup {
                    Text(returned
                         ? "Go to Settings → General → Keyboard → Keyboards → Add New Keyboard and choose Ducking."
                         : "On Ducking’s settings page, tap Keyboards and turn on Ducking. On any other page, go back to the main Settings screen and follow the steps above.")
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
                } label: {
                    Text(returned ? "Can’t find Ducking?" : "Already on Ducking’s settings page?")
                        .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                        .contentShape(Rectangle())
                }.font(.callout)
                Label("Full Access is optional. Your touch profile stays on this iPhone.",systemImage:"lock.fill")
                    .font(.subheadline).foregroundStyle(.secondary)
                if returned {
                    Button { SetupRoute.shared.page = .autoFill } label: {
                        Label("AutoFill & codes",systemImage:"key").frame(minHeight:44)
                    }
                    .accessibilityIdentifier("ducking.setupAutoFill")
                }
            }
            .frame(maxWidth:440,alignment:.leading)
            .padding(.horizontal,28).padding(.vertical,28)
            .frame(maxWidth:.infinity)
        }
        // The practice lesson is a new page. Start at its heading even if
        // setup help was expanded and scrolled down before opening Settings.
        // Keep the fixed actions outside the page's identity change.
        .id(returned)
        .transition(reduceMotion ? .identity : .opacity)
        .animation(reduceMotion ? nil : .smooth(duration:0.28),value:returned)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:8) {
                Button {
                    if returned { openPractice() } else { openSettings() }
                } label: {
                    Text(returned ? "Open Practice" : "Open Settings").frame(maxWidth:.infinity)
                }.buttonStyle(.glassProminent).controlSize(.large)
                    .accessibilityIdentifier(returned ? "ducking.openPractice" : "ducking.settings")
                Button {
                    if returned { openSettings() } else { openPractice() }
                } label: {
                    Text(returned ? "Open Settings" : "Open Practice")
                        .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier(returned ? "ducking.settings" : "ducking.openPractice")
            }
            // Leave room for the instructions on short screens, even at AX5.
            .lineLimit(1).minimumScaleFactor(0.65)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth:440).padding(.horizontal,24).padding(.vertical,10)
            .background(.bar)
        }
        .onAppear {
            swipeEnabled = Preferences.load().swipeSensitivity != .off
            returned = didOpenSettings
        }
        .onChange(of:scene) { _,phase in
            if phase == .active && didOpenSettings { returned = true }
        }
        .fullScreenCover(isPresented:$tryingKeyboard) {
            KeyboardTrial().dynamicTypeSize(typeSize)
        }
        .alert("Open Settings to add Ducking",isPresented:$settingsUnavailable) {
            Button("OK",role:.cancel) {}
        } message: {
            Text("Go to General → Keyboard → Keyboards → Add New Keyboard and choose Ducking.")
        }
    }

    private func openSettings() {
        guard let url = URL(string:UIApplication.openSettingsURLString) else {
            settingsUnavailable = true
            return
        }
        openURL(url) { opened in
            if opened { didOpenSettings = true }
            else { settingsUnavailable = true }
        }
    }

    private func instruction(_ symbol:String, _ text:LocalizedStringKey) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:14) {
            if !typeSize.isAccessibilitySize {
                Image(systemName:symbol).font(.title2).foregroundStyle(.tint)
                    .frame(minWidth:30).accessibilityHidden(true)
            }
            Text(text).font(.body)
        }
    }
}

// This sample never becomes a first responder. In particular, presenting
// it can't activate an installed keyboard or finish the real setup lesson.
@MainActor @Observable private final class TrialDocument {
    var before = ""
    var after = ""

    func connect(_ typing:Typing) {
        typing.useSystemSpelling()
        typing.deferSwipeSpace = true
        typing.context = { String(self.before.suffix(96)) }
        typing.afterCursor = { String(self.after.prefix(32)) }
        typing.canReplace = { self.after.first.map(Typing.endsWord) ?? true }
        typing.insert = { self.before += $0 }
        typing.erase = { if !self.before.isEmpty { self.before.removeLast() } }
        typing.move = { distance in
            if distance < 0 {
                let tail = self.before.suffix(-distance)
                self.after = String(tail) + self.after
                self.before.removeLast(tail.count)
            } else {
                let head = self.after.prefix(distance)
                self.before += head
                self.after.removeFirst(head.count)
            }
        }
        // Keep the saved touch offsets and appearance, without bringing
        // personal words, snippets, or imported replacements into the trial.
        let saved = Preferences.load()
        var settings = Preferences()
        settings.calibration = saved.calibration
        settings.calibrationID = saved.calibrationID
        settings.tapAreas = saved.tapAreas
        settings.swipeSensitivity = saved.swipeSensitivity
        settings.haptics = saved.haptics
        settings.hapticStrength = saved.hapticStrength
        settings.swipeHaptics = saved.swipeHaptics
        settings.trailColor = saved.trailColor
        settings.trailWidth = saved.trailWidth
        settings.colors = saved.colors
        settings.previews = saved.previews
        settings.doubleSpace = saved.doubleSpace
        settings.deleteDelay = saved.deleteDelay
        settings.learnFromTyping = false
        settings.learnSwipes = false
        typing.apply(settings)
    }
}

private struct KeyboardTrial:View {
    // Resolve resources from the embedded keyboard only on opening this
    // cover. Typing loads the tables on its worker and owns them for one visit.
    @StateObject private var typing = Typing(url:Bundle.main.builtInPlugInsURL?
        .appendingPathComponent("DuckingKeyboard.appex/model.tsv"),defaults:nil)
    @State private var sample = TrialDocument()
    @State private var hasEdited = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var empty:Bool { sample.before.isEmpty && sample.after.isEmpty }

    private var prompt:Text {
        if typing.deleteRestoresEdit { return Text("Press **Delete** to undo the correction.") }
        if typing.canUndo { return Text("Tap **Undo** to restore your text.") }
        if !hasEdited { return Text("Type **teh**, then press **Space**.") }
        if typing.preferences.swipeSensitivity != .off {
            return Text("Try swiping **hello** in one stroke.")
        }
        return Text("Tap a suggestion to finish a word.")
    }

    private func clear() {
        sample.before = ""
        sample.after = ""
        hasEdited = false
        typing.endSession()
        typing.refresh()
    }

    var body:some View {
        NavigationStack {
            GeometryReader { bounds in
                let compact = vertical == .compact
                let layout = CalibrationExercise.placement(in:bounds,landscape:compact)
                let height = SuggestionBar.keyboardHeight(compact:compact,width:layout.width)
                let footer = min(layout.footer,22)
                VStack(spacing:0) {
                    VStack(alignment:.leading,spacing:16) {
                        let caret = Text(verbatim:"│").foregroundColor(.accentColor)
                        let content = empty ? Text("Try typing here").foregroundColor(.secondary)
                                            : Text(verbatim:String(sample.after.prefix(80)))
                        Text("\(Text(verbatim:String(sample.before.suffix(120))))\(caret)\(content)")
                            .font(.title2)
                            .lineLimit(compact ? 1 : 4).truncationMode(.head)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .accessibilityLabel(Text(verbatim:empty ? "Try typing here" : sample.before + sample.after))
                            .accessibilityIdentifier("ducking.trialText")
                            .privacySensitive()
                        if !compact {
                            ScrollView {
                                VStack(alignment:.leading,spacing:16) {
                                    prompt.contentTransition(.opacity)
                                        .animation(reduceMotion ? nil : .smooth(duration:0.2),value:typing.canUndo)
                                    Text("Sample text isn’t saved.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.scrollBounceBehavior(.basedOnSize)
                        }
                    }
                    .frame(maxWidth:480,maxHeight:.infinity,alignment:.topLeading)
                    .padding(.horizontal,24).padding(.vertical,compact ? 4 : 24)
                    Board(typing:typing,localTrial:true,calibrationFooter:footer)
                        .frame(width:layout.width,height:height+footer)
                        .accessibilityElement(children:.contain)
                        .accessibilityIdentifier("ducking.trialBoard")
                        .padding(.leading,layout.leading).padding(.trailing,layout.trailing)
                        .padding(.bottom,layout.bottom+layout.footer-footer)
                }
            }
            .navigationTitle("Try Ducking")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !empty {
                    ToolbarItem(placement:.topBarLeading) {
                        Button("Clear",systemImage:"eraser",action:clear)
                            .accessibilityIdentifier("ducking.trialClear")
                    }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("ducking.trialDone")
                }
            }
        }
        .onAppear { sample.connect(typing) }
        .onChange(of:typing.canUndo) { _,available in
            if available { hasEdited = true }
        }
        .onDisappear { typing.endSession() }
    }
}

private struct DraftCleanup:View {
    @Binding var text:String
    @State private var account:AgentConnection?
    @State private var source:String?
    @State private var result:String?
    @State private var failed = false
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if let account {
                if let result {
                    Text(verbatim:result).privacySensitive()
                    Button("Use cleaned draft") {
                        if source == text { text = result }
                        reset()
                    }
                    Button("Keep original",action:reset)
                } else if source != nil {
                    Button("Cancel cleanup",action:reset)
                } else {
                    Button("Clean dictation with "+(account.endpoint.host ?? account.provider.name)) {
                        failed = false
                        source = text
                    }.disabled(!AgentCommand.accepts(text))
                    if failed { Text("Couldn’t clean this draft. Your original is unchanged.") }
                    Text("Sends up to 400 characters and your style preference for a preview.").font(.footnote)
                }
            }
        }
        .onAppear {
            if let accounts = try? AgentVault.load(), let provider = accounts.preferred { account = accounts[provider] }
        }
        .onChange(of:text) { _,_ in reset() }
        .task(id:source) {
            guard let source, let account else { return }
            do {
                guard try AgentVault.load()[account.provider] == account,
                      let prompt = AgentCommand.cleanup.prompt(source,style:Preferences.load().writingStyle) else {
                    throw AgentConnection.Failure.changed
                }
                let output = try await account.answer(prompt)
                guard !Task.isCancelled, source == text else { return }
                guard try AgentVault.load()[account.provider] == account else { throw AgentConnection.Failure.changed }
                result = output
            } catch {
                if !Task.isCancelled { reset(); failed = true }
            }
        }
    }
    private func reset() { source = nil; result = nil }
}

struct DuckingCalendarEvent:AppIntent {
    static let title:LocalizedStringResource = "Create Calendar Event"
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"Title") var name:String
    @Parameter(title:"Start") var start:Date
    @Parameter(title:"End") var end:Date
    @MainActor func perform() async throws -> some IntentResult {
        guard end > start, !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            throw PlanError.invalid
        }
        try await requestConfirmation(result:.result(dialog:"Create \(name) from \(start.formatted()) to \(end.formatted())?"))
        let store = EKEventStore()
        guard try await store.requestWriteOnlyAccessToEvents(), let calendar = store.defaultCalendarForNewEvents else { throw PlanError.access }
        let event = EKEvent(eventStore:store)
        event.calendar = calendar
        event.title = name
        event.startDate = start
        event.endDate = end
        try store.save(event,span:.thisEvent)
        return .result()
    }
}

private enum PlanError:LocalizedError {
    case invalid,access
    var errorDescription:String? {
        self == .access ? "Check Ducking’s permissions and your default calendar or reminders list." : "Enter a title and valid dates."
    }
}

struct DuckingReminder:AppIntent {
    static let title:LocalizedStringResource = "Create Reminder"
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"Title") var name:String
    @Parameter(title:"Due") var due:Date
    @MainActor func perform() async throws -> some IntentResult {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw PlanError.invalid }
        try await requestConfirmation(result:.result(dialog:"Remind you about \(name) on \(due.formatted())?"))
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders(), let calendar = store.defaultCalendarForNewReminders() else { throw PlanError.access }
        let reminder = EKReminder(eventStore:store)
        reminder.calendar = calendar
        reminder.title = name
        reminder.dueDateComponents = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:due)
        reminder.addAlarm(EKAlarm(absoluteDate:due))
        try store.save(reminder,commit:true)
        return .result()
    }
}

// A user-configured Shortcuts filter supplies text from any matching sender.
// Never return the message or code to a subsequent action. The only way to
// insert a suggestion is the user's tap in an empty verification field.
struct SuggestSignInCodeIntent:AppIntent {
    static let title:LocalizedStringResource = "Suggest Sign-In Code"
    static let description = IntentDescription("Check incoming text on this iPhone for a sign-in code. Use the text variable from a filtered automation. Tap the suggestion in Ducking to fill it within one minute.")
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let supportedModes:IntentModes = .background
    @Parameter(title:"Message text") var message:String
    static var parameterSummary:some ParameterSummary {
        Summary("Suggest a sign-in code from \(\.$message)")
    }

    func perform() async throws -> some IntentResult {
        guard let code = IncomingVerification.code(in:message) else { return .result() }
        try Task.checkCancellation()
        // Clear expired offers first. A concurrent offer always wins the
        // conditional Keychain insert, even when the two endings match.
        if CodeHandoff.preview() == nil {
            do { try CodeHandoff.offer(code.value,destination:.reviewed(nil)) }
            catch CodeHandoff.Failure.changed { return .result() }
        }
        return .result()
    }
}

struct OfferCodeIntent:AppIntent {
    static let title:LocalizedStringResource = "Offer Verification Code"
    static let description = IntentDescription("Offer one code for a minute. Select 4–8 digits or 6–8 letters and digits together. Never pass a message.")
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable = true
    @Parameter(title:"Code") var code:String
    static var parameterSummary:some ParameterSummary {
        Summary("Offer \(\.$code) as a verification code")
    }

    func perform() async throws -> some IntentResult {
        try CodeHandoff.offer(code)
        return .result()
    }
}

// Keep excerpt review separate from the existing bare-code action. Only
// the masked preview goes into the snippet. No code in the spoken dialog.
struct ReviewCodeIntent:AppIntent {
    static let title:LocalizedStringResource = "Review Verification Text"
    static let description = IntentDescription("Check a short selection from Mail or Messages for one labeled sign-in code. Confirm before offering it on Ducking for one minute.")
    static let authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let supportedModes:IntentModes = .background
    @Parameter(title:"Verification text") var excerpt:String
    static var parameterSummary:some ParameterSummary {
        Summary("Review verification text") { \.$excerpt }
    }

    enum Failure:LocalizedError {
        case invalid, expired
        var errorDescription:String? {
            switch self {
            case .invalid: "Select one sign-in code with its label or instructions. Leave out links and other text. For a code alone, use Offer Verification Code."
            case .expired: "The review timed out. Run the shortcut again with a current code."
            }
        }
    }

    func perform() async throws -> some IntentResult {
        guard let code = SharedCodeSelection.labeledCode(in:excerpt) else { throw Failure.invalid }
        let preview = code.preview
        let previous = CodeHandoff.preview()?.id
        try await requestConfirmation(dialog:"Offer this code on Ducking for 60 seconds? This replaces any pending code.") {
            HStack(spacing:12) {
                Image(systemName:"key.fill").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text("Code \(preview.masked)").font(.headline.monospacedDigit())
                        .accessibilityLabel("Code ending in \(preview.ending)")
                    Text("Continue only if you requested this code.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        try Task.checkCancellation()
        guard code.valid(at:Date()) else { throw Failure.expired }
        try CodeHandoff.offer(code.value,destination:.reviewed(previous))
        return .result()
    }
}

// Only help has spoken invocations. Keep the secret out of
// suggested phrases, Siri responses, notifications and intent results.
struct ExplainDuckingCodes:AppIntent {
    static let title:LocalizedStringResource = "Explain Verification Codes"
    static let description = IntentDescription("Get instructions without leaving the sign-in screen.")
    static let supportedModes:IntentModes = .background

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let steps = String(localized:"Tap the empty code field. Check the site and tap the matching code above the keyboard, even if iOS shows its own keyboard. If it’s missing, copy just the code from Messages or Mail and paste it into the field.")
        return .result(value:steps,dialog:IntentDialog(full:"\(steps)",systemImageName:"key.fill"))
    }
}

// Keep the editor in front while the user configures the automation.
// No notification, pending offer or editor state is an input to this intent.
struct ExplainDuckingCodeSetup:AppIntent {
    static let title:LocalizedStringResource = "Explain Code Suggestion Setup"
    static let description = IntentDescription("Hear the one-time setup steps while you’re editing a shortcut.")
    static let supportedModes:IntentModes = .background

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let steps:String
        if #available(iOS 27.0, *) {
            steps = String(localized:"In Shortcuts, add a Notification automation. Choose Messages and your mail app. Set the filter to Message contains code. Add Ducking’s Suggest Sign-In Code action. Tap Message text, Select Variable, then Notification. Tap the blue variable and choose Body. Go back to save.")
        } else {
            steps = String(localized:"In Shortcuts, add a Message or Email automation. Leave Sender empty. Enter code in Message Contains or Subject Contains. Choose Run Immediately. Add Ducking’s Suggest Sign-In Code action. For Message text, select the incoming text or email subject variable. Save the automation.")
        }
        return .result(value:steps,dialog:IntentDialog(full:"\(steps)",systemImageName:"bell.badge"))
    }
}

struct OpenDuckingAutoFill:AppIntent {
    static let title:LocalizedStringResource = "Open AutoFill Guide"
    static let supportedModes:IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        SetupRoute.shared.openAutoFill()
        return .result()
    }
}
struct OpenDuckingWritingSetup:AppIntent {
    static let title:LocalizedStringResource = "Open Writing Setup"
    static let description = IntentDescription("Choose a provider or manage your API keys in Ducking.")
    static let supportedModes:IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        SetupRoute.shared.page = .writing
        return .result()
    }
}

struct DuckingShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:OpenDuckingWritingSetup(),
                    phrases:["Open \(.applicationName) writing setup","Set up writing in \(.applicationName)"],
                    shortTitle:"Writing setup",systemImageName:"textformat")
        AppShortcut(intent:OpenDuckingAutoFill(),
                    phrases:["Show \(.applicationName) AutoFill help","Open the \(.applicationName) AutoFill guide"],
                    shortTitle:"AutoFill guide",systemImageName:"key.fill")
        AppShortcut(intent:ExplainDuckingCodes(),
                    phrases:["How do I fill a code with \(.applicationName)",
                             "Explain verification codes in \(.applicationName)"],
                    shortTitle:"Verification code help",systemImageName:"message")
        AppShortcut(intent:ExplainDuckingCodeSetup(),
                    phrases:["How do I set up code suggestions in \(.applicationName)",
                             "Explain code setup in \(.applicationName)"],
                    shortTitle:"Code setup steps",systemImageName:"bell.badge")
    }
}

// This is the containing app's system paste control. No keyboard Full
// Access, clipboard polling or message history is needed for this path.
private struct PasteCodeRow:View {
    let offered:(UUID)->Void
    private struct Review {
        let code:VerificationCode
        let previous:UUID?
    }
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session = UUID()
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var review:Review?
    @State private var problem:LocalizedStringKey?
    @State private var visible = false
    @AccessibilityFocusState(for:.voiceOver) private var reviewing:Bool

    private func reset() {
        session = UUID()
        review = nil
        problem = nil
    }
    private func confirm(_ id:UUID) {
        guard scene == .active, visible, let review, review.code.id == id else { return }
        reset()
        guard review.code.valid(at:Date()) else {
            problem = "Review expired. Paste a current code."
            return
        }
        do {
            let id = try CodeHandoff.offer(review.code.value,destination:.reviewed(review.previous))
            offered(id)
        } catch CodeHandoff.Failure.changed {
            problem = "The pending code changed. Check it before pasting again."
        } catch {
            problem = "Couldn’t offer the code. Unlock your iPhone and try again."
        }
    }

    var body:some View {
        let token = session
        let preview = review?.code.preview
        VStack(alignment:.leading,spacing:8) {
            if let preview, scene == .active {
                HStack {
                    Label("Code \(preview.masked)",systemImage:"clipboard")
                        .font(.headline.monospacedDigit())
                        .accessibilityLabel("Copied code ending in \(preview.ending)")
                        .accessibilityIdentifier("ducking.copiedPreview")
                        .accessibilityFocused($reviewing)
                        .onAppear { reviewing = true }
                    Spacer()
                    if !typeSize.isAccessibilitySize {
                        CodeCountdown(interval:preview.interval)
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            .accessibilityHint("Time left to review this code")
                    }
                    Button { reset() } label: {
                        Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.borderless).accessibilityLabel("Cancel copied code")
                }
                Text(review?.previous == nil
                     ? "Check the last two characters. Continue only if you requested this code."
                     : "Check the last two characters. This will replace the pending code.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Button { confirm(preview.id) } label: {
                    Text("Offer for 60 seconds").frame(maxWidth:.infinity,minHeight:32)
                }
                .buttonStyle(.glassProminent).accessibilityIdentifier("ducking.offerPaste")
                .padding(.vertical,4)
            } else {
                ViewThatFits(in:.horizontal) {
                    HStack {
                        Text("Copied a code?").fixedSize()
                        Spacer(minLength:12)
                        paste(token).fixedSize()
                    }
                    VStack(alignment:.leading,spacing:8) {
                        Text("Copied a code?")
                        paste(token)
                    }
                }
                if let problem {
                    Text(problem).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                        .accessibilityIdentifier("ducking.codePasteProblem")
                }
            }
        }
        .padding(.vertical,4)
        .animation(reduceMotion ? nil : .smooth(duration:0.24),value:preview?.id)
        .task(id:preview?.id) {
            guard let preview else { return }
            await preview.waitForExpiry()
            if !Task.isCancelled && review?.code.id == preview.id {
                reset()
                problem = "Review expired. Paste a current code."
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; reset() }
        .onChange(of:scene) { _,phase in if phase != .active { reset() } }
    }

    private func paste(_ token:UUID) -> some View {
        PasteButton(payloadType:String.self) { values in
            guard token == session, visible, scene == .active, review == nil else { return }
            reset()
            guard values.count == 1, let selected = SharedCodeSelection(text:values[0]) else {
                problem = "Copy one sign-in code with or without its label. Leave out links and other text."
                return
            }
            review = Review(code:selected.code,previous:CodeHandoff.preview()?.id)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).frame(minHeight:44)
        .accessibilityIdentifier("ducking.pasteCode")
        .accessibilityHint("Review one copied sign-in code from Mail or Messages.")
        .id(token)
    }
}

private struct AutoFillGuide:View {
    @State private var active:VerificationCode.Preview?
    @State private var confirmed:UUID?
    @AccessibilityFocusState(for:.voiceOver) private var ready:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settingsFailed = false
    @Environment(\.scenePhase) private var scene
    var body:some View {
        ScrollViewReader { list in
            guide.onChange(of:confirmed) {
                guard confirmed != nil, confirmed == active?.id else { return }
                // A new offer can land above the visible area on a short
                // screen. Move only after a confirmation in this guide.
                withAnimation(reduceMotion ? nil : .smooth(duration:0.28)) {
                    list.scrollTo("activeOffer")
                }
                ready = true
            }
        }
    }
    private var guide:some View {
        List {
            if let active, scene == .active {
                Section {
                    VStack(alignment:.leading,spacing:12) {
                        ViewThatFits(in:.horizontal) {
                            HStack {
                                offerTitle(active).fixedSize()
                                Spacer(minLength:8)
                                countdown(active).fixedSize()
                            }
                            VStack(alignment:.leading,spacing:6) {
                                offerTitle(active)
                                countdown(active)
                            }
                        }
                        Text(active.insertionHint)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    .padding(.vertical,6)
                    .id("activeOffer")
                    Button("Discard code",role:.destructive) {
                        CodeHandoff.discard(active.id)
                        self.active = CodeHandoff.preview()
                    }
                    .accessibilityLabel("Discard code ending in \(active.ending)")
                    .id(active.id)
                } header: {
                    Text("Ready in Ducking")
                }
            }
            Section {
                NavigationLink {
                    CodeAutomationGuide()
                } label: {
                    Label {
                        VStack(alignment:.leading,spacing:3) {
                            Text("Suggest codes in Ducking")
                            Text("Set up once across senders.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical,3)
                    } icon: { Image(systemName:"keyboard") }
                }
                .accessibilityIdentifier("ducking.codeAutomation")
                Button {
                    Task {
                        do { try await ASSettingsHelper.openCredentialProviderAppSettings() }
                        catch { settingsFailed = true }
                    }
                } label: {
                    Label("AutoFill & Passwords",systemImage:"key")
                }.accessibilityIdentifier("ducking.providers")
            }
            Section {
                PasteCodeRow { id in
                    active = CodeHandoff.preview()
                    confirmed = id
                }
                NavigationLink {
                    CodeSharingGuide()
                } label: {
                    Label {
                        VStack(alignment:.leading,spacing:3) {
                            Text("Share a code with Ducking")
                            Text("Try a sample or use the Share Sheet.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical,3)
                    } icon: { Image(systemName:"square.and.arrow.up") }
                }
                .accessibilityIdentifier("ducking.codeGuide")
            } header: {
                Text("From Mail or Messages")
            } footer: {
                Text("Paste one code, with or without its label. No Full Access needed. Ducking can’t read your inbox or password vault.")
            }
            Section("Help") {
                DisclosureGroup("Choose a password manager") {
                    Text("Tap AutoFill & Passwords above. Turn on AutoFill Passwords and Passkeys and choose Passwords, 1Password, Bitwarden or another installed provider. iOS switches keyboards for secure fields.")
                }
                DisclosureGroup("Use Gmail with Apple Mail") {
                    Text("For Apple Mail, open Settings → Apps → Mail → Mail Accounts → Add Account. Choose Google, sign in and turn on Mail.")
                }
                DisclosureGroup("Codes in separate boxes") {
                    Text("Tap the first empty box, then tap the code. If the app accepts only one digit, type the rest. To see a pending offer again after typing, clear all the boxes and tap the first one.")
                }
                DisclosureGroup("Paste directly on the keyboard") {
                    Text("With Full Access, tap Paste above the keys in an empty verification field. A code by itself fills immediately. For a copied line like “Your verification code is 031459”, tap the preview to fill within 60 seconds. Without Full Access, copy just the code and use the field’s Paste menu.")
                }
                DisclosureGroup("Siri & Shortcuts") {
                    siriExample("“Siri, how do I fill a code with Ducking?”",
                                "Hear the steps without leaving the sign-in screen. Keep the code to yourself.")
                    siriExample("“Siri, show Ducking AutoFill help.”",
                                "Open this guide to set up passwords or share a code.")
                    siriExample("“Siri, explain code setup in Ducking.”",
                                "Hear the steps while you stay in Shortcuts.")
                }
            }
        }
        .navigationTitle("AutoFill")
        .animation(reduceMotion ? nil : .smooth(duration:0.25),value:active?.id)
        .alert("Open Settings manually",isPresented:$settingsFailed) {
            Button("OK",role:.cancel) {}
        } message: {
            Text("Go to Settings → General → AutoFill & Passwords.")
        }
        .task(id:scene) {
            guard scene == .active else { active = nil; return }
            let changes = CodeHandoff.changes()
            active = CodeHandoff.preview()
            for await _ in changes {
                guard !Task.isCancelled else { return }
                active = CodeHandoff.preview()
            }
        }
        .task(id:active?.id) {
            guard let active else { return }
            await active.waitForExpiry()
            if !Task.isCancelled { self.active = CodeHandoff.preview() }
        }
    }

    private func siriExample(_ phrase:LocalizedStringKey,_ detail:LocalizedStringKey) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(phrase).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal:false,vertical:true)
        .padding(.vertical,6)
        .accessibilityElement(children:.combine)
    }

    private func offerTitle(_ offer:VerificationCode.Preview) -> some View {
        HStack(spacing:8) {
            Image(systemName:"key.fill").foregroundStyle(.tint)
            Text("Code \(offer.masked)").monospacedDigit()
        }
        .font(.headline)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Code ending in \(offer.ending)")
        .accessibilityIdentifier("ducking.activeCode")
        .accessibilityFocused($ready)
    }

    private func countdown(_ offer:VerificationCode.Preview) -> some View {
        HStack(spacing:4) {
            Image(systemName:"timer").accessibilityHidden(true)
            CodeCountdown(interval:offer.interval)
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        .accessibilityHint("Time left to use this code in Ducking")
    }
}

private struct ShortcutEditorButton:View {
    @Environment(\.openURL) private var openURL
    @State private var unavailable = false

    var body:some View {
        Button {
            guard let url = URL(string:"shortcuts://create-shortcut") else { return }
            openURL(url) { unavailable = !$0 }
        } label: {
            Label("Create in Shortcuts",systemImage:"plus")
                .frame(maxWidth:.infinity,minHeight:44)
        }
        .alert("Couldn’t open Shortcuts",isPresented:$unavailable) {
            Button("OK",role:.cancel) {}
        } message: {
            Text("Check that Apple’s Shortcuts app is installed. Open it and tap + to start.")
        }
    }
}

// These are alternative Shortcuts filters. The app never subscribes to
// notifications or reads an inbox. The user chooses the trigger and input.
private struct CodeAutomationGuide:View {
    private enum Source { case alerts, message, email }
    private enum MailApp:String { case gmail = "Gmail", mail = "Mail" }
    @State private var mailApp:MailApp = .gmail
    @State private var copied = false
    @State private var manual = false
    @State private var source:Source = {
        if #available(iOS 27.0, *) { return .alerts }
        return .message
    }()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Only fixed setup text goes on the clipboard. No example values, inbox
    // content or active offer should ever be included in a generation request.
    private var template:String {
        let trigger:String
        let variable:String
        switch source {
        case .alerts:
            trigger = "Use one Notification automation for Messages and \(mailApp.rawValue). Filter where Message contains “code”."
            variable = "the triggering Notification’s Body"
        case .message:
            trigger = "Use a Message automation from any sender where Message contains “code”."
            variable = "the incoming message’s text"
        case .email:
            trigger = "Use an Email automation from any sender where Subject contains “code”."
            variable = "the incoming email’s Subject"
        }
        return "Create a shortcut in Shortcuts. \(trigger) Run immediately. Use only Ducking’s “Suggest Sign-In Code” action. Set “Message text” to \(variable) as a variable. Run in the background."
    }

    private var templateControls:some View {
        Group {
            if source == .alerts {
                Picker("Mail app",selection:$mailApp) {
                    Text("Gmail").tag(MailApp.gmail)
                    Text("Mail").tag(MailApp.mail)
                }
                .accessibilityIdentifier("ducking.templateMail")
            }
            Text(template)
                .font(.callout)
                .textSelection(.enabled)
                .accessibilityIdentifier("ducking.templateText")
            Button {
                UIPasteboard.general.setItems([["public.utf8-plain-text":template]],options:[.localOnly:true])
                copied = true
            } label: {
                Label(copied ? "Template copied" : "Copy template",systemImage:copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .accessibilityIdentifier("ducking.copyTemplate")
            ShortcutEditorButton().accessibilityIdentifier("ducking.createAutomation")
        }
        .onChange(of:template) { copied = false }
    }

    private var trigger:LocalizedStringKey {
        if #available(iOS 27.0, *) {
            switch source {
            case .alerts: return "In Shortcuts, tap **Editor** if shown. Choose **Automation → Notification**."
            case .message: return "In Shortcuts, tap **Editor** if shown. Choose **Automation → Message**."
            case .email: return "In Shortcuts, tap **Editor** if shown. Choose **Automation → Email**."
            }
        }
        return source == .email ? "Open **Shortcuts → Automation → + → Email**."
                                : "Open **Shortcuts → Automation → + → Message**."
    }

    private var filter:LocalizedStringKey {
        if #available(iOS 27.0, *) {
            switch source {
            case .alerts: return "Choose **Messages**. Tap **+** beside it to add **Mail** or **Gmail** if available."
            case .message: return "Tap the first **Sender** and change it to **Message**. Set **contains** to **code**."
            case .email: return "Tap the first **Sender** and change it to **Subject**. Set **contains** to **code**."
            }
        }
        return source == .email ? "Leave Sender empty. Enter **code** in **Subject Contains**."
                                : "Leave Sender empty. Enter **code** in **Message Contains**."
    }

    private var input:LocalizedStringKey {
        switch source {
        case .alerts: "Tap **Message text → Select Variable → Notification**. Tap the blue **Notification** variable, choose **Body** and save."
        case .message: "For **Message text**, choose the incoming message’s text variable. Save."
        case .email: "For **Message text**, choose the incoming email’s subject or body variable containing the code. Save."
        }
    }

    var body:some View {
        List {
            Section {
                Text(source == .alerts
                     ? "Set up once for all senders. Shortcuts shares matching alert text with Ducking on this iPhone. Only tap a code you requested for the site you’re on."
                     : "Set up once for this source. Any sender can match. Only tap a code you requested for the site you’re on.")
                    .padding(.vertical,4)
                NavigationLink {
                    CodeSharingGuide()
                } label: {
                    Label("Try a sample code",systemImage:"play.circle")
                }
                .accessibilityIdentifier("ducking.automationDemo")
            }
            Section {
                Picker("Trigger",selection:$source) {
                    if #available(iOS 27.0, *) { Text("Alerts").tag(Source.alerts) }
                    Text("Message").tag(Source.message)
                    Text("Email").tag(Source.email)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("ducking.automationSource")
                if #available(iOS 27.0, *) {
                    templateControls
                } else {
                    manualSteps
                }
            } header: {
                if #available(iOS 27.0, *) { Text("Siri & Shortcuts template") }
                else { Text("Set up in Shortcuts") }
            } footer: {
                if #available(iOS 27.0, *) {
                    Text("With Apple Intelligence, paste into Describe a Shortcut or ask Siri on iOS 27.3 or later. Before saving, check the trigger, filter and input variable. Never paste a real code into Siri.")
                } else {
                    Text("For help in Shortcuts, say “Siri, explain code setup in Ducking.”")
                }
            }
            Section {
                if #available(iOS 27.0, *) {
                    DisclosureGroup("Set up manually",isExpanded:$manual) { manualSteps }
                }
                DisclosureGroup("Already set up a sender?") {
                    Text("Edit your existing Message or Email automation. Remove the Sender condition and keep just Message contains code or Subject contains code. Disable duplicate automations.")
                }
                DisclosureGroup("How suggestions work") {
                    Text("Keep your iPhone unlocked. A code can arrive before you tap the field. The suggestion appears only in an empty verification field and expires after 60 seconds. Ducking can’t verify the sender or site. It won’t replace a pending code or send text to AI.")
                }
                DisclosureGroup("No code appeared?") {
                    Text("If iOS shows its keyboard, use the matching suggestion there if available. Next time, try letting the alert arrive before tapping the empty code field.")
                    Text(source == .alerts
                         ? "The filter matches “code” in the alert body. Hidden previews, shortened alerts and subject-only codes can be missed. For Mail, try the Email trigger instead."
                         : "Choose Run Immediately if offered. Check that the filtered text includes “code” and the variable includes the labeled code. Keep Ducking selected in an empty verification field.")
                }
            }
        }
        .navigationTitle("Code suggestions")
        .navigationBarTitleDisplayMode(.inline)
        .animation(reduceMotion ? nil : .smooth(duration:0.2),value:source)
    }

    @ViewBuilder private var manualSteps:some View {
        Label(trigger,systemImage:"1.circle")
        Label(filter,systemImage:"2.circle")
            .accessibilityIdentifier("ducking.automationFilter")
        if source == .alerts {
            Label("Tap **Add Filter**. Change **Title** to **Message** and enter **code** under **contains**.",systemImage:"3.circle")
                .accessibilityIdentifier("ducking.alertFilter")
        }
        Label("Add Ducking’s **Suggest Sign-In Code** action.",systemImage:source == .alerts ? "4.circle" : "3.circle")
        Label(input,systemImage:source == .alerts ? "5.circle" : "4.circle")
            .accessibilityIdentifier("ducking.automationInput")
    }
}

// Reject an incorrect edit before UIKit can keep it behind the boxes.
private struct SampleCodeField:UIViewRepresentable {
    let field:PracticeField
    @Binding var count:Int
    @Binding var active:Bool
    @Binding var mismatch:Bool

    final class Coordinator:NSObject, UITextFieldDelegate {
        let owner:SampleCodeField
        init(_ owner:SampleCodeField) { self.owner = owner }
        func textFieldDidBeginEditing(_ textField:UITextField) { owner.active = true }
        func textFieldDidEndEditing(_ textField:UITextField) { owner.active = false }
        func textFieldShouldReturn(_ textField:UITextField) -> Bool {
            textField.resignFirstResponder()
            return false
        }
        func textField(_ textField:UITextField, shouldChangeCharactersInRanges ranges:[NSValue],
                       replacementString string:String) -> Bool {
            let sample = PracticeField.example.value
            let previous = textField.text ?? ""
            guard ranges.count == 1, string.utf8.count <= sample.utf8.count,
                  let range = Range(ranges[0].rangeValue,in:previous) else { return false }
            let next = previous.replacingCharacters(in:range,with:string)
            owner.mismatch = !sample.hasPrefix(next)
            guard !owner.mismatch else { return false }
            owner.count = next.count
            if next == sample { owner.active = false }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context:Context) -> UITextField {
        let view = UITextField()
        view.delegate = context.coordinator
        view.textContentType = UITextContentType(rawValue:field.identifier)
        view.keyboardType = .numberPad
        view.autocorrectionType = .no
        view.textColor = .clear
        view.tintColor = .clear
        view.accessibilityLabel = "Practice with sample code 031 459"
        view.accessibilityIdentifier = "ducking.sampleBoxes"
        return view
    }
    func updateUIView(_ view:UITextField,context:Context) {
        let sample = PracticeField.example.value
        let prefix = String(sample.prefix(count))
        if view.text != prefix { view.text = prefix }
        if !active && view.isFirstResponder { view.resignFirstResponder() }
        view.isEnabled = count < sample.count
    }
}

// This exercise accepts only a prefix of the fixed sample. Never mark it
// as a real code receiver or put its contents in the handoff store.
private struct CodeSharingGuide:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reviewText = false
    @State private var field = PracticeField()
    @State private var visibility:PracticeField.Observation?
    @State private var replay:PracticeField.Observation?
    @State private var selected = false
    @State private var count = 0
    @State private var mismatch = false
    @State private var practicing = false
    private let example = PracticeField.example
    private var filled:Bool { count == example.value.count }

    private func finishSample() {
        practicing = false
        mismatch = false
        count = example.value.count
    }

    private var sampleHint:LocalizedStringKey {
        if filled { return "Sample filled. Your real codes stay separate." }
        if !practicing { return "Tap the boxes to practice on your keyboard, or tap the sample above." }
        if mismatch { return "Use only the sample digits 031 459." }
        return selected ? "Tap 031459 above Ducking or type the sample." :
            "Hold the globe to choose Ducking, or type the sample."
    }

    private var sample:some View {
        VStack(spacing:16) {
            Text("Sample code 031 459").font(.headline.monospacedDigit())
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            SampleCodeField(field:field,count:$count,active:$practicing,mismatch:$mismatch)
            .frame(height:52)
            .overlay {
                HStack(spacing:6) {
                    ForEach(Array(example.value.enumerated()),id:\.offset) { i,digit in
                        ZStack {
                            RoundedRectangle(cornerRadius:10,style:.continuous).fill(.quaternary)
                            if practicing && i == count {
                                RoundedRectangle(cornerRadius:10,style:.continuous)
                                    .stroke(Color.accentColor,lineWidth:2)
                            }
                            if i < count {
                                Text(String(digit)).font(.title2.monospacedDigit().weight(.medium))
                                    .lineLimit(1).minimumScaleFactor(0.5)
                                    .transition(reduceMotion ? .identity : .scale(scale:0.86).combined(with:.opacity))
                            }
                        }
                        .frame(maxWidth:46,maxHeight:48)
                        .animation(reduceMotion ? nil : .snappy(duration:0.23).delay(filled ? Double(i)*0.032 : 0),value:count)
                    }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            Button {
                if practicing { practicing = false; count = 0; mismatch = false }
                else if filled { count = 0 }
                else { finishSample() }
            } label: {
                if practicing {
                    Label("Close keyboard",systemImage:"keyboard.chevron.compact.down")
                } else if filled {
                    Label("Try again",systemImage:"arrow.counterclockwise")
                } else {
                    Text(verbatim:example.value).monospacedDigit()
                }
            }
            .buttonStyle(.glass).controlSize(.large)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityLabel(practicing ? "Close keyboard" : filled ? "Sample filled. Try again" : "Fill sample code ending in 59")
            .accessibilityIdentifier("ducking.codeDemo")
            Text(sampleHint)
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(nil)
                .fixedSize(horizontal:false,vertical:true)
                .accessibilityIdentifier("ducking.codeHint")
        }
        .frame(maxWidth:.infinity).padding(.vertical,8)
        .onAppear {
            visibility = PracticeField.Observation(field) { selected = $0 }
            replay = PracticeField.Observation(replay:field) {
                if practicing && selected { finishSample() }
            }
        }
        .onDisappear {
            visibility = nil
            replay = nil
            selected = false
        }
    }

    var body:some View {
        ScrollViewReader { list in
            instructions
                .onChange(of:reviewText) {
                    withAnimation(reduceMotion ? nil : .smooth(duration:0.28)) {
                        list.scrollTo("shortcutPicker",anchor:.top)
                    }
                }
        }
        .navigationTitle("Share a code")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var instructions:some View {
        List {
            Section { sample }
            Section {
                Label("Select the code, with or without its label, and tap Share.",systemImage:"1.circle")
                Label("Choose Offer Code in Ducking. Check the ending and tap Offer for 60 seconds.",systemImage:"2.circle")
                Label("Return to the sign-in screen. Tap the empty field, then the code above Ducking.",systemImage:"3.circle")
            } header: {
                Text("Share selected text")
            } footer: {
                Text("Ducking checks the selection on your iPhone. Only the confirmed code goes into Keychain, for one use. It expires after 60 seconds. Check the site before filling.")
            }
            Section {
                Picker("Shortcut input",selection:$reviewText) {
                    Text("Code only").tag(false)
                    Text("Labeled text").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("ducking.shortcutInput")
                .id("shortcutPicker")
                VStack(alignment:.leading,spacing:6) {
                    Text(reviewText ? "Review Verification Text" : "Offer Verification Code")
                        .font(.headline)
                        .accessibilityIdentifier("ducking.shortcutAction")
                    Text(verbatim:reviewText ? "Your verification code is 031459" : "031459")
                        .monospacedDigit().foregroundStyle(.secondary)
                    Text(reviewText
                        ? "Include the label, even if the code is on the next line. Leave out links. Check the last two characters before you continue."
                        : "Select just the code. Running the shortcut makes it available in Ducking immediately.")
                        .font(.subheadline)
                }
                .fixedSize(horizontal:false,vertical:true)
                .padding(.vertical,4)
                .contentTransition(.opacity)
                Label("Tap Editor if it appears. Search for Ducking and add the action shown above.",systemImage:"1.circle")
                Label("Tap the info button at the bottom. Turn on Show in Share Sheet and tap the checkmark.",systemImage:"2.circle")
                Label("Tap the input types after Receive. Tap Clear, turn on Text and confirm.",systemImage:"3.circle")
                Label(reviewText
                    ? "Expand the action, hold Verification text and choose Shortcut Input. Go back to save."
                    : "Hold Code and choose Shortcut Input. Go back to save.",systemImage:"4.circle")
                ShortcutEditorButton().accessibilityIdentifier("ducking.createCodeShortcut")
            } header: {
                Text("Optional shortcut")
            } footer: {
                Text("Use Shortcut Input so the shortcut doesn’t save a real code in its steps. Never dictate codes to Siri.")
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration:0.22),value:reviewText)
    }
}
