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
        /// Per bird, 0...1: how much the shimmer (a band of light riding the
        /// density waves) lights it this frame. Empty when there's no shimmer.
        var glints: [Float] = []
        var level: Float
        /// Something quick is going on (a voice, the orb, a bounce), so the
        /// flock should be drawn at the full frame rate.
        var lively = false

        /// The same dots, this much farther from the center.
        func scaled(by k: Float) -> Snapshot {
            guard k != 1 else { return self }
            var s = self
            for i in s.positions.indices { s.positions[i] *= k }
            return s
        }
    }

    private var positions: [SIMD3<Float>] = []
    private var velocities: [SIMD3<Float>] = []
    /// Each bird's own drift direction (unit), wandering slowly at random.
    private var driftDirs: [SIMD3<Float>] = []
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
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
    /// How settled into the orb the dots are, 0...1: catches up with `gather`
    /// over about half a second. Until then they're still arriving.
    private var settled: Float = 0
    /// How much the orb is still arriving: the first word finds the dots
    /// rushing in and nothing louder to compare itself with, so loose springs
    /// and a full kick would balloon the orb past its size and snap it back.
    private var arriving: Float { max(gather - settled, 0) }
    /// The user's voice, smoothed, and this frame's bounce from it.
    private var slowListen: Float = 0
    /// The listening bounce: a damped spring the user's voice plucks, so the
    /// flock swells a little and springs back. Applied to what's drawn, not
    /// to the birds' flight, so the flock's speed limits can't soak it up.
    private var hop: Float = 0
    private var hopVelocity: Float = 0
    /// The voice bounce: Claude's syllables, falling at Bounce fall, and the
    /// springy jump they give the orb. Drawn, like the listening bounce: the
    /// birds' own springs are too heavily damped to keep up with speech.
    private var beatEnvelope: Float = 0
    private var punch: Float = 0
    private var punchVelocity: Float = 0
    /// The mouse pointer passing through: how far each bird has shied away
    /// from it (drawn, in the screen plane), and how alarming it is, 0...1.
    private var shy: [SIMD2<Float>] = []
    private var alarm: Float = 0
    private var lastPointer: SIMD2<Float>?
    private var lastTime: Double?
    /// Simulation time: runs at Speed × real time, drives all the motion.
    private var time: Double = 0
    /// Real time, for the voice timing (the orb's hold), which Speed leaves alone.
    private var clock: Double = 0
    /// The shape the flock is forming: each bird's spot on it (x, y in the
    /// screen plane, a little depth), and how far the shape has faded in.
    private var shapeTargets: [SIMD3<Float>] = []
    private var shapeSource: [SIMD2<Float>]?
    private var shapeBlend: Float = 0

    /// The density waves as of the last step, for the shimmer.
    private var lastWave: (center: SIMD3<Float>, dir: SIMD3<Float>, number: Float, phase: Float)?

    // The flock as one body: a shared heading it travels along, the "up" of
    // its sheet (tilted by banking), the direction turns sweep across it,
    // and a short history of headings so a turn can reach each bird late.
    private var heading = simd_normalize(SIMD3<Float>(1, 0.1, 0.3))
    private var sheetUp = SIMD3<Float>(0, 1, 0)
    private var waveDir = SIMD3<Float>(1, 0, 0)
    private var headingHistory: [SIMD3<Float>] = []
    private var historyTimes: [Double] = []
    private var historyHead = 0
    private static let historyLength = 180

    // Per-bird nearest-neighbor scratch (topological: the k nearest birds,
    // however far, within the search radius).
    private var nearIndex: [Int32] = []
    private var nearDist2: [Float] = []

    // Uniform grid for neighbor lookup, reused every frame.
    private var cellOf: [Int32] = []
    private var cellStart: [Int32] = []
    private var cellCount: [Int32] = []
    private var sorted: [Int32] = []

    func step(now: Double, level: Float, tuning t: FlockTuning, shape: [SIMD2<Float>]? = nil,
              listen: Float = 0, listenBeat: Float = 0, beat: Float = 0,
              pointer: SIMD2<Float>? = nil) -> Snapshot {
        if positions.count != t.count { reset(count: t.count, tuning: t) }
        setShape(shape)
        let dt = Float(min(max(now - (lastTime ?? now), 0), 1.0 / 15.0))
        lastTime = now
        clock += Double(dt)
        // Speed scales the flock's motion only. Gathering into the orb stays
        // on real time so the orb still answers the voice at once.
        let simDT = dt * min(max(t.timeScale, 0.05), 3)

        // Smooth the gather amount separately from loudness so the flock
        // commits to "orb" or "murmuration" instead of flickering.
        var target = smoothstep(t.gatherStart, t.gatherFull, level)
        if level > t.gatherStart { lastVoiceTime = clock }
        // Hold the orb together through short pauses between words.
        if clock - lastVoiceTime < Double(t.gatherHold) { target = max(target, gather) }
        if target > gather {
            // Snap in: fast exponential approach.
            gather += (target - gather) * (1 - exp(-dt / max(t.gatherAttack, 0.01)))
        } else {
            // Let go: an even fade over `gatherRelease` seconds, so the flock
            // is fully free at the end instead of lingering half-pinned on a
            // long exponential tail.
            gather = max(target, gather - dt / max(t.gatherRelease, 0.05))
        }

        settled = min(settled + dt / 0.6, gather)

        // Blend toward real time as the flock gathers, so the orb snaps in,
        // spins and ripples at its normal pace whatever the Speed.
        // The user's voice: a light bounce, strongest at the start of each
        // word (louder than the last moment), never a gather.
        // Listening snappiness goes from the smoothed loudness and a slow,
        // loose spring to the syllables themselves and a quick, firmer one.
        let snappy = min(max(t.listenSnap, 0), 1)
        let voice = listen + (listenBeat - listen) * snappy
        slowListen += (voice - slowListen) * (1 - exp(-dt / (0.4 - 0.15 * snappy)))
        // Plucked hardest at the start of each word, a little all the while.
        let onset = max(voice - slowListen, -0.25 * snappy)
        let drive = t.listenBounce * (0.25 * voice + (3.0 - 1.0 * snappy) * onset)
        let omega: Float = 2 * .pi * (2.2 + 3.8 * snappy), zeta: Float = 0.3 + 0.3 * snappy
        let hopSteps = max(Int((dt * 120).rounded(.up)), 1), hopDT = dt / Float(hopSteps)
        for _ in 0..<hopSteps {
            hopVelocity += (omega * omega * (drive - hop) - 2 * zeta * omega * hopVelocity) * hopDT
            hop += hopVelocity * hopDT
        }
        hop = min(max(hop, -1), 1.5)
        // At a low frame rate or a high Speed, take several smaller steps:
        // the orb's stiff springs need them, and the flock keeps its pace.
        let frameDT = simDT + (dt - simDT) * gather
        let longest: Float = gather > 0.01 ? 0.02 : 0.04
        let steps = min(max(Int((frameDT / longest).rounded(.up)), 1), 5)
        let stepDT = min(frameDT / Float(steps), longest)
        for _ in 0..<steps where stepDT > 0 {
            time += Double(stepDT)
            integrate(dt: stepDT, level: level, t: t)
        }
        var snap = Snapshot(positions: positions, gather: gather, level: level)
        // Listening: swell out from the flock's center and hop up a touch,
        // only while it's a flock (the orb is Claude's).
        let lift = hop * (1 - gather)
        if abs(lift) > 0.0005 {
            var center = SIMD3<Float>(repeating: 0)
            for p in positions { center += p }
            center /= Float(max(positions.count, 1))
            let up = SIMD3<Float>(0, 0.05 * lift, 0)
            snap.positions = positions.map { p in p + (p - center) * (0.16 * lift) + up }
        }
        snap.lively = gather > 0.001 || level > t.gatherStart * 0.5 || beat > 0.02 || abs(hop) > 0.03
            || (listenBeat > 0.1 && t.listenBounce > 0)
        if shyAway(&snap.positions, from: pointer, dt: dt, t: t) { snap.lively = true }
        // Claude talking: the orb jumps out with each syllable.
        bounceOrb(&snap.positions, beat: beat, dt: dt, t: t)
        // Shimmer: light on the crests of the density waves, fading out as
        // the flock gathers into the orb.
        if t.shimmer > 0.001, let w = lastWave {
            let free = 1 - gather
            snap.glints = positions.map { p in
                let s = max(sin(w.number * simd_dot(p - w.center, w.dir) - w.phase), 0)
                return s * s * s * free
            }
        }
        return snap
    }

    /// Birds near a moving mouse pointer dart aside, as from a hawk, and
    /// drift back once it has passed or stopped. Only a flock does this, not
    /// the orb. Applied to what's drawn, like the listening bounce, so it's
    /// quick whatever the flock's Speed. Returns whether any bird is moved.
    private func shyAway(_ points: inout [SIMD3<Float>], from pointer: SIMD2<Float>?, dt: Float, t: FlockTuning) -> Bool {
        guard dt > 0 else { return false }
        let from = lastPointer ?? pointer
        lastPointer = pointer
        var speed: Float = 0
        if let pointer, let from { speed = simd_length(pointer - from) / dt }
        // A resting pointer is no threat: the flock closes over it again.
        let threat = smoothstep(0.05, 0.8, speed)
        alarm += (threat - alarm) * (1 - exp(-dt / (threat > alarm ? 0.04 : 0.7)))

        let reach = max(t.roamRadius * 0.55, 0.05)
        let push = t.mouseReaction * alarm * (1 - gather)
        let end = pointer ?? .zero, start = from ?? end, path = end - start
        let pathLength2 = simd_length_squared(path)
        /// The closest the pointer came to a spot since the last frame (it
        /// can cross the whole flock in one).
        func closest(to spot: SIMD2<Float>) -> SIMD2<Float> {
            start + path * (pathLength2 > 0 ? min(max(simd_dot(spot - start, path) / pathLength2, 0), 1) : 1)
        }
        let active = push > 0.01 && pointer != nil && simd_length(closest(to: .zero)) < t.roamRadius + reach
        // Nobody to scare, and everyone's back in place.
        guard active || !shy.isEmpty else { return false }
        if shy.count != points.count { shy = Array(repeating: .zero, count: points.count) }

        let camera: Float = 3.2  // as in FlockView
        let quick = 1 - exp(-dt / 0.09), slow = 1 - exp(-dt / 0.55)
        var farthest: Float = 0
        for i in points.indices {
            var target = SIMD2<Float>.zero
            let p = points[i]
            if active {
                // Where the bird is on screen.
                let k = camera / max(camera - p.z, 0.1)
                let spot = SIMD2(p.x, p.y) * k
                let away = spot - closest(to: spot)
                let distance = simd_length(away)
                if distance < reach {
                    let direction = distance > 0.001 ? away / distance : simd_normalize(SIMD2(homes[i].x, homes[i].y) + 0.001)
                    target = direction * (reach * 0.75 * push * (1 - distance / reach)) / k
                }
            }
            shy[i] += (target - shy[i]) * (simd_length_squared(target) > simd_length_squared(shy[i]) ? quick : slow)
            farthest = max(farthest, simd_length_squared(shy[i]))
            var moved = SIMD3(p.x + shy[i].x, p.y + shy[i].y, p.z)
            // Never out of the flock's area (or past where it already was).
            let r = simd_length(moved), limit = max(t.roamRadius, simd_length(p))
            if r > limit { moved *= limit / r }
            points[i] = moved
        }
        if !active, farthest < 1e-6 { shy = [] }
        return true
    }

    /// Scales what's drawn around the orb's center by the voice's beat.
    private func bounceOrb(_ points: inout [SIMD3<Float>], beat: Float, dt: Float, t: FlockTuning) {
        beatEnvelope = max(beat, beatEnvelope * exp(-dt / max(t.voiceFall, 0.01)))
        let drive = pow(max(beatEnvelope, 0), max(t.voiceCurve, 0.1))
        // Quick and slightly springy. Small steps keep it stable at any
        // frame rate.
        let omega: Float = 2 * .pi * 7, zeta: Float = 0.5
        let steps = 4, h = dt / Float(steps)
        for _ in 0..<steps {
            punchVelocity += (omega * omega * (drive - punch) - 2 * zeta * omega * punchVelocity) * h
            punch += punchVelocity * h
        }
        let amount = t.voiceBounce * punch * gather * (1 - arriving)
        guard abs(amount) > 0.0005, !points.isEmpty else { return }
        var size: Float = 0
        for p in points { size += simd_length(p) }
        size /= Float(points.count)
        guard size > 0.0001 else { return }
        // Ease toward Orb max size, like the swell, and never past it.
        let room = max(t.orbMaxRadius - size, 0)
        let wanted = size * amount
        let grow = wanted > 0 ? (room > 0.0001 ? room * tanh(wanted / room) : 0) : max(wanted, -0.15 * size)
        let scale = 1 + grow / size
        for i in points.indices { points[i] *= scale }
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
        driftDirs = (0..<n).map { _ in
            simd_normalize(SIMD3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) + 0.001)
        }
        cellOf = Array(repeating: 0, count: n)
        sorted = Array(repeating: 0, count: n)
        headingHistory = []
        historyTimes = []
        historyHead = 0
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
        // While the dots arrive, damp them enough to stop at their spots; the
        // slider's own looseness comes in as they settle.
        let firm = max(t.springDamping, 1.8 * t.springStrength.squareRoot())
        let springC = (t.springDamping + (firm - t.springDamping) * arriving) * g
        var flockCenter = SIMD3<Float>(repeating: 0)
        for p in positions { flockCenter += p }
        flockCenter /= Float(max(n, 1))
        let body = steerBody(center: flockCenter, dt: dt, t: t)
        // Fade the shape in or out over about a second.
        let wantShape: Float = shapeSource != nil ? 1 : 0
        shapeBlend += (wantShape - shapeBlend) * (1 - exp(-dt / 0.6))
        let shaping = shapeBlend > 0.001 && shapeTargets.count == n
        let shapeScale = t.roamRadius * 0.8
        // How much the shape takes over from free flocking.
        let hold = shaping ? shapeBlend * min(t.shapePull / 1.5, 1) : 0
        lastWave = (flockCenter, waveDir, body.waveNumber, body.wavePhase)

        // Orb motion: spin that speeds up with the voice, bands spinning at
        // different rates (shear), and waves rippling over the surface.
        spinAngle += (t.orbSpin + t.spinWithVoice * level) * dt
        ripplePhase += t.rippleSpeed * dt
        slowLevel += (level - slowLevel) * (1 - exp(-dt / 0.6))
        let onset = max(level - slowLevel, 0) * (1 - arriving)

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
                let found = nearest(to: i, k: t.maxNeighbors, radius2: neighborR2)
                for m in 0..<found {
                    let j = Int(nearIndex[m])
                    let q = positions[j]
                    let d = sqrt(nearDist2[m])
                    if d < sepR, d > 0 {
                        sep += (p - q) / d * (1 - d / sepR)
                    }
                    sumV += velocities[j]
                    sumP += q
                }
                // Personal space acts mostly within the sheet, so a flat flock
                // can stay thin instead of being pushed back into a ball.
                sep -= body.up * simd_dot(sep, body.up) * min(t.flatness, 1) * 0.85
                var flock = sep * t.separationWeight
                if found > 0 {
                    let inv = 1 / Float(found)
                    flock += (sumV * inv - v) * t.alignmentWeight
                    flock += (sumP * inv - p) * t.cohesionWeight
                }

                // Follow the flock's heading, as it was a moment ago for birds
                // the turn hasn't reached yet, so turns ripple across.
                let rel = p - flockCenter
                let side = simd_dot(rel, waveDir) / max(body.halfWidth, 0.01)
                let lag = Double(t.turnWave) * Double(min(max(0.5 - 0.5 * side, 0), 1))
                let h = pastHeading(secondsAgo: lag)
                // Density waves: a pulse of speed rolling through the flock
                // along the turn direction bunches birds into bands that
                // travel across the body.
                let pulse = sin(body.waveNumber * simd_dot(rel, waveDir) - body.wavePhase)
                var want = h * body.speed * (1 + 0.35 * t.densityWaves * pulse)
                // Streams: a slow circulating current within the sheet (a few
                // counter-rotating cells from a stream function), so lanes of
                // birds flow past each other while the body keeps its shape.
                if t.streams > 0 {
                    let sa = simd_dot(rel, body.forward) / body.halfLength
                    let sb = simd_dot(rel, body.across) / body.halfWidth
                    let ka = Float.pi * 1.0, kb = Float.pi * 1.5
                    let pa = ka * sa + body.streamPhase
                    let pb = kb * sb - 0.7 * body.streamPhase
                    // psi = sin(pa) * sin(pb); velocity = (dpsi/db, -dpsi/da).
                    let ua = sin(pa) * cos(pb) * kb / body.halfWidth
                    let ub = -cos(pa) * sin(pb) * ka / body.halfLength
                    let flow = (body.forward * ua + body.across * ub) * (body.halfWidth / Float.pi)
                    want += flow * body.speed * t.streams * 1.6
                }
                // Bird drift: each bird's own slowly wandering direction,
                // so it strays from the group instead of copying it.
                if t.drift > 0 {
                    var d = driftDirs[i] + randomUnit() * (2.5 * sqrt(dt))
                    d = simd_normalize(d + 0.0001)
                    driftDirs[i] = d
                    want += d * body.speed * t.drift
                }
                flock += (want - v) * t.wanderPull * 2

                // Keep to the body's outline: a flattened ellipsoid around the
                // flock's center, long axis across the heading, thin along
                // the sheet's up. Free inside, pulled back from outside, so
                // the edge stays crisp.
                // The outline slowly morphs (lobes that grow and fold), so the
                // body never settles into a plain ellipsoid.
                let lf = simd_dot(rel, body.forward), la = simd_dot(rel, body.across)
                let lu = simd_dot(rel, body.up)
                let theta = atan2(la, lf)
                let phi = atan2(lu, sqrt(lf * lf + la * la))
                let morph = 1 + body.morph * (0.30 * sin(2 * theta + body.phase)
                    + 0.22 * sin(3 * theta - 1.3 * body.phase + 1)
                    + 0.18 * sin(2 * phi + theta + 0.8 * body.phase))
                let a = lf / (body.halfLength * morph)
                let b = la / (body.halfWidth * morph)
                let c = lu / (body.halfThickness * morph)
                let e = sqrt(a * a + b * b + c * c)
                if e > 1 {
                    let grad = body.forward * (a / body.halfLength) + body.across * (b / body.halfWidth)
                        + body.up * (c / body.halfThickness)
                    let gl = simd_length(grad)
                    if gl > 0 { flock -= grad / gl * min(e - 1, 1.5) * t.edgeTightness * 4 }
                }
                // Settle into the sheet: damp motion across it.
                flock -= body.up * simd_dot(v - h * body.speed, body.up) * t.flatness * 2

                // The wall: birds start turning back at 90% of the roam radius,
                // harder the closer they get, so Roam radius is the real edge
                // (a hard limit below catches any that still reach it).
                let r = simd_length(p)
                let inner = t.roamRadius * 0.9
                if r > inner {
                    let depth = (r - inner) / (t.roamRadius - inner)
                    flock -= p / r * depth * depth * t.boundaryWeight * 6
                }
                if shaping {
                    // Loosely form the shape: ease the free flocking back and
                    // pull each bird toward its spot. Min speed keeps them
                    // moving, so the shape stays alive.
                    let target = shapeTargets[i] * shapeScale
                    let toward = (target - p) * 12 - v * 2
                    flock = flock * (1 - 0.92 * hold) + toward * t.shapePull * shapeBlend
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
        // Cells a third of the search radius, searched outward from the
        // bird's own cell, so the search can stop once the k nearest are in.
        gridCell = max(t.neighborRadius / 3, 0.02)
        gridHalf = t.roamRadius * 1.6
        gridDim = min(max(Int((2 * gridHalf / gridCell).rounded(.up)), 1), 32)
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

    /// Fills `nearIndex`/`nearDist2` with the `k` nearest birds to `i` within
    /// the search radius, nearest first. Returns how many were found.
    /// This runs for every bird every frame, so it reads the arrays through
    /// unsafe buffers; every index comes from `buildGrid` or is below `k`.
    private func nearest(to i: Int, k: Int, radius2: Float) -> Int {
        let k = max(k, 1)
        if nearIndex.count < k {
            nearIndex = Array(repeating: 0, count: k)
            nearDist2 = Array(repeating: 0, count: k)
        }
        return positions.withUnsafeBufferPointer { pos in
        cellStart.withUnsafeBufferPointer { starts in
        cellCount.withUnsafeBufferPointer { counts in
        sorted.withUnsafeBufferPointer { order in
        nearDist2.withUnsafeMutableBufferPointer { dist in
        nearIndex.withUnsafeMutableBufferPointer { index in
            let p = pos[i]
            let cx = cellCoord(p.x), cy = cellCoord(p.y), cz = cellCoord(p.z)
            let reach = Int((sqrt(radius2) / gridCell).rounded(.up))
            var found = 0
            for ring in 0...reach {
                // Every cell in this ring is at least (ring - 1) cells away.
                if found == k {
                    let gap = Float(ring - 1) * gridCell
                    if gap > 0 && gap * gap >= dist[k - 1] { break }
                }
                for z in (cz - ring)...(cz + ring) where z >= 0 && z < gridDim {
                    for y in (cy - ring)...(cy + ring) where y >= 0 && y < gridDim {
                        let onShell = abs(z - cz) == ring || abs(y - cy) == ring
                        let step = onShell ? 1 : max(2 * ring, 1)
                        var x = cx - ring
                        while x <= cx + ring {
                            defer { x += step }
                            guard x >= 0 && x < gridDim else { continue }
                            let c = (z * gridDim + y) * gridDim + x
                            let start = Int(starts[c])
                            let end = start + Int(counts[c])
                            var s = start
                            while s < end {
                                let j = Int(order[s])
                                s += 1
                                if j == i { continue }
                                let d2 = simd_length_squared(pos[j] - p)
                                guard d2 < radius2 else { continue }
                                if found == k && d2 >= dist[k - 1] { continue }
                                // Insertion into the sorted short list.
                                var m = found < k ? found : k - 1
                                while m > 0 && dist[m - 1] > d2 {
                                    dist[m] = dist[m - 1]
                                    index[m] = index[m - 1]
                                    m -= 1
                                }
                                dist[m] = d2
                                index[m] = Int32(j)
                                if found < k { found += 1 }
                            }
                        }
                    }
                }
            }
            return found
        }}}}}}
    }

    // MARK: The flock as one body

    struct Body {
        var forward: SIMD3<Float>
        var across: SIMD3<Float>
        var up: SIMD3<Float>
        var halfLength: Float
        var halfWidth: Float
        var halfThickness: Float
        var speed: Float
        var morph: Float
        var phase: Float
        var waveNumber: Float
        var wavePhase: Float
        var streamPhase: Float
    }

    /// Turns the shared heading toward a slowly wandering direction (and back
    /// toward the middle when the flock nears the edge), banks the sheet into
    /// the turn, and records the heading for the turn wave.
    private func steerBody(center: SIMD3<Float>, dt: Float, t: FlockTuning) -> Body {
        let w = Float(2 * Double.pi * Double(t.wanderSpeed) * time)
        var desired = SIMD3<Float>(
            sin(w * 0.7) + 0.6 * sin(w * 1.9 + 0.5),
            0.5 * sin(w * 1.1 + 1.0),
            sin(w * 0.9 + 2.0) + 0.6 * sin(w * 1.6 + 3.0)
        )
        // Room the center has before the body reaches the roam edge.
        let room = max(t.roamRadius * (1 - t.bodySize), 0.08)
        let off = simd_length(center)
        if off > room * 0.4 {
            desired -= center / max(off, 0.0001) * ((off - room * 0.4) / room) * 4
        }
        if simd_length(desired) < 0.0001 { desired = heading }
        desired = simd_normalize(desired)

        // Turn toward it at a limited rate (radians per second).
        let previous = heading
        let maxTurn: Float = 1.2 + 4 * t.wanderSpeed
        let cosA = min(max(simd_dot(heading, desired), -1), 1)
        let angle = acos(cosA)
        if angle > 0.0001 {
            let step = min(angle, maxTurn * dt)
            var axis = simd_cross(heading, desired)
            if simd_length(axis) < 0.0001 { axis = SIMD3(0, 1, 0) }
            heading = simd_normalize(simd_act(simd_quatf(angle: step, axis: simd_normalize(axis)), heading))
        }

        // Bank into the turn: the sheet's up leans toward the inside of the
        // turn. Its resting up is tilted toward the viewer, as if watching
        // from below, so the sheet reads as a broad shape that thins into a
        // ribbon when it banks edge-on.
        let turn = (heading - previous) / max(dt, 0.0001)
        let restUp = simd_normalize(SIMD3<Float>(0, 0.8, 0.6))
        var up = restUp + turn * 0.9
        up -= heading * simd_dot(up, heading)
        if simd_length(up) > 0.0001 {
            up = simd_normalize(up)
            sheetUp = simd_normalize(sheetUp + (up - sheetUp) * min(dt * 3, 1))
        }
        if simd_length(turn) > 0.05 {
            waveDir = simd_normalize(waveDir + (simd_normalize(turn) - waveDir) * min(dt * 4, 1))
        }

        if headingHistory.count < Self.historyLength {
            headingHistory.append(heading)
            historyTimes.append(time)
            historyHead = headingHistory.count - 1
        } else {
            historyHead = (historyHead + 1) % Self.historyLength
            headingHistory[historyHead] = heading
            historyTimes[historyHead] = time
        }

        var bodyUp = sheetUp - heading * simd_dot(sheetUp, heading)
        bodyUp = simd_length(bodyUp) > 0.0001 ? simd_normalize(bodyUp) : SIMD3(0, 1, 0)
        let across = simd_normalize(simd_cross(bodyUp, heading))
        let halfWidth = max(t.roamRadius * t.bodySize, 0.05)
        return Body(
            forward: heading, across: across, up: bodyUp,
            halfLength: halfWidth * 0.6,
            halfWidth: halfWidth,
            halfThickness: halfWidth * max(1 - 0.85 * t.flatness, 0.08),
            speed: (t.minSpeed + t.maxSpeed) * 0.5,
            morph: t.shapeMorph,
            phase: Float(time.truncatingRemainder(dividingBy: 10_000)) * (0.35 + 2 * t.wanderSpeed),
            waveNumber: 2.2 * Float.pi / halfWidth,
            wavePhase: Float(time.truncatingRemainder(dividingBy: 10_000)) * 4.5,
            streamPhase: Float(time.truncatingRemainder(dividingBy: 10_000)) * (0.12 + t.wanderSpeed))
    }

    /// Picks up a new shape (or its removal). Each bird gets its own spot,
    /// so the shape fills in evenly and every bird keeps its place.
    private func setShape(_ points: [SIMD2<Float>]?) {
        let n = positions.count
        if let points, !points.isEmpty {
            let changed = shapeSource.map { $0.count != points.count || $0.first != points.first } ?? true
            if changed || shapeTargets.count != n {
                shapeSource = points
                shapeTargets = (0..<n).map { i in
                    let q = points[i % points.count]
                    return SIMD3(q.x, q.y, Float.random(in: -0.08...0.08))
                }
            }
        } else {
            shapeSource = nil
        }
    }

    /// The shared heading as it was `secondsAgo` (newest if no history).
    private func pastHeading(secondsAgo: Double) -> SIMD3<Float> {
        guard !headingHistory.isEmpty, secondsAgo > 0 else { return heading }
        let count = headingHistory.count
        let target = time - secondsAgo
        // Times only fall going back from the newest, so halve the range
        // instead of walking it (this runs for every bird every frame).
        func index(_ back: Int) -> Int {
            let i = historyHead - back
            return i < 0 ? i + count : i
        }
        var lo = 0, hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if historyTimes[index(mid)] <= target { hi = mid } else { lo = mid + 1 }
        }
        return headingHistory[index(min(lo, count - 1))]
    }

    /// A random vector in [-1, 1]^3 from a cheap xorshift generator (the
    /// system generator is too slow to call for every bird every frame).
    private func randomUnit() -> SIMD3<Float> {
        func next() -> Float {
            rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
            return Float(rng >> 40) / Float(1 << 23) - 1
        }
        return SIMD3(next(), next(), next())
    }
}

private func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    guard b > a else { return x >= b ? 1 : 0 }
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}
