import Foundation
import Observation

/// Every knob for the flock in one place. Units: the flock roams inside a
/// sphere of radius `roamRadius` (1.0 by default); the orb has radius
/// `orbRadius` in the same units. Times are in seconds.
struct FlockTuning: Codable, Equatable {
    // MARK: Particles
    var count: Int = 1200

    // MARK: Murmuration (when quiet)
    /// How far a bird looks for neighbors.
    var neighborRadius: Float = 0.16
    /// Birds closer than this push apart.
    var separationRadius: Float = 0.08
    /// Starlings track about 7 neighbors; more is smoother but slower.
    var maxNeighbors: Int = 8
    var separationWeight: Float = 3.0
    var alignmentWeight: Float = 1.4
    var cohesionWeight: Float = 0.9
    var minSpeed: Float = 0.30
    var maxSpeed: Float = 0.75
    /// Soft wall: birds past this distance from center are steered back.
    var roamRadius: Float = 1.0
    var boundaryWeight: Float = 2.5
    /// The flock as a whole follows a slowly wandering point, which gives
    /// the big sweeping motions of a murmuration.
    var wanderPull: Float = 0.5
    var wanderSpeed: Float = 0.08

    // MARK: Gathering into the orb (when Claude talks)
    var orbRadius: Float = 0.38
    /// Loudness (0...1) where gathering starts and where it is complete.
    var gatherStart: Float = 0.05
    var gatherFull: Float = 0.30
    /// How fast the flock gathers when speech starts, and releases after.
    var gatherAttack: Float = 0.25
    var gatherRelease: Float = 1.5
    /// Spring pulling each particle to its spot on the orb.
    var springStrength: Float = 10
    var springDamping: Float = 3.5
    /// Speed of the swirl around the orb's axis while talking.
    var swirl: Float = 0.8
    /// Slow rotation of the orb itself (radians per second).
    var orbSpin: Float = 0.35

    // MARK: Look
    var particleSize: Float = 2.0
    /// Extra particle size at full loudness (1 = double).
    var loudSizeBoost: Float = 0.8
    var quietBrightness: Float = 0.55
    var loudBrightness: Float = 1.0
    /// Soft glow behind the orb while talking.
    var glow: Float = 0.7
    var colorRed: Float = 0.95
    var colorGreen: Float = 0.58
    var colorBlue: Float = 0.42
}

/// Holds the live tuning, saved between launches so tweaks stick.
@MainActor
@Observable
final class FlockSettings {
    private static let key = "flockTuning"

    var tuning: FlockTuning {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(FlockTuning.self, from: data) {
            tuning = saved
        } else {
            tuning = FlockTuning()
        }
    }

    func reset() {
        tuning = FlockTuning()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tuning) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
