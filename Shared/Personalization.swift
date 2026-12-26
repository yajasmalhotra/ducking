import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import ContactsUI
#endif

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
    private var calibration:some View {
        CalibrationView { profile in
            calibrating = false
            update { $0.calibrate(profile) }
        }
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
                }
                #if os(iOS)
                Section {
                    Toggle("Keyboard sounds",isOn:binding(\.keyboardSounds))
                    Toggle("Haptic feedback",isOn:binding(\.haptics))
                    if settings.haptics {
                        KeyIntensity(percent:binding(\.hapticStrength))
                        Toggle("Faint swipe haptics",isOn:binding(\.swipeHaptics))
                        Toggle("Cursor haptics",isOn:binding(\.cursorHaptics))
                    }
                } header: {
                    Text("Sounds & Haptics")
                } footer: {
                    Text("Hold Space and slide for a tick per character. Sounds and haptics also depend on your iPhone’s Keyboard Feedback settings.").foregroundStyle(Color.duckingDetail)
                }
                #endif
                Section("Keyboard tools") {
                    NavigationLink {
                        SnippetList(settings:settings,save:{ next in update { $0 = next } })
                    } label: {
                        Label("Saved snippets",systemImage:"text.badge.plus")
                    }
                    NavigationLink {
                        AppleImportView(settings:settings,save:{ next in update { $0 = next } })
                    } label: {
                        Label("Import from Apple",systemImage:"square.and.arrow.down")
                    }
                    #if os(iOS)
                    Toggle(isOn:binding(\.suggestRecentPaste)) {
                        Text("Suggest recent pastes")
                        Text("With Full Access, show a shortcut for copied links and text, or a paste tip for images. Contents stay hidden.")
                            .font(.footnote).foregroundStyle(Color.duckingDetail)
                    }
                    NavigationLink {
                        WritingTools(settings:settings,save:{ next in update { $0 = next } })
                    } label: {
                        Label("Writing & shortcuts",systemImage:"textformat")
                    }
                    NavigationLink {
                        AgentSettings()
                    } label: {
                        Label("AI agent",systemImage:"bubble.left.and.text.bubble.right")
                    }
                    NavigationLink {
                        GIFSettings(key:binding(\.giphyKey))
                    } label: {
                        Label("GIFs",systemImage:"photo.on.rectangle")
                    }
                    #endif
                }
                Section("Appearance") {
                    NavigationLink {
                        KeyboardColorSettings(colors:binding(\.colors))
                    } label: {
                        Label("Keyboard colors",systemImage:"paintpalette")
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
                    .accessibilityIdentifier("ducking.swipeSensitivity")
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
                    Text("Choose Low if taps turn into swipes. Delete delay controls how long you hold before deletion repeats. Reopen the keyboard to apply changes.").foregroundStyle(Color.duckingDetail)
                }
                Section {
                    Toggle("Limit swipes to common words",isOn:binding(\.preferCommon))
                    Toggle("Learn from normal typing",isOn:binding(\.learnFromTyping))
                    Toggle("Learn from swipe corrections",isOn:binding(\.learnSwipes))
                } header: {
                    Text("Swipe predictions").foregroundStyle(Color.duckingDetail)
                } footer: {
                    Text("Common words include slang and your dictionary. Teach Ducking by picking a suggestion or retyping a swipe. Hold 123 to reset learning.").foregroundStyle(Color.duckingDetail)
                }
                Section {
                    Button { calibrating = true } label: {
                        Label(settings.calibration == nil ? "Calibrate touch" : "Recalibrate touch",systemImage:"hand.tap")
                    }.accessibilityIdentifier("ducking.calibrate")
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
            #if os(iOS)
            .fullScreenCover(isPresented:$calibrating) { calibration }
            #else
            .sheet(isPresented:$calibrating) { calibration }
            #endif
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
private struct WritingTools:View {
    @State var settings:Preferences
    let save:(Preferences)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var command = ""
    @State private var key = ""
    @State private var link = ""
    private let languages = ["Arabic","Chinese","Dutch","English","French","German","Hindi","Italian","Japanese","Korean","Portuguese","Spanish","Turkish","Ukrainian"]
    private func list(_ title:String,_ hint:String,_ draft:Binding<String>,
                      _ path:WritableKeyPath<Preferences,[String]?>,_ limit:Int) -> some View {
        let value = draft.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let items = settings[keyPath:path] ?? []
        return Section {
            ForEach(items,id:\.self) { item in
                HStack {
                    Text(verbatim:item).frame(maxWidth:.infinity,alignment:.leading)
                    Button(role:.destructive) {
                        settings[keyPath:path] = items.filter { $0 != item }
                    } label: { Image(systemName:"minus.circle").frame(width:44,height:44) }
                        .buttonStyle(.borderless).accessibilityLabel("Remove "+item)
                }
            }
            HStack {
                TextField(hint,text:draft,axis:.vertical).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Add") {
                    settings[keyPath:path] = items+[value]
                    draft.wrappedValue = ""
                }.disabled(value.isEmpty || value.count > limit || items.contains(value) || items.count >= 8 ||
                    (path == \Preferences.quicklinks && ToolLink.make(value,query:"test") == nil))
            }
        } header: { Text(title) }
    }
    var body:some View {
        Form {
            Section {
                TextField("Keep my lowercase, slang and acronyms",text:Binding(
                    get:{settings.writingStyle ?? ""},set:{settings.writingStyle = String($0.prefix(80))}),axis:.vertical)
                    .textInputAutocapitalization(.never)
            } header: { Text("My writing style") } footer: {
                Text("Up to 80 characters. Sent with provider edits except translation. Leave out private details.")
            }
            Section("Translation") {
                Picker("From",selection:Binding(get:{settings.translateFrom ?? "Detect"},set:{ settings.translateFrom = $0 })) {
                    ForEach(["Detect"]+languages,id:\.self) { Text($0) }
                }
                Picker("To",selection:Binding(get:{settings.translateTo ?? "English"},set:{ settings.translateTo = $0 })) {
                    ForEach(languages,id:\.self) { Text($0) }
                }
            }
            list("Writing commands","Make a short Slack update",$command,\.writingCommands,100)
            list("Custom keys","Text or a symbol",$key,\.customKeys,24)
            list("Quicklinks","https://example.org/search?q={query}",$link,\.quicklinks,256)
            Text("Use HTTPS links. Add {query} to fill in a search term. Find links and keys in Search tools.").font(.footnote)
        }
        .navigationTitle("Writing & shortcuts").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") { if save(settings) { dismiss() } }
                .disabled(!command.isEmpty || !key.isEmpty || !link.isEmpty || settings.translateFrom == (settings.translateTo ?? "English"))
        }
    }
}

struct AgentSettings:View {
    @State private var provider = AgentProvider.openAI
    @State private var accounts = AgentAccounts()
    @State private var address = ""
    @State private var model = AgentProvider.openAI.defaultModel
    @State private var key = ""
    @State private var failure:String?
    @State private var deleting = false
    @FocusState private var editing:Bool

    private var custom:Bool { provider == .custom }
    private var saved:AgentConnection? { accounts[provider] }
    private var keyPage:URL? {
        switch provider {
        case .openAI: URL(string:"https://platform.openai.com/api-keys")
        case .claude: URL(string:"https://platform.claude.com/keys/api-keys")
        case .gemini: URL(string:"https://aistudio.google.com/apikey")
        case .custom: nil
        }
    }

    private func select(_ next:AgentProvider) {
        key = ""
        editing = false
        provider = next
        model = accounts[next]?.model ?? next.defaultModel
        address = next == .custom ? accounts[next]?.endpoint.absoluteString ?? "" : ""
        failure = nil
    }

    private func update(_ edit:(inout AgentAccounts) throws -> Void) {
        do {
            var current = try AgentVault.load()
            guard current == accounts else { throw AgentConnection.Failure.changed }
            try edit(&current)
            try AgentVault.save(current)
            accounts = current
            select(provider)
        } catch { failure = (error as? AgentConnection.Failure ?? .storage).localizedDescription }
    }

    var body:some View {
        Form {
            Section {
                Picker("Provider",selection:Binding(get:{ provider },set:select)) {
                    ForEach(AgentProvider.allCases,id:\.self) { option in
                        Text(option.name).tag(option)
                    }
                }
                .accessibilityIdentifier("agentProvider")
                if custom {
                    TextField("HTTPS Chat Completions URL",text:$address)
                        .keyboardType(.URL).accessibilityIdentifier("agentURL")
                        .onChange(of:address) { _,_ in key = "" }
                }
                LabeledContent("Model") {
                    TextField(custom ? "Model or agent ID" : "Model ID",text:$model)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("agentModel")
                }
                SecureField(saved == nil ? "API key" : "New API key",text:$key)
                    .textContentType(.password).accessibilityIdentifier("agentKey")
                    .focused($editing)
                    .submitLabel(.done)
                Button(saved == nil ? "Save connection" : "Replace connection") {
                    update { accounts in
                        try accounts.save(AgentConnection(provider:provider,model:model,token:key,custom:address))
                    }
                }
                .disabled(key.isEmpty || model.isEmpty || (custom && address.isEmpty))
            } footer: {
                if custom {
                    Text("Enter the full HTTPS endpoint. Use a trusted agent with a restricted key. Saving makes this the default for Ask.")
                } else {
                    Text("Ask sends requests directly to \(provider.host). Saving makes \(provider.name) the default. Ducking is free. Your API provider may charge for requests.")
                }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            if let failure { Text(failure).foregroundStyle(.red) }
            if let saved {
                Section {
                    LabeledContent("Saved",value:saved.endpoint.host ?? provider.name)
                    if accounts.preferred == provider {
                        Label("Default for Ask",systemImage:"checkmark.circle.fill").foregroundStyle(.secondary)
                            .accessibilityIdentifier("agentDefault")
                    } else {
                        Button("Use for Ask") { update { try $0.choose(provider) } }
                    }
                    Button("Remove connection",role:.destructive) { deleting = true }
                        .confirmationDialog("Remove this key from Ducking?",isPresented:$deleting) {
                            Button("Remove key",role:.destructive) { update { $0.remove(provider) } }
                        }
                } footer: {
                    Text("Keys stay in this device’s Keychain. Saving makes no network request. To change models, enter your key again.")
                }
            }
            Section {
                if let keyPage {
                    Link(destination:keyPage) {
                        Label("\(provider.name) API keys",systemImage:"arrow.up.right.square")
                    }
                }
                if let saved, let url = URL(string:UIApplication.openSettingsURLString) {
                    Link(destination:url) {
                        Label("Open Ducking Settings",systemImage:"gear")
                    }
                    Text("For \(saved.provider.name), choose Keyboards and turn on Allow Full Access. At the end of a short sentence or with text selected, tap Keyboard tools → Write.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                DisclosureGroup("Use Ask on the keyboard") {
                    Text("Enable Full Access to contact your provider. Open Keyboard tools → Ask, or choose Ask a question instead in Write. To switch providers for one question, tap the arrows beside the provider.")
                    Text("Finish sentence works on your iPhone without a key or Full Access. With no active provider, supported devices also offer edits with Apple Intelligence.")
                }
                DisclosureGroup("What gets sent?") {
                    Text("Ask sends your question. A provider action sends the sentence, selection or pasted text shown in the preview, the instructions and any applicable writing style. Edits labeled “On device” stay on your device. An API key alone gives no access to mail or messages. A connected agent may use its own tools when you submit.")
                }
            } footer: {
                Text("Use a dedicated API key with a spending limit. A chat subscription is separate from API access.")
            }
        }
        .navigationTitle("AI agent").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            do {
                accounts = try AgentVault.load()
                select(accounts.preferred ?? accounts.saved.first?.provider ?? .openAI)
            } catch { failure = AgentConnection.Failure.storage.localizedDescription }
        }
    }
}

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
                Toggle("Adaptive tap areas",isOn:$areas.adaptiveKeys)
            } footer: {
                Text("Ducking gives letters more room near shared edges based on where you tap and what you usually type next. The letters stay in place.").foregroundStyle(Color.duckingDetail)
            }
            Section {
                AreaSlider(title:"Side margins",value:$areas.edgeReach) { "\($0)% active" }
            } footer: {
                Text("At 100%, taps all the way to the screen edges type Q, P, A or L. Lower this to ignore part of each margin, starting at the screen edge.").foregroundStyle(Color.duckingDetail)
            }
            Section {
                AreaSlider(title:"Between letters",value:$areas.leftShare) { "\($0)% left · \(100-$0)% right" }
                AreaSlider(title:"Between rows",value:$areas.upperShare) { "\($0)% upper · \(100-$0)% lower" }
            } footer: {
                Text("At 50%, shared edges can adapt. Choose another split to fix that gap, or turn off Adaptive tap areas for fixed boundaries everywhere.").foregroundStyle(Color.duckingDetail)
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

// First launch and recalibration use the same prompt and key geometry.
// Keep the target pinned above the keys even at maximum Dynamic Type.
struct CalibrationExercise: View {
    @Binding var session: Calibration
    let welcome: Bool
    let exit: () -> Void
    var complete: () -> Void = {}
    var restart:(()->Void)? = nil
    @StateObject private var keyboard = Typing(url:nil,defaults:nil)
    @State private var retry = false
    @State private var showMark = false
    @Namespace private var cursor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSize
    private var landscape:Bool { verticalSize == .compact }
    #else
    private var landscape:Bool { false }
    #endif

    private func mark(_ size:CGFloat) -> some View {
        Image("WelcomeMark").resizable().frame(width:size,height:size)
            .clipShape(RoundedRectangle(cornerRadius:size*0.225,style:.continuous))
            .accessibilityHidden(true)
    }

    private var promptLine:some View {
        // Adjacent words keep their identities as the next one moves to
        // the center. Leave the full width to the target at larger sizes.
        let current = session.currentPrompt.index
        return HStack(spacing:10) {
            ForEach((current-1)...(current+1),id:\.self) { index in
                Group {
                    if index == current {
                        word
                    } else {
                        Text(Calibration.prompts.indices.contains(index) ? Calibration.prompts[index] : "")
                            .font(.system(.title3,design:.rounded,weight:.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth:.infinity)
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .frame(maxWidth:380)
        .animation(reduceMotion ? nil : .smooth(duration:0.2),value:current)
    }

    private var word:some View {
        let prompt = session.currentPrompt
        let nudge = retry && !reduceMotion
        return HStack(spacing:2) {
            ForEach(Array(prompt.word.enumerated()),id:\.offset) { i,letter in
                Text(String(letter))
                    .foregroundStyle(i == prompt.offset ? Color.accentColor : i < prompt.offset ? Color.secondary : Color.primary)
                    .overlay(alignment:.bottom) {
                        if i == prompt.offset {
                            Capsule().fill(Color.accentColor).frame(height:3)
                                .matchedGeometryEffect(id:prompt.index,in:cursor)
                        }
                    }
            }
        }
        .font(.system(.largeTitle,design:.rounded,weight:.semibold))
        .lineLimit(1).minimumScaleFactor(0.55)
        .animation(reduceMotion ? nil : .snappy(duration:0.16),value:session.count)
        // A second miss leaves the same "Try again" text on screen. Nudge
        // the prompt on each miss, keeping the keys completely stationary.
        .keyframeAnimator(initialValue:CGFloat.zero,trigger:session.retries) { content, x in
            content.offset(x:nudge ? x : 0)
        } keyframes: { _ in
            CubicKeyframe(-4,duration:0.055)
            CubicKeyframe(3,duration:0.08)
            CubicKeyframe(0,duration:0.07)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityIdentifier("ducking.word")
        .accessibilityLabel("\(prompt.word), next letter \(String(session.target ?? " "))")
    }

    private var progress:some View {
        VStack(spacing:10) {
            ProgressView(value:Double(session.count),total:Double(Calibration.text.count))
                .animation(reduceMotion ? nil : .smooth(duration:0.16),value:session.count)
                .accessibilityHidden(true)
            let count = "\(session.count) of \(Calibration.text.count)"
            let again = "Try \(String(session.target ?? " ").uppercased()) again"
            Text(retry ? again : typeSize.isAccessibilitySize ? count : count + " letters")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(retry ? Color.primary : Color.duckingDetail)
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(reduceMotion || retry ? .identity : .numericText(value:Double(session.count)))
                .animation(reduceMotion ? nil : .snappy(duration:0.16),value:session.count)
                .accessibilityLabel(retry ? again : count + " letters")
                .accessibilityIdentifier("ducking.progress")
        }.frame(maxWidth:264)
    }

    private var exitButton:some View {
        Button(action:exit) {
            Text(welcome ? (typeSize.isAccessibilitySize || landscape ? "Skip" : "Skip calibration") : "Cancel")
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }
        .accessibilityLabel(welcome ? "Skip calibration" : "Cancel")
        .accessibilityIdentifier(welcome ? "ducking.skipCalibration" : "ducking.cancelCalibration")
    }

    @ViewBuilder private var restartButton:some View {
        if let restart {
            Button {
                retry = false
                restart()
            } label: {
                Label("Start over",systemImage:"arrow.counterclockwise")
                    .labelStyle(.iconOnly).frame(width:44,height:44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("ducking.restartCalibration")
        }
    }

    private func portrait(compact:Bool) -> some View {
        VStack(spacing:0) {
            HStack {
                if welcome && compact && restart == nil { mark(38) }
                restartButton
                Spacer()
                exitButton
            }
            Spacer(minLength:8)
            ViewThatFits(in:.vertical) {
                VStack(spacing:10) {
                    if welcome && !compact {
                        mark(82)
                            .scaleEffect(showMark || reduceMotion ? 1 : 0.9)
                            .onAppear {
                                withAnimation(reduceMotion ? nil : .spring(duration:0.46,bounce:0.22)) { showMark = true }
                            }
                            .padding(.bottom,12)
                    }
                    Text(restart != nil ? "Continue calibration" : welcome ? "Welcome to Ducking" : "Calibrate touch")
                        .font(compact ? .title.bold() : .largeTitle.bold())
                        .minimumScaleFactor(0.84).accessibilityAddTraits(.isHeader)
                    Text("Tap the highlighted keys as you type. Ducking learns where your thumbs land.")
                        .font(.body).foregroundStyle(Color.duckingDetail)
                        .frame(maxWidth:338)
                        .accessibilityIdentifier("ducking.calibrationHelp")
                }.fixedSize(horizontal:false,vertical:true)
                // Two lines fit between the toolbar and prompt on a
                // home-button iPhone, including at the largest text size.
                Text("Tap each highlighted key.")
                    .font(.headline).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .fixedSize(horizontal:false,vertical:true)
                    .accessibilityIdentifier("ducking.calibrationHelp")
                // The strip directly above the keys always names the next tap.
                Color.clear.frame(height:0)
            }
            Spacer(minLength:12)
            if typeSize > .large { word } else { promptLine }
            progress.padding(.top,compact ? 12 : 20)
            Spacer(minLength:16)
        }
        .multilineTextAlignment(.center).padding(.horizontal,22)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    static func placement(in bounds:GeometryProxy,landscape:Bool) -> CalibrationPlacement {
        let safe = bounds.safeAreaInsets
        var divided = false
        #if os(iOS) && compiler(>=6.4)
        if #available(iOS 27.1,*) {
            // A fully open inner screen still hosts the wider keyboard.
            divided = !bounds.reservedRegions(kind:.division,options:.includeInactive).isEmpty
        }
        #endif
        return CalibrationPlacement(safeWidth:bounds.size.width,safeHeight:bounds.size.height,
                                    top:safe.top,leading:safe.leading,trailing:safe.trailing,bottom:safe.bottom,
                                    compact:landscape,hasDivision:divided)
    }

    var body:some View {
        GeometryReader { bounds in
            let layout = Self.placement(in:bounds,landscape:landscape)
            let height = SuggestionBar.keyboardHeight(compact:landscape,width:layout.width)
            VStack(spacing:0) {
                if landscape {
                    HStack(spacing:restart == nil ? 24 : 12) {
                        restartButton
                        word
                        progress
                        exitButton
                    }.padding(.horizontal,24).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    portrait(compact:bounds.size.height < 720 || typeSize.isAccessibilitySize)
                }
                Board(typing:keyboard,switcher:layout.inlineGlobe ? AnyView(Image(systemName:"globe").font(.system(size:21))) : nil,
                      target:session.target,calibrationTap:{ point,time in
                    let before = session.count
                    session.accept(point,now:time)
                    retry = before == session.count
                    if session.finished { complete() }
                },calibrationUndo:session.canUndo ? undo : nil,calibrationFooter:layout.footer)
                .frame(width:layout.width,height:height+layout.footer)
                .padding(.leading,layout.leading).padding(.trailing,layout.trailing)
                .padding(.bottom,layout.bottom)
            }
            .onChange(of:layout) { session.breakSequence() }
        }
        .onChange(of:landscape) { session.breakSequence() }
        .onAppear {
            keyboard.capitalize = false
            keyboard.apply(.load())
        }
    }

    private func undo() {
        session.undo()
        retry = false
    }
}

private struct CalibrationView: View {
    let apply: (TouchProfile)->Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session = Calibration()

    var body:some View {
        Group {
            if session.finished {
                NavigationStack {
                    ScrollView {
                        VStack(spacing:18) {
                            Image(systemName:"checkmark.circle.fill")
                                .font(.system(size:56)).foregroundStyle(.green)
                                .accessibilityHidden(true)
                            Text("Calibration complete").font(.title.bold())
                            Text("Save these touch offsets and keep adapting as you type.")
                                .foregroundStyle(Color.duckingDetail)
                            Button("Apply calibration") { apply(session.profile) }
                                .buttonStyle(.glassProminent).controlSize(.large)
                            Button("Start over") { session = Calibration() }
                                .frame(minHeight:44)
                        }.multilineTextAlignment(.center).padding(24)
                    }
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
                }
            } else {
                CalibrationExercise(session:$session,welcome:false,exit:{ dismiss() })
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration:0.28),value:session.finished)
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
    @FocusState private var composing:Bool
    private var issue:String? {
        let value = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.utf8.count > 1024 { return "Shorten this snippet to 1,024 bytes." }
        if value != editing && settings.snippets.contains(value) { return "This snippet is already saved." }
        if editing == nil && settings.snippets.count >= Preferences.snippetLimit {
            return "Remove a snippet before adding another."
        }
        return nil
    }
    private var pending: Preferences? {
        var next = settings
        return next.saveSnippet(draft,replacing:editing) ? next : nil
    }
    private func write(_ next:Preferences) {
        guard save(next) else { failed = true; return }
        settings = next
        composing = false
        editing = nil
        draft = ""
    }
    var body: some View {
        List {
            Section {
                TextField("Text to insert",text:$draft,axis:.vertical)
                    .lineLimit(2...6).autocorrectionDisabled()
                    .focused($composing).accessibilityIdentifier("snippetDraft")
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                Button(editing == nil ? "Save snippet" : "Save changes") {
                    if let pending { write(pending) }
                }.disabled(pending == nil)
                if editing != nil {
                    Button("Cancel edit") { composing = false; editing = nil; draft = "" }
                }
            } header: {
                HStack {
                    Text(editing == nil ? "New snippet" : "Edit snippet")
                    Spacer()
                    Text("\(settings.snippets.count) of \(Preferences.snippetLimit) saved").monospacedDigit()
                }
            } footer: {
                if let issue { Text(issue).foregroundStyle(.red) }
                Text("Reopen the keyboard. Type / and the first letters of a snippet, then tap a match. Find all snippets in Keyboard tools. Keep passwords and codes in your password manager.").foregroundStyle(Color.duckingDetail)
            }
            if !settings.snippets.isEmpty {
                Section("Saved snippets") {
                    ForEach(settings.snippets,id:\.self) { text in
                        HStack {
                            Button { editing = text; draft = text; composing = true } label: {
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


#if os(iOS)
// The system picker grants only the selection and doesn't require
// Contacts access. Discard the contact records before presenting review.
private struct NamePicker: UIViewControllerRepresentable {
    let picking: Bool
    let finish: ([AppleEntry]?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    // Contacts dismisses its own controller. Hosting it inside another
    // SwiftUI sheet can dismiss the entire Personalize flow on selection.
    func makeUIViewController(context:Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ presenter:UIViewController,context:Context) {
        let coordinator = context.coordinator
        coordinator.finish = finish
        guard picking, coordinator.active == nil, presenter.view.window != nil else { return }
        let picker = CNContactPickerViewController()
        picker.delegate = coordinator
        coordinator.active = picker
        presenter.present(picker,animated:true)
        picker.presentationController?.delegate = coordinator
    }

    final class Coordinator: NSObject, CNContactPickerDelegate, UIAdaptivePresentationControllerDelegate {
        weak var active: CNContactPickerViewController?
        func presentationControllerDidDismiss(_ presentationController:UIPresentationController) { finish(nil) }
        var finish: ([AppleEntry]?) -> Void
        init(_ finish:@escaping ([AppleEntry]?) -> Void) { self.finish = finish }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { finish(nil) }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts:[CNContact]) {
            finish(contacts.flatMap { c in
                AppleEntry.names([c.isKeyAvailable(CNContactGivenNameKey) ? c.givenName : "",
                                  c.isKeyAvailable(CNContactMiddleNameKey) ? c.middleName : "",
                                  c.isKeyAvailable(CNContactFamilyNameKey) ? c.familyName : "",
                                  c.isKeyAvailable(CNContactNicknameKey) ? c.nickname : ""])
            })
        }
    }
}
#endif

private struct AppleImportView: View {
    @State var settings: Preferences
    let save: (Preferences) -> Bool
    @State private var picking = false
    @State private var choosingFile = false
    @State private var reading = false
    @State private var pending = [AppleEntry]()
    @State private var selected = Set<String>()
    @State private var notice: String?
    @State private var clearing = false

    private func persist(_ edit:(inout Preferences)->Void) {
        var next = settings
        edit(&next)
        if save(next) { settings = next }
        else { notice = "Couldn’t save changes on this device." }
    }
    private func review(_ items:[AppleEntry]) {
        let entries = AppleEntry.newEntries(items,for:settings)
        pending = entries
        selected = Set(entries.prefix(remaining).map(\.id))
        notice = entries.isEmpty ? "No new supported entries. Duplicates and conflicting shortcuts are skipped." : nil
    }
    private var remaining:Int { AppleEntry.limit - settings.imported.count }

    private func read(_ url:URL) {
        reading = true
        Task {
            defer { reading = false }
            do {
                let entries = try await Task.detached(priority:.userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom:url)
                    defer { try? file.close() }
                    let data = try file.read(upToCount:AppleEntry.maxBytes+1) ?? Data()
                    return try AppleEntry.replacements(data)
                }.value
                review(entries)
            } catch { notice = "Choose an Apple text replacement .plist file up to 2 MB." }
        }
    }
    private func entry(_ item:AppleEntry) -> some View {
        VStack(alignment:.leading,spacing:3) {
            if !item.shortcut.isEmpty { Text(verbatim:item.shortcut).font(.headline) }
            Text(verbatim:item.text).foregroundStyle(item.shortcut.isEmpty ? Color.primary : Color.duckingDetail)
        }
    }
    var body: some View {
        List {
            #if os(iOS)
            Section {
                Toggle("Use iOS vocabulary",isOn:Binding(get:{ settings.useAppleSuggestions },
                    set:{ value in persist { $0.useAppleSuggestions = value } }))
            } footer: {
                Text("Use available names, spellings and text replacements while the keyboard is open. Full Access isn’t needed. iOS keeps your typing and swipe history private.")
            }
            #endif
            if pending.isEmpty {
                Section {
                    #if os(iOS)
                    Button { picking = true } label: {
                        Label("Choose contact names",systemImage:"person.crop.circle")
                    }
                    #endif
                    Button { choosingFile = true } label: {
                        Label("Choose text replacements",systemImage:"doc")
                    }
                    if reading { ProgressView("Reading replacements…") }
                } header: {
                    Text("Save on this device")
                } footer: {
                    Text("Review entries before saving. To export from a synced Mac, open System Settings → Keyboard → Text Replacements. Drag selected rows into iCloud Drive and choose the .plist file here.")
                }
                .disabled(reading || remaining <= 0)
            }
            if let notice { Text(notice).foregroundStyle(Color.duckingDetail) }
            if !pending.isEmpty {
                Section {
                    Button(selected.count == 1 ? "Import 1 entry" : "Import \(selected.count) entries") {
                        let chosen = pending.filter { selected.contains($0.id) }
                        let before = settings.imported.count
                        persist { $0.imported += chosen }
                        if settings.imported.count > before {
                            notice = chosen.count == 1 ? "Saved 1 entry. Reopen the keyboard to use it." :
                                "Saved \(chosen.count) entries. Reopen the keyboard to use them."
                            pending = []
                            selected = []
                        }
                    }
                    .disabled(selected.isEmpty)
                    Button(selected.isEmpty ? "Select all" : "Deselect all") {
                        selected = selected.isEmpty ? Set(pending.prefix(remaining).map(\.id)) : []
                    }
                    Button("Cancel",role:.cancel) { pending = []; selected = [] }
                } header: {
                    Text("Review \(pending.count) new entries")
                } footer: {
                    Text("Only checked entries are saved. \(remaining) slots available. Skip passwords, codes and other sensitive information.")
                }
                Section {
                    ForEach(pending) { item in
                        Button {
                            if selected.contains(item.id) { selected.remove(item.id) }
                            else if selected.count < remaining { selected.insert(item.id) }
                        } label: {
                            HStack {
                                entry(item)
                                Spacer()
                                Image(systemName:selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(item.id) ? Color.accentColor : Color.secondary)
                            }
                        }
                        .accessibilityAddTraits(selected.contains(item.id) ? .isSelected : [])
                    }
                }
            } else if !settings.imported.isEmpty {
                Section {
                    Button("Remove all imports",role:.destructive) { clearing = true }
                    ForEach(settings.imported) { item in entry(item).lineLimit(3) }
                        .onDelete { offsets in persist { $0.imported.remove(atOffsets:offsets) } }
                } header: {
                    Text("Imported · \(settings.imported.count)")
                } footer: {
                    Text("Removing imports leaves Apple’s originals and your personal dictionary unchanged. Live iOS suggestions can still appear.")
                }
            }
        }
        .navigationTitle("Import from Apple")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .background {
            NamePicker(picking:picking) { names in
                picking = false
                if let names { review(names) }
            }.frame(width:0,height:0)
        }
        #endif
        .fileImporter(isPresented:$choosingFile,allowedContentTypes:[.propertyList]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { notice = "Couldn’t open the file." }
            }
        }
        .confirmationDialog("Remove all imported entries?",isPresented:$clearing,titleVisibility:.visible) {
            Button("Remove imports",role:.destructive) {
                persist { $0.imported = [] }
                if settings.imported.isEmpty { notice = nil }
            }
        }
    }
}

#if os(iOS)
private struct KeyIntensity: View {
    @Binding var percent: Int
    @State private var drag: Double?
    @State private var preview = 0

    var body: some View {
        VStack(spacing:4) {
            HStack {
                Text("Key intensity")
                Spacer()
                Text("\(Int(drag ?? Double(percent)))%").monospacedDigit().foregroundStyle(.secondary)
                Button("Test") { preview += 1 }
                    .buttonStyle(.borderless).accessibilityLabel("Test key vibration")
            }
            Slider(value:Binding(get:{ drag ?? Double(percent) },set:{ value in
                if drag != nil { drag = value }
                else { percent = Int(value); preview += 1 }
            }),in:5...100,step:5) { Text("Key intensity") } onEditingChanged: { editing in
                if editing { drag = Double(percent) }
                else if let value = drag {
                    drag = nil
                    percent = Int(value)
                    preview += 1
                }
            }
            .accessibilityValue("\(Int(drag ?? Double(percent))) percent")
        }
        .sensoryFeedback(.impact(weight:.light,intensity:Double(percent)/100),trigger:preview)
    }
}
#endif
