import AVFoundation
import Observation

@MainActor
protocol PracticeSoundPlayback {
    func play()
    func stop()
}

@MainActor
@Observable
final class PracticeSound {
    private var playback: (any PracticeSoundPlayback)?
    private var didPreload = false
    var isMuted = false {
        didSet { if isMuted { playback?.stop() } }
    }

    init(playback: (any PracticeSoundPlayback)? = nil) {
        self.playback = playback
    }

    func preload(from bundle: Bundle = .main) {
        guard playback == nil, !didPreload else { return }
        didPreload = true
        guard let url = bundle.url(forResource: "CreamyPracticeHit", withExtension: "wav") else { return }
        playback = try? EnginePracticeSound(url: url)
    }

    func handle(_ input: KeyboardPracticeResponder.Input) {
        switch input {
        case .down(_, repeating: false):
            if !isMuted { playback?.play() }
        case .reset:
            playback?.stop()
        case .down(_, repeating: true), .up:
            break
        }
    }
}

@MainActor
final class EnginePracticeSound: PracticeSoundPlayback {
    private let engine = AVAudioEngine()
    private let hit: AVAudioPCMBuffer
    private let voices = (0..<4).map { _ in AVAudioPlayerNode() }
    private var nextVoice = 0

    init(url: URL) throws {
        hit = try Self.loadBuffer(at: url)
        for voice in voices {
            engine.attach(voice)
            engine.connect(voice, to: engine.mainMixerNode, format: hit.format)
        }
    }

    static func loadBuffer(at url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        guard let capacity = AVAudioFrameCount(exactly: file.length), capacity > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        return buffer
    }

    func play() {
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        // Reuse the oldest voice instead of building a queue during rapid typing.
        voice.stop()
        voice.scheduleBuffer(hit)
        voice.play()
    }

    func stop() {
        for voice in voices { voice.stop() }
        if engine.isRunning { engine.stop() }
        nextVoice = 0
    }
}
