import SwiftUI

@main struct DuckingApp: App {
    @StateObject private var speech = Dictation()
    @Environment(\.scenePhase) private var scene
    @State private var shared = false
    @State private var draft = ""
    var body: some Scene {
        WindowGroup {
            NavigationStack {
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
                    } header: {
                        Text("English dictation")
                    } footer: {
                        Text("Speech stays on this device. Sent text is available to the keyboard for two minutes. Clear removes it immediately.")
                    }
                    Section("Add the keyboard") {
                        Text("1. Open Settings → General → Keyboard → Keyboards.")
                        Text("2. Tap Add New Keyboard and choose Ducking.")
                        Text("3. Tap the field below. Hold the globe key and select Ducking.")
                    }
                    Section {
                        TextField("Try swiping hello world",text:$draft,axis:.vertical)
                            .lineLimit(3...6)
                        Button("Clear sample") { draft = "" }.disabled(draft.isEmpty)
                    } header: {
                        Text("Practice")
                    } footer: {
                        Text("Double-tap Shift for caps lock. Delete immediately after an automatic correction to restore your spelling. Hold 123 to reset touch learning.")
                    }
                    Section("Privacy") {
                        Text("Ducking saves aggregate tap offsets and counts locally. It doesn’t store your text, read the clipboard or request Full Access.")
                        Text("Use the app’s Paste menu for copied text. iOS switches keyboards in secure fields.")
                    }
                    Section("Vocabulary") {
                        Text("Includes English, texting slang and technical terms. Uppercase acronyms and mixed-case words keep their spelling.")
                        Link("FrequencyWords by Hermit Dave • English 2018",destination:URL(string:"https://github.com/hermitdave/FrequencyWords")!)
                        Link("Filtered and sorted list • CC BY-SA 4.0",destination:URL(string:"https://creativecommons.org/licenses/by-sa/4.0/")!)
                    }
                }.navigationTitle("Ducking")
            }
            .onChange(of:scene,initial:true) { _, phase in
                if phase == .background { speech.cancel() }
                if phase == .active {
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
    }
}
