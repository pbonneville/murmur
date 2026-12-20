import Accelerate
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Captures the audio of a set of apps with ScreenCaptureKit and feeds the
/// per-buffer RMS into a `LevelMeter`. No virtual audio device involved:
/// SCContentFilter restricts audio to the included applications.
final class AppAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let meter: LevelMeter
    private let audioQueue = DispatchQueue(label: "murmur.audio", qos: .userInteractive)
    private let videoQueue = DispatchQueue(label: "murmur.video", qos: .utility)
    private var stream: SCStream?

    /// Called (on an arbitrary thread) if the stream stops on its own,
    /// for example because the captured app quit.
    var onStop: (@Sendable (Error?) -> Void)?

    init(meter: LevelMeter) {
        self.meter = meter
    }

    @MainActor func start(apps: [SCRunningApplication], display: SCDisplay) async throws {
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        // We only want audio, but SCStream always produces video too.
        // Keep it as cheap as possible: a tiny frame, once per second.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        config.showsCursor = false
        config.queueDepth = 3

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        // A screen output is registered only so SCK doesn't log a warning for
        // every dropped video frame; the frames are ignored.
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        try await stream.startCapture()
        self.stream = stream
    }

    @MainActor func stop() async {
        guard let stream else { return }
        self.stream = nil
        try? await stream.stopCapture()
        meter.reset()
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        guard let (rms, duration) = Self.rms(of: sampleBuffer) else { return }
        meter.ingest(rms: rms, duration: duration)
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        self.stream = nil
        meter.reset()
        onStop?(error)
    }

    // MARK: RMS

    /// RMS across all channels of one buffer, plus the buffer's duration.
    static func rms(of sampleBuffer: CMSampleBuffer) -> (Float, Double)? {
        guard let asbd = sampleBuffer.formatDescription?.audioStreamBasicDescription,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              asbd.mBitsPerChannel == 32 else { return nil }

        let frames = sampleBuffer.numSamples
        guard frames > 0, asbd.mSampleRate > 0 else { return nil }
        let duration = Double(frames) / asbd.mSampleRate

        return try? sampleBuffer.withAudioBufferList { buffers, _ in
            var sumOfSquares: Float = 0
            var count = 0
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let n = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                guard n > 0 else { continue }
                var meanSquare: Float = 0
                vDSP_measqv(data.assumingMemoryBound(to: Float.self), 1, &meanSquare, vDSP_Length(n))
                sumOfSquares += meanSquare * Float(n)
                count += n
            }
            guard count > 0 else { return (0, duration) }
            return (sqrt(sumOfSquares / Float(count)), duration)
        }
    }
}
