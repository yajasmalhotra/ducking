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
    private var text: String { speech.text }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Label("Ducking",systemImage:"waveform.path").font(.title.bold()).foregroundStyle(.teal)
                Spacer()
                Menu("Options") {
                    Button("Reset touch learning") { typing.resetTouchLearning() }
                    Button("Reset correction memory") { typing.resetPreferences() }
                }.fixedSize()
                Button("Clear") { speech.cancel(); speech.text = ""; typing.endSession(); typing.refresh() }
            }.padding(20)
            HStack {
                SpeechButton(speech:speech)
                Text(speech.message).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }.padding(.horizontal,20).padding(.bottom,12)
            Text(text.isEmpty ? "Tap the keys or drag through a word." : text+"│")
                .font(.title3).foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .frame(maxWidth:.infinity,minHeight:90,alignment:.topLeading).padding(.horizontal,20)
                .lineLimit(4).truncationMode(.head)
            Board(typing:typing).frame(height:278).disabled(speech.phase != .idle)
                .padding(6)
        }.frame(width:430)
        .onChange(of:phase) { _, value in if value == .background { speech.cancel() } }
        .onChange(of:speech.phase) { _, value in
            typing.endSession()
            if value == .idle { typing.refresh() }
        }
        .onDisappear { speech.cancel() }
        .onAppear {
            let binding = $speech.text
            typing.context = { binding.wrappedValue }
            typing.insert = { binding.wrappedValue += $0 }
            typing.erase = { if !binding.wrappedValue.isEmpty { binding.wrappedValue.removeLast() } }
            typing.refresh()
        }
    }
}
