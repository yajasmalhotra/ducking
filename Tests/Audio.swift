import AVFoundation
import Speech

@main struct AudioTest {
    static func main() async {
        let source = AVAudioFormat(standardFormatWithSampleRate:48_000,channels:1)!
        let destination = AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:16_000,channels:1,interleaved:false)!
        let feed = AudioFeed(from:source,to:destination)!
        let sample = AVAudioPCMBuffer(pcmFormat:source,frameCapacity:4800)!
        sample.frameLength = 4800
        for i in 0..<4800 { sample.floatChannelData![0][i] = Float(sin(Double(i)*0.1)*0.5) }
        feed.receive(sample,AVAudioTime(sampleTime:0,atRate:48000))
        feed.finish()
        var count = 0
        for await _ in feed.stream { count += 1 }
        precondition(count == 1)
        print("48kHz microphone input to 16kHz AnalyzerInput passed")
    }
}
