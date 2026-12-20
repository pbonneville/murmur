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
        /// How slowly the beat's idea of "loud" relaxes, in seconds. Long
        /// enough that a quiet sentence still looks quieter than a loud one.
        var peakRelease: Double = 10
        /// The beat never treats anything quieter than this (linear RMS) as
        /// loud, so faint noise doesn't bounce.
        var minPeak: Float = 0.02
    }

    private struct State {
        var level: Float = 0
        var updatedAt: CFTimeInterval = 0
        /// Loudness as plain amplitude, barely smoothed, and the recent peak
        /// it's measured against.
        var fast: Float = 0
        var peak: Float = 0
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
    func ingest(rms: Float, duration: Double, at now: CFTimeInterval = CACurrentMediaTime()) {
        let target = normalize(rms: rms)
        let d = max(duration, 0.001)
        state.withLock { s in
            let tau = target > s.level ? tuning.attack : tuning.release
            let alpha = Float(1 - exp(-d / tau))
            s.level += (target - s.level) * alpha
            s.fast += (rms - s.fast) * Float(1 - exp(-d / (rms > s.fast ? 0.008 : 0.03)))
            let peakTau = s.fast > s.peak ? 0.05 : tuning.peakRelease
            s.peak = max(s.peak + (s.fast - s.peak) * Float(1 - exp(-d / peakTau)), tuning.minPeak)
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

    /// The voice's beat, 0...1: each syllable's loudness against the recent
    /// loudest. `level()` is in decibels with a slow fall, which is right for
    /// gathering but fills in the dips between syllables; this keeps them.
    func beat(at now: CFTimeInterval = CACurrentMediaTime()) -> Float {
        let s = state.withLock { $0 }
        guard s.peak > 0 else { return 0 }
        let stale = max(now - s.updatedAt - 0.1, 0)
        return min(s.fast / s.peak, 1) * Float(exp(-stale / 0.05))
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
