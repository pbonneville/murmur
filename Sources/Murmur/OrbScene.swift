import CoreGraphics
import Observation

// Not used by step 1. This is the seam for steps 5 and 6:
//
//   MCP tool call (step 6) ──▶ OrbCommand ──▶ OrbScene.apply ──▶ renderer (steps 2, 3, 5)
//                                                                     ▲
//                                              LevelMeter.level() ────┘
//
// The renderer reads two things every frame: how loud the voice is
// (LevelMeter) and what the orb is told to be and where (OrbScene).
// Nothing that issues commands knows about particles, and the renderer
// doesn't know where commands come from (MCP, menu bar, keyboard).

/// Where the orb sits, in normalized screen coordinates of the overlay
/// (0,0 = top left, 1,1 = bottom right). Named anchors map to points.
enum ScreenAnchor: Equatable, Sendable {
    case center, topLeft, topRight, bottomLeft, bottomRight
    case point(CGPoint)

    var point: CGPoint {
        switch self {
        case .center: CGPoint(x: 0.5, y: 0.5)
        case .topLeft: CGPoint(x: 0.15, y: 0.15)
        case .topRight: CGPoint(x: 0.85, y: 0.15)
        case .bottomLeft: CGPoint(x: 0.15, y: 0.85)
        case .bottomRight: CGPoint(x: 0.85, y: 0.85)
        case .point(let p): p
        }
    }
}

/// The set of particle "home" layouts. `.orb` is a sphere; the rest are
/// sampled from 3D models (step 5).
enum ShapeID: String, CaseIterable, Sendable {
    case orb, pointer, finger, dog
}

/// Everything an outside caller can ask the orb to do.
enum OrbCommand: Equatable, Sendable {
    case moveTo(ScreenAnchor)
    /// Turn into a shape. `aimAt` (normalized screen point) orients
    /// directional shapes like the pointer or finger toward a target.
    case become(ShapeID, aimAt: CGPoint?)
    case backToOrb
}

/// The orb's intended state. Renderers animate toward it (particles flow,
/// never snap); this type only records the target.
@MainActor
@Observable
final class OrbScene {
    private(set) var position: ScreenAnchor = .center
    private(set) var shape: ShapeID = .orb
    private(set) var aimAt: CGPoint?

    func apply(_ command: OrbCommand) {
        switch command {
        case .moveTo(let anchor):
            position = anchor
        case .become(let id, let aim):
            shape = id
            aimAt = aim
        case .backToOrb:
            shape = .orb
            aimAt = nil
        }
    }
}
