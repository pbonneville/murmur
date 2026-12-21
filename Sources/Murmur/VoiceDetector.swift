import Foundation

/// Turns microphone audio into how loudly someone is talking, 0...1, and
/// stays at 0 for other noise.
///
/// Two things make a sound count as a voice. Only the speech band is
/// measured, so rumble and hiss carry little weight. And the sound must have
/// a voice's pitch: it repeats itself 75 to 400 times a second for a few
/// hundredths of a second, which typing, claps, rustling and a fan don't.
/// A knock or a clink may ring at a pitch, but it fades from the start.
/// Consonants have no pitch, so the gate stays open briefly between vowels.
///
/// It can't tell whose voice it is, and anything else with a steady pitch in
/// that range (singing, some music) counts too. A whisper has no pitch, so it
/// doesn't.
///
/// Used only on the realtime audio thread: nothing here allocates or waits
/// after `init`.
final class VoiceDetector: @unchecked Sendable {
    /// Pitches a voice can have, in Hz.
    private static let lowestPitch = 75.0, highestPitch = 400.0
    /// How alike a sound and its own repeat must be, 0...1.
    private static let likeness: Float = 0.6
    /// Checks in a row (10 ms each) that must find a pitch before it opens.
    private static let checksToOpen = 4
    /// A knock or clink fades from the moment it starts; a voice builds. To
    /// open, a sound must keep this much of its power over 30 ms.
    private static let steadiness: Float = 0.8
    /// How much of the sound must be down where a voice's pitch is. A dish's
    /// ring repeats too, but it's all far above that.
    private static let lowShare: Float = 0.03
    /// How long it stays open after the last pitch, in seconds.
    private static let hold = 0.2

    private let sampleRate: Double
    private let gain = AutoGain()

    // The speech band, for loudness.
    private var bandLow: Biquad, bandHigh: Biquad
    // The pitch path: just the low harmonics, at about 8 kHz.
    private var pitchLow: Biquad, pitchHigh1: Biquad, pitchHigh2: Biquad
    private let step: Int
    private var stepCount = 0

    private let shortest: Int, longest: Int, window: Int, hop: Int
    /// The latest pitch-path samples, written twice so that the last
    /// `length` are always in one piece.
    private let recent: UnsafeMutablePointer<Float>
    private let length: Int
    private var position = 0, hopCount = 0

    /// The pitch path's power at the last three checks, newest first.
    private var powers: (Float, Float, Float) = (0, 0, 0)
    /// The speech band's power, smoothed over about 30 ms.
    private var bandPower: Float = 0
    private let bandSmoothing: Float
    private var pitched = 0
    private var openFor = 0.0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        bandSmoothing = Float(1 - exp(-1 / (0.03 * sampleRate)))
        bandLow = .highPass(150, sampleRate)
        bandHigh = .lowPass(min(3800, sampleRate * 0.45), sampleRate)
        pitchLow = .highPass(80, sampleRate)
        pitchHigh1 = .lowPass(900, sampleRate)
        pitchHigh2 = .lowPass(900, sampleRate)
        step = max(Int((sampleRate / 8000).rounded()), 1)
        let rate = sampleRate / Double(step)
        shortest = Int(rate / Self.highestPitch)
        longest = Int(rate / Self.lowestPitch)
        window = Int(rate * 0.03)
        hop = Int(rate * 0.01)
        length = window + longest
        recent = .allocate(capacity: length * 2)
        recent.initialize(repeating: 0, count: length * 2)
    }

    deinit { recent.deallocate() }

    /// How loudly someone is talking in this piece of audio.
    func level(_ samples: UnsafePointer<Float>, stride: Int, count: Int) -> Float {
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count {
            let x = samples[i * stride]
            let band = bandHigh.process(bandLow.process(x))
            sum += band * band
            bandPower += (band * band - bandPower) * bandSmoothing
            let low = pitchHigh2.process(pitchHigh1.process(pitchLow.process(x)))
            stepCount += 1
            if stepCount >= step { stepCount = 0; add(low) }
        }
        let duration = Double(count) / sampleRate
        openFor = pitched >= Self.checksToOpen ? Self.hold : max(openFor - duration, 0)
        let open = openFor > 0
        let level = gain.normalize(db: 10 * log10(max(sum / Float(count), 1e-12)), duration: duration, voice: open)
        return open ? level : 0
    }

    private func add(_ x: Float) {
        recent[position] = x
        recent[position + length] = x
        position = (position + 1) % length
        hopCount += 1
        if hopCount >= hop {
            hopCount = 0
            pitched = hasPitch() ? pitched + 1 : 0
        }
    }

    /// Whether the latest sound repeats itself at a voice's pitch: compares
    /// it with itself at every spacing a voice could have.
    private func hasPitch() -> Bool {
        let now = recent + position + longest
        var energy: Float = 0
        for i in 0..<window { energy += now[i] * now[i] }
        let power = energy / Float(window)
        let steady = power > Self.steadiness * powers.2
        powers = (power, powers.0, powers.1)
        guard power > 1e-9, power > Self.lowShare * bandPower, steady || openFor > 0 else { return false }
        for lag in shortest...longest {
            let then = now - lag
            var product: Float = 0, thenEnergy: Float = 0
            for i in 0..<window {
                product += now[i] * then[i]
                thenEnergy += then[i] * then[i]
            }
            if product > Self.likeness * max(energy, thenEnergy) { return true }
        }
        return false
    }
}

/// A second-order filter.
private struct Biquad {
    private let b0, b1, b2, a1, a2: Float
    private var z1: Float = 0, z2: Float = 0

    private init(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double) {
        self.b0 = Float(b0 / a0); self.b1 = Float(b1 / a0); self.b2 = Float(b2 / a0)
        self.a1 = Float(a1 / a0); self.a2 = Float(a2 / a0)
    }

    static func lowPass(_ hz: Double, _ rate: Double) -> Biquad {
        let w = 2 * .pi * hz / rate, c = cos(w), alpha = sin(w) / 2.0.squareRoot()
        return Biquad((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha)
    }

    static func highPass(_ hz: Double, _ rate: Double) -> Biquad {
        let w = 2 * .pi * hz / rate, c = cos(w), alpha = sin(w) / 2.0.squareRoot()
        return Biquad((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha)
    }

    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Maps microphone loudness to 0...1 relative to what this input actually
/// delivers: the room's noise floor and the recent loudest speech. Input
/// levels vary a lot (another app's voice processing, like a call in Claude
/// Duet, can leave other apps a very quiet signal), so fixed decibel limits
/// would miss the voice entirely. Used only on the audio thread.
private final class AutoGain: @unchecked Sendable {
    private var floor: Float = -70
    private var peak: Float = -40

    /// Only a voice raises the peak, so a door slam doesn't leave speech
    /// looking quiet for the next 20 seconds.
    func normalize(db: Float, duration: Double, voice: Bool) -> Float {
        let d = Float(duration)
        // The floor drops quickly to quiet moments and creeps up slowly.
        floor = db < floor ? floor + (db - floor) * min(d / 0.5, 1) : floor + min(d * 1.0, db - floor)
        // The peak jumps to loud moments and relaxes over about 20 seconds.
        peak = voice && db > peak ? db : peak - d * 0.75
        peak = max(peak, floor + 18)
        // Speech starts a few dB above the floor; the top is the recent peak.
        let start = floor + 6
        return min(max((db - start) / max(peak - start, 6), 0), 1)
    }
}
