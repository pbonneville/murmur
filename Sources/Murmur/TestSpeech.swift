import AVFoundation
import Observation
import Synchronization

/// Speaks a short passage in the Mac's own voice and drives the orb with it,
/// just as Claude's voice would, so the tuning can be watched without Claude
/// talking. It has its own meter: Claude's is fed by the capture stream, whose
/// silence would pull the test's loudness down.
@MainActor
@Observable
final class TestSpeech {
    static let shared = TestSpeech()

    static let passage = """
        Hello! This is a test, so you can watch how the flock moves when I talk. \
        Short words. Quick, bright, little words! \
        Then a longer sentence, that rolls along and takes its time, rising and falling as it goes. \
        And after a small pause, I carry on, until there's nothing left to say. Goodbye!
        """

    private(set) var isPlaying = false
    /// Why the last test didn't play, if it didn't.
    private(set) var problem: String?
    @ObservationIgnored nonisolated let meter = LevelMeter()

    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        stop()
        problem = nil
        isPlaying = true
        task = Task { [weak self] in
            do { try await self?.play() } catch is CancellationError { return } catch {
                guard !Task.isCancelled else { return }
                self?.problem = "Couldn't play the test: \(error.localizedDescription)"
            }
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    func stop() {
        task?.cancel()
        finish()
    }

    private func finish() {
        task = nil
        isPlaying = false
    }

    private struct Problem: LocalizedError {
        let errorDescription: String?
    }

    private func play() async throws {
        let speech = try await Self.speak(Self.passage)
        try Task.checkCancellation()

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: speech.format)
        try engine.start()
        defer {
            player.stop()
            engine.stop()
        }
        Self.queue(speech.buffers, on: player)
        player.play()

        // Hand the meter each piece as it's heard: by the player's clock, less
        // the time the sound takes to come out (a lot, on Bluetooth).
        let delay = engine.outputNode.presentationLatency
        let deadline = ContinuousClock.now + .seconds(Double(speech.loudness.count) * Speech.piece + delay + 3)
        var next = 0
        while next < speech.loudness.count, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(8))
            guard let node = player.lastRenderTime, let time = player.playerTime(forNodeTime: node) else { continue }
            let heard = Double(time.sampleTime) / time.sampleRate - delay
            while next < speech.loudness.count, Double(next + 1) * Speech.piece <= heard {
                meter.ingest(rms: speech.loudness[next], duration: Speech.piece)
                next += 1
            }
        }
        if next == 0 { throw Problem(errorDescription: "no sound output is running.") }
    }

    /// Outside `play`, since async code would wait for each buffer to finish.
    private static func queue(_ buffers: [AVAudioPCMBuffer], on player: AVAudioPlayerNode) {
        for buffer in buffers { player.scheduleBuffer(buffer, completionHandler: nil) }
    }

    // MARK: The voice

    private struct Speech: @unchecked Sendable {
        /// Seconds of sound per loudness reading, about what Claude's comes in.
        static let piece = 0.02
        var buffers: [AVAudioPCMBuffer]
        var format: AVAudioFormat
        var loudness: [Float]
    }

    /// Buffers from the synthesizer, which calls back on a thread of its own.
    private final class Collector: @unchecked Sendable {
        private let lock = Mutex(())
        private var buffers: [AVAudioPCMBuffer] = []
        private var done = false

        func add(_ buffer: AVAudioBuffer) {
            lock.withLock { _ in
                // An empty buffer marks the end.
                if let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 { buffers.append(pcm) } else { done = true }
            }
        }
        var result: [AVAudioPCMBuffer]? { lock.withLock { _ in done ? buffers : nil } }
    }

    private static func speak(_ text: String) async throws -> Speech {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        let synthesizer = AVSpeechSynthesizer()
        let collector = Collector()
        synthesizer.write(utterance, toBufferCallback: receiver(collector))
        defer { synthesizer.stopSpeaking(at: .immediate) }
        let deadline = ContinuousClock.now + .seconds(15)
        while collector.result == nil {
            guard ContinuousClock.now < deadline else { throw Problem(errorDescription: "the Mac's voice didn't answer.") }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try prepare(collector.result ?? [])
    }

    /// Made outside the main actor, since it's called on another thread.
    private nonisolated static func receiver(_ collector: Collector) -> AVSpeechSynthesizer.BufferCallback {
        { collector.add($0) }
    }

    /// Converts the voice to the engine's float samples and measures it.
    private static func prepare(_ raw: [AVAudioPCMBuffer]) throws -> Speech {
        guard let source = raw.first?.format,
              let format = AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: source.channelCount),
              let converter = AVAudioConverter(from: source, to: format)
        else { throw Problem(errorDescription: "the Mac has no voice to speak with.") }
        var buffers: [AVAudioPCMBuffer] = []
        var samples: [Float] = []
        for buffer in raw {
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength) else { continue }
            try converter.convert(to: out, from: buffer)
            guard let data = out.floatChannelData else { continue }
            samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
            buffers.append(out)
        }
        let size = max(Int(format.sampleRate * Speech.piece), 1)
        let loudness = stride(from: 0, to: samples.count, by: size).map { start -> Float in
            let piece = samples[start..<min(start + size, samples.count)]
            return (piece.reduce(0) { $0 + $1 * $1 } / Float(piece.count)).squareRoot()
        }
        return Speech(buffers: buffers, format: format, loudness: loudness)
    }
}
