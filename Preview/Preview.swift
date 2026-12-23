import SwiftUI

@main struct PreviewApp: App {
    var body: some Scene {
        WindowGroup("Ducking") { Demo() }.windowResizability(.contentSize)
    }
}

struct Demo: View {
    @StateObject private var typing = Typing(url:Bundle.main.url(forResource:"model",withExtension:"tsv"))
    @StateObject private var speech = Dictation()
    @Environment(\.scenePhase) private var phase
    @State private var showingSettings = false
    @State private var caret: Int?
    private var position: Int { min(text.count,max(0,caret ?? text.count)) }
    private var display: String { String(text.prefix(position))+"│"+String(text.dropFirst(position)) }
    private var text: String { speech.text }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Label("Ducking",systemImage:"waveform.path").font(.title.bold()).foregroundStyle(.teal)
                Spacer()
                Menu("Options") {
                    Button("Personalize keyboard…") { showingSettings = true }
                    Button("Reset touch learning") { typing.resetTouchLearning() }
                    Button("Reset typing habits") { typing.resetTypingHabits() }
                    Button("Reset correction memory") { typing.resetPreferences() }
                }.fixedSize()
                Button("Clear") { speech.cancel(); speech.text = ""; caret = nil; typing.endSession(); typing.refresh() }
            }.padding(20)
            HStack {
                SpeechButton(speech:speech)
                Text(speech.message).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }.padding(.horizontal,20).padding(.bottom,12)
            Text(text.isEmpty ? "Tap the keys or drag through a word." : display)
                .font(.title3).foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .frame(maxWidth:.infinity,minHeight:90,alignment:.topLeading).padding(.horizontal,20)
                .lineLimit(4).truncationMode(.head)
            Board(typing:typing).frame(height:278).disabled(speech.phase != .idle)
                .padding(6)
        }.frame(width:430)
        .sheet(isPresented:$showingSettings,onDismiss:{ typing.apply(.load()) }) { Personalization() }
        .onChange(of:phase) { _, value in if value == .background { speech.cancel() } }
        .onChange(of:speech.phase) { _, value in
            caret = nil
            typing.endSession()
            if value == .idle { typing.refresh() }
        }
        .onDisappear { speech.cancel() }
        .onAppear {
            let binding = $speech.text
            let cursor = $caret
            func index() -> Int { min(binding.wrappedValue.count,max(0,cursor.wrappedValue ?? binding.wrappedValue.count)) }
            typing.context = { String(binding.wrappedValue.prefix(index())) }
            typing.canReplace = {
                guard let next = binding.wrappedValue.dropFirst(index()).first else { return true }
                return next.isWhitespace || ".,!?:;)".contains(next)
            }
            typing.move = { cursor.wrappedValue = max(0,min(binding.wrappedValue.count,index()+$0)) }
            typing.insert = { value in
                let i = index()
                let text = binding.wrappedValue
                binding.wrappedValue = String(text.prefix(i))+value+String(text.dropFirst(i))
                cursor.wrappedValue = i+value.count
            }
            typing.erase = {
                let i = index()
                guard i > 0 else { return }
                let text = binding.wrappedValue
                binding.wrappedValue = String(text.prefix(i-1))+String(text.dropFirst(i))
                cursor.wrappedValue = i-1
            }
            typing.apply(.load())
            typing.refresh()
        }
    }
}
