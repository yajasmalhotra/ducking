import AVFoundation
import Speech
import SwiftUI

// The audio tap runs on a real-time thread. Keep UI state on the main actor.
final class AudioFeed: @unchecked Sendable {
    let stream: AsyncStream<AnalyzerInput>
    private let sink: AsyncStream<AnalyzerInput>.Continuation
    private let converter: AVAudioConverter
    init?(from source: AVAudioFormat, to target: AVAudioFormat) {
        guard source.sampleRate > 0, source.channelCount > 0,
              let converter = AVAudioConverter(from:source,to:target) else { return nil }
        self.converter = converter
        converter.primeMethod = .none
        (stream,sink) = AsyncStream.makeStream(of:AnalyzerInput.self,bufferingPolicy:.bufferingNewest(128))
    }
    func receive(_ input: AVAudioPCMBuffer, _ time: AVAudioTime) {
        let format = converter.outputFormat
        let size = ceil(Double(input.frameLength)*format.sampleRate/input.format.sampleRate)+32
        guard let output = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(size)) else { return }
        var sent = false
        let status = converter.convert(to:output,error:nil) { _, flag in
            if sent { flag.pointee = .noDataNow; return nil }
            sent = true
            flag.pointee = .haveData
            return input
        }
        if status != .error && output.frameLength > 0 {
            sink.yield(AnalyzerInput(buffer:output))
        }
    }
    func finish() { sink.finish() }
}

@MainActor
final class Dictation: ObservableObject {
    enum Phase { case idle, preparing, listening, finishing }
    @Published private(set) var phase: Phase = .idle
    @Published var text = ""
    @Published var message = ""
    private let engine = AVAudioEngine()
    private var feed: AudioFeed?
    private var analyzer: SpeechAnalyzer?
    private var reader: Task<Void,Error>?
    private var timer: Task<Void,Never>?
    private var generation = UUID()
    private var prefix = ""
    private var activated = false

    func start() async {
        guard phase == .idle else { return }
        phase = .preparing
        let id = UUID()
        generation = id
        message = "Preparing English dictation…"
        do {
            guard SpeechTranscriber.isAvailable,
                  let locale = await SpeechTranscriber.supportedLocale(equivalentTo:Locale(identifier:"en_US"))
            else { throw Failure.unavailable }
            guard generation == id else { return }
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.permission }
            guard generation == id else { return }
            let transcriber = SpeechTranscriber(locale:locale,preset:.progressiveTranscription)
            if let request = try await AssetInventory.assetInstallationRequest(supporting:[transcriber]) {
                guard generation == id else { return }
                message = "Downloading Apple’s English speech model…"
                try await request.downloadAndInstall()
            }
            guard generation == id else { return }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:[transcriber]) else {
                throw Failure.unavailable
            }
            guard generation == id else { return }
            let session = SpeechAnalyzer(modules:[transcriber])
            analyzer = session
            try await session.prepareToAnalyze(in:format)
            guard generation == id else { return }
            #if os(iOS)
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record,mode:.measurement)
            try audio.setActive(true)
            activated = true
            #endif
            let node = engine.inputNode
            guard let input = AudioFeed(from:node.outputFormat(forBus:0),to:format) else { throw Failure.unavailable }
            node.installTap(onBus:0,bufferSize:2048,format:nil,block:input.receive)
            feed = input
            prefix = text.isEmpty || text.last?.isWhitespace == true ? text : text+" "
            reader = Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        guard let self, self.generation == id else { return }
                        let fragment = String(result.text.characters)
                        self.text = self.prefix + fragment
                        if result.isFinal { self.prefix = self.text }
                    }
                } catch {
                    if let self, self.generation == id, self.phase == .listening {
                        self.cancel()
                        self.message = error.localizedDescription
                    }
                    throw error
                }
            }
            try await session.start(inputSequence:input.stream)
            guard generation == id else { return }
            try engine.start()
            phase = .listening
            message = "Listening…"
            timer = Task { [weak self] in
                try? await Task.sleep(for:.seconds(90))
                if !Task.isCancelled, self?.generation == id { await self?.stop() }
            }
        } catch {
            guard generation == id else { return }
            cancel()
            message = error.localizedDescription
        }
    }
    private func releaseMic() {
        if let feed {
            engine.stop()
            engine.inputNode.removeTap(onBus:0)
            feed.finish()
            self.feed = nil
        }
        #if os(iOS)
        if activated {
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
            activated = false
        }
        #endif
    }
    func stop() async {
        guard phase == .listening else { return }
        phase = .finishing
        message = "Finishing…"
        let id = generation
        releaseMic()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
            try await reader?.value
            guard generation == id else { return }
            message = text.isEmpty ? "No speech detected." : ""
        } catch {
            guard generation == id else { return }
            message = error.localizedDescription
        }
        reader = nil
        timer?.cancel()
        timer = nil
        analyzer = nil
        phase = .idle
    }
    func cancel() {
        generation = UUID()
        timer?.cancel()
        timer = nil
        releaseMic()
        reader?.cancel()
        reader = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        phase = .idle
        message = ""
    }
    enum Failure: LocalizedError {
        case unavailable, permission
        var errorDescription: String? {
            switch self {
            case .unavailable: "On-device English dictation is unavailable on this device or audio route."
            case .permission: "Allow microphone access for Ducking in Settings to dictate."
            }
        }
    }
}

struct SpeechButton: View {
    @ObservedObject var speech: Dictation
    var body: some View {
        Button {
            switch speech.phase {
            case .idle: Task { await speech.start() }
            case .listening: Task { await speech.stop() }
            default: speech.cancel()
            }
        } label: {
            switch speech.phase {
            case .idle: Label("Dictate",systemImage:"mic.fill")
            case .listening: Label("Stop",systemImage:"stop.fill")
            default: Label("Cancel",systemImage:"xmark")
            }
        }.buttonStyle(.glassProminent).tint(speech.phase == .listening ? .red : .blue)
    }
}
