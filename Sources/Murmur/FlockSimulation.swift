import Foundation
import simd

/// Boids-style flock in 3D with a per-particle "home" spring.
///
/// Every frame each particle blends two behaviors by `gather` (0...1):
/// - flocking (separation, alignment, cohesion, a soft wall, and a slowly
///   wandering target), which makes the murmuration when it's quiet
/// - a spring toward its home on the orb, plus swirl, when Claude talks
///
/// Particle `i` keeps its home index, so step 5 can swap the sphere homes for
/// points sampled from a 3D model and the flock flows into that shape.
final class FlockSimulation {
    struct Snapshot {
        var positions: [SIMD3<Float>]
        var gather: Float
        var level: Float
    }

    private var positions: [SIMD3<Float>] = []
    private var velocities: [SIMD3<Float>] = []
    /// Unit-sphere homes (the orb). Scaled by `orbRadius` at use.
    private var homes: [SIMD3<Float>] = []
    private var gather: Float = 0
    /// Last time the voice was above `gatherStart` (for the hold).
    private var lastVoiceTime: Double = -.infinity
    /// Accumulated orb rotation, so spin speed can follow the voice smoothly.
    private var spinAngle: Float = 0
    private var ripplePhase: Float = 0
    /// Slow average of loudness; the voice's "onset" is how far the current
    /// level jumps above it (louder syllables).
    private var slowLevel: Float = 0
    private var lastTime: Double?
    private var time: Double = 0

    // Uniform grid for neighbor lookup, reused every frame.
    private var cellOf: [Int32] = []
    private var cellStart: [Int32] = []
    private var cellCount: [Int32] = []
    private var sorted: [Int32] = []

    func step(now: Double, level: Float, tuning t: FlockTuning) -> Snapshot {
        if positions.count != t.count { reset(count: t.count, tuning: t) }
        let dt = Float(min(max(now - (lastTime ?? now), 0), 1.0 / 30.0))
        lastTime = now
        time += Double(dt)

        // Smooth the gather amount separately from loudness so the flock
        // commits to "orb" or "murmuration" instead of flickering.
        var target = smoothstep(t.gatherStart, t.gatherFull, level)
        if level > t.gatherStart { lastVoiceTime = time }
        // Hold the orb together through short pauses between words.
        if time - lastVoiceTime < Double(t.gatherHold) { target = max(target, gather) }
        if target > gather {
            // Snap in: fast exponential approach.
            gather += (target - gather) * (1 - exp(-dt / max(t.gatherAttack, 0.01)))
        } else {
            // Let go: an even fade over `gatherRelease` seconds, so the flock
            // is fully free at the end instead of lingering half-pinned on a
            // long exponential tail.
            gather = max(target, gather - dt / max(t.gatherRelease, 0.05))
        }

        if dt > 0 { integrate(dt: dt, level: level, t: t) }
        return Snapshot(positions: positions, gather: gather, level: level)
    }

    // MARK: Setup

    private func reset(count: Int, tuning t: FlockTuning) {
        let n = max(count, 1)
        homes = Self.fibonacciSphere(count: n)
        positions = (0..<n).map { _ in
            SIMD3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) * t.roamRadius * 0.6
        }
        velocities = (0..<n).map { _ in
            simd_normalize(SIMD3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) + 0.001) * t.minSpeed
        }
        // Shuffle homes so neighbors in the flock don't map to neighbors on
        // the orb; gathering then looks like birds converging from everywhere.
        homes.shuffle()
        cellOf = Array(repeating: 0, count: n)
        sorted = Array(repeating: 0, count: n)
    }

    /// Evenly spread points on a unit sphere.
    static func fibonacciSphere(count n: Int) -> [SIMD3<Float>] {
        let golden = Float.pi * (3 - sqrt(5))
        return (0..<n).map { i in
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n)
            let r = sqrt(max(1 - y * y, 0))
            let a = golden * Float(i)
            return SIMD3(cos(a) * r, y, sin(a) * r)
        }
    }

    // MARK: Simulation

    private func integrate(dt: Float, level: Float, t: FlockTuning) {
        let n = positions.count
        buildGrid(t: t)

        // Flock and orb blend linearly by gather, as before. The spring's
        // stiffness also scales with gather² (and damping with gather, which
        // keeps it equally well damped), so it is fully stiff for the snap
        // into the orb but softens during the release. Otherwise the stiff
        // spring keeps pinning the flock long after Claude stops.
        let g = gather
        let flockAmount = 1 - g
        let springK = t.springStrength * g * g
        let springC = t.springDamping * g
        let w = Float(2 * Double.pi * Double(t.wanderSpeed) * time)
        let wanderTarget = SIMD3<Float>(
            sin(w * 0.7),
            sin(w * 1.1 + 1.0) * 0.6,
            sin(w * 0.9 + 2.0)
        ) * t.roamRadius * 0.45

        // Steer the flock as a whole: every bird gets the same push from the
        // flock's center toward the wander target. A per-bird pull toward one
        // point would squeeze the flock into a ball.
        var flockCenter = SIMD3<Float>(repeating: 0)
        for p in positions { flockCenter += p }
        flockCenter /= Float(max(n, 1))
        let wanderPush = (wanderTarget - flockCenter) * t.wanderPull

        // Orb motion: spin that speeds up with the voice, bands spinning at
        // different rates (shear), and waves rippling over the surface.
        spinAngle += (t.orbSpin + t.spinWithVoice * level) * dt
        ripplePhase += t.rippleSpeed * dt
        slowLevel += (level - slowLevel) * (1 - exp(-dt / 0.6))
        let onset = max(level - slowLevel, 0)

        // Voice drives the geometry: the whole orb swells with loudness,
        // surges outward on louder syllables, and the waves grow with it.
        let react = t.voiceShape
        let swell = 1 + react * (0.30 * level + 0.9 * onset)
        let rippleAmount = t.ripple * (0.15 + 1.4 * react * level)
        let spikeAmount = react * 0.35 * onset
        // The wave pattern rotates as one rigid piece (base spin only). If it
        // followed each particle's sheared rotation, the pattern would wind up
        // tighter every second and the orb would drift into other shapes.
        let cw = cos(spinAngle), sw = sin(spinAngle)
        let headroom = max(t.orbMaxRadius - t.orbRadius, 0.001)

        let minSpeed = t.minSpeed * flockAmount
        let maxSpeed = t.maxSpeed * flockAmount + t.snapSpeed * g * g

        let neighborR2 = t.neighborRadius * t.neighborRadius
        let sepR = max(t.separationRadius, 0.0001)

        for i in 0..<n {
            let p = positions[i]
            let v = velocities[i]
            var acc = SIMD3<Float>(repeating: 0)

            // Flocking (fades out as the flock gathers).
            if flockAmount > 0.001 {
                var sep = SIMD3<Float>(repeating: 0)
                var sumV = SIMD3<Float>(repeating: 0)
                var sumP = SIMD3<Float>(repeating: 0)
                var found = 0
                forEachNeighbor(of: i, limit: t.maxNeighbors, radius2: neighborR2) { j, d2 in
                    let q = positions[j]
                    let d = sqrt(d2)
                    if d < sepR, d > 0 {
                        sep += (p - q) / d * (1 - d / sepR)
                    }
                    sumV += velocities[j]
                    sumP += q
                    found += 1
                }
                var flock = sep * t.separationWeight
                if found > 0 {
                    let inv = 1 / Float(found)
                    flock += (sumV * inv - v) * t.alignmentWeight
                    flock += (sumP * inv - p) * t.cohesionWeight
                }
                flock += wanderPush
                // The wall: birds start turning back at 90% of the roam radius,
                // harder the closer they get, so Roam radius is the real edge
                // (a hard limit below catches any that still reach it).
                let r = simd_length(p)
                let inner = t.roamRadius * 0.9
                if r > inner {
                    let depth = (r - inner) / (t.roamRadius - inner)
                    flock -= p / r * depth * depth * t.boundaryWeight * 6
                }
                acc += flock * flockAmount
            }

            // Gathering into the orb (fades in while Claude talks).
            if g > 0.001 {
                let u = homes[i]
                let angle = spinAngle * (1 + t.bandShear * u.y)
                let ca = cos(angle), sa = sin(angle)
                let turned = SIMD3(u.x * ca - u.z * sa, u.y, u.x * sa + u.z * ca)
                // Where this particle sits on the rigidly rotating wave pattern.
                let f = SIMD3(turned.x * cw + turned.z * sw, turned.y, -turned.x * sw + turned.z * cw)
                let k = t.rippleDetail * Float.pi
                let wave = sin(k * (f.x * 0.8 + f.y) + ripplePhase)
                    + sin(k * (f.z - f.y * 0.5) - ripplePhase * 1.3)
                // Sharper, finer peaks that flare on louder syllables.
                let spike = pow(max(sin(k * 2.2 * (f.y + f.x * 0.6) - ripplePhase * 2), 0), 3)
                let raw = t.orbRadius * swell * (1 + rippleAmount * 0.5 * wave + spikeAmount * spike)
                // Cap the swell at Orb max size with a soft knee: unchanged
                // near the resting size, easing toward the max, never past it.
                let knee = t.orbRadius + headroom * 0.6
                let radius = raw <= knee ? raw
                    : knee + headroom * 0.4 * tanh((raw - knee) / (headroom * 0.4))
                let home = turned * radius
                var pull = (home - p) * springK - v * springC
                let tangent = SIMD3<Float>(-p.z, 0, p.x)
                pull += tangent * t.swirl * (0.4 + level)
                acc += pull * g
            }

            var nv = v + acc * dt
            let speed = simd_length(nv)
            if speed > maxSpeed {
                nv *= maxSpeed / speed
            } else if speed < minSpeed {
                nv = speed > 0.0001 ? nv * (minSpeed / speed) : SIMD3(minSpeed, 0, 0)
            }
            velocities[i] = nv
        }
        let limit = t.roamRadius
        let enforceLimit = gather < 0.5 && limit > 0
        for i in 0..<n {
            var p = positions[i] + velocities[i] * dt
            if enforceLimit {
                let r = simd_length(p)
                if r > limit {
                    // Keep the flock inside its roam area: stop at the edge and
                    // drop the outward part of the velocity, so the bird slides
                    // along and turns back instead of leaving.
                    let out = p / r
                    p = out * limit
                    let vo = simd_dot(velocities[i], out)
                    if vo > 0 { velocities[i] -= out * vo }
                }
            }
            positions[i] = p
        }
    }

    // MARK: Neighbor grid

    private var gridDim = 0
    private var gridHalf: Float = 0
    private var gridCell: Float = 0

    private func buildGrid(t: FlockTuning) {
        let n = positions.count
        gridCell = max(t.neighborRadius, 0.02)
        gridHalf = t.roamRadius * 1.6
        gridDim = min(max(Int((2 * gridHalf / gridCell).rounded(.up)), 1), 48)
        gridCell = 2 * gridHalf / Float(gridDim)
        let cells = gridDim * gridDim * gridDim
        if cellCount.count != cells {
            cellCount = Array(repeating: 0, count: cells)
            cellStart = Array(repeating: 0, count: cells)
        } else {
            for c in 0..<cells { cellCount[c] = 0 }
        }
        for i in 0..<n {
            let c = cellIndex(positions[i])
            cellOf[i] = Int32(c)
            cellCount[c] += 1
        }
        var running: Int32 = 0
        for c in 0..<cells {
            cellStart[c] = running
            running += cellCount[c]
        }
        var fill = cellStart
        for i in 0..<n {
            let c = Int(cellOf[i])
            sorted[Int(fill[c])] = Int32(i)
            fill[c] += 1
        }
    }

    private func cellCoord(_ x: Float) -> Int {
        min(max(Int((x + gridHalf) / gridCell), 0), gridDim - 1)
    }

    private func cellIndex(_ p: SIMD3<Float>) -> Int {
        (cellCoord(p.z) * gridDim + cellCoord(p.y)) * gridDim + cellCoord(p.x)
    }

    private func forEachNeighbor(of i: Int, limit: Int, radius2: Float, _ body: (Int, Float) -> Void) {
        let p = positions[i]
        let cx = cellCoord(p.x), cy = cellCoord(p.y), cz = cellCoord(p.z)
        var found = 0
        for z in max(cz - 1, 0)...min(cz + 1, gridDim - 1) {
            for y in max(cy - 1, 0)...min(cy + 1, gridDim - 1) {
                for x in max(cx - 1, 0)...min(cx + 1, gridDim - 1) {
                    let c = (z * gridDim + y) * gridDim + x
                    let start = Int(cellStart[c])
                    let end = start + Int(cellCount[c])
                    var k = start
                    while k < end {
                        let j = Int(sorted[k])
                        k += 1
                        if j == i { continue }
                        let d2 = simd_length_squared(positions[j] - p)
                        if d2 < radius2 {
                            body(j, d2)
                            found += 1
                            if found >= limit { return }
                        }
                    }
                }
            }
        }
    }
}

private func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    guard b > a else { return x >= b ? 1 : 0 }
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}
