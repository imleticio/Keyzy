import AVFoundation

@MainActor
private final class FakePlayback: PracticeSoundPlayback {
    var pending = 0
    var starts = 0

    func play() { pending += 1; starts += 1 }
    func stop() { pending = 0 }
}

@main
struct PracticeSoundSmoke {
    @MainActor
    static func main() throws {
        let playback = FakePlayback()
        let sound = PracticeSound(playback: playback)
        sound.handle(.down(0, repeating: true))
        sound.handle(.up(0))
        precondition(playback.starts == 0)
        sound.handle(.down(0, repeating: false))
        sound.handle(.down(0, repeating: true))
        sound.handle(.up(0))
        precondition(playback.starts == 1 && playback.pending == 1)
        sound.handle(.down(0, repeating: false))
        precondition(playback.starts == 2 && playback.pending == 2)
        sound.handle(.reset)
        precondition(playback.starts == 2 && playback.pending == 0)
        sound.handle(.down(1, repeating: false))
        sound.isMuted = true
        precondition(playback.starts == 3 && playback.pending == 0)
        sound.handle(.down(1, repeating: false))
        sound.isMuted = false
        precondition(playback.starts == 3 && playback.pending == 0)
        sound.handle(.down(1, repeating: true))
        precondition(playback.starts == 3)
        sound.handle(.down(2, repeating: false))
        precondition(playback.starts == 4 && playback.pending == 1)
        sound.handle(.reset)
        precondition(playback.pending == 0)
        print("PASS: practice playback, repeat/release silence, reset, and mute")

        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let file = try AVAudioFile(forReading: url)
        precondition(file.fileFormat.commonFormat == .pcmFormatInt16)
        let buffer = try EnginePracticeSound.loadBuffer(at: url)
        precondition(buffer.format.sampleRate == 48_000 && buffer.format.channelCount == 1)
        precondition(buffer.frameLength == 2400)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        let peak = samples.map { abs($0) }.max()!
        precondition((0.17...0.19).contains(peak))
        print("PASS: bundled hit decodes as 50 ms mono PCM with conservative peak")
    }
}
