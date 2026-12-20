import Foundation
import QuartzCore
import Synchronization

/// The single "how loud is the voice right now" signal, 0...1.
///
/// The audio thread pushes raw RMS values in; any renderer (the number view
/// today, a dot or a particle cloud later) pulls `level()` once per frame.
/// Smoothing is time-based, so it behaves the same whether audio buffers
/// arrive every 10 ms or every 40 ms, and it decays to zero on its own if
/// buffers stop arriving.
final class LevelMeter: Sendable {
    struct Tuning: Sendable {
        /// Loudness (dBFS) that maps to 0. Anything quieter reads as silence.
        var floorDB: Float = -55
        /// Loudness (dBFS) that maps to 1. Normal speech peaks land near here.
        var ceilingDB: Float = -12
        /// Rise time constant in seconds (small = snappy).
        var attack: Double = 0.035
        /// Fall time constant in seconds (larger = gentle tail).
        var release: Double = 0.25
    }

    private struct State {
        var level: Float = 0
        var updatedAt: CFTimeInterval = 0
    }

    let tuning: Tuning
    private let state = Mutex(State())

    init(tuning: Tuning = Tuning()) {
        self.tuning = tuning
    }

    /// Called from the audio queue with the RMS of one buffer.
    /// - Parameters:
    ///   - rms: linear RMS amplitude (0...1 for float PCM)
    ///   - duration: how much audio the buffer covered, in seconds
    func ingest(rms: Float, duration: Double) {
        let target = normalize(rms: rms)
        let now = CACurrentMediaTime()
        state.withLock { s in
            let tau = target > s.level ? tuning.attack : tuning.release
            let alpha = Float(1 - exp(-max(duration, 0.001) / tau))
            s.level += (target - s.level) * alpha
            s.updatedAt = now
        }
    }

    /// Current smoothed level, 0...1. Safe to call from any thread, every frame.
    func level(at now: CFTimeInterval = CACurrentMediaTime()) -> Float {
        let s = state.withLock { $0 }
        // If audio stopped arriving, keep releasing toward zero from the last value.
        let stale = now - s.updatedAt
        guard stale > 0.1 else { return s.level }
        return s.level * Float(exp(-(stale - 0.1) / tuning.release))
    }

    func reset() {
        state.withLock { $0 = State() }
    }

    private func normalize(rms: Float) -> Float {
        let db = 20 * log10(max(rms, 1e-7))
        let t = (db - tuning.floorDB) / (tuning.ceilingDB - tuning.floorDB)
        return min(max(t, 0), 1)
    }
}
