import Foundation
import QuartzCore
import simd

/// What Claude Code is doing, told to Murmur by the plugin's hooks (or any
/// MCP client) and shown as a temporary look on top of the settings. It never
/// changes the settings or presets, and the voice always wins: the look
/// fades out as the dots gather into the orb.
@MainActor
final class ClaudeActivity {
    static let shared = ClaudeActivity()

    enum State: String {
        case idle, thinking, waiting
    }

    /// What a session can report. `resumed` only ends a wait (a subagent
    /// carrying on, say); it doesn't start the session thinking. `thinking`
    /// and `resumed` end only the wait they belong to: see `report`.
    enum Report: String, CaseIterable {
        case thinking, waiting, resumed, done
    }

    /// Something the user has to answer: which tool call asked, and in which
    /// subagent ("" for the main conversation). Tools run side by side, so
    /// another one finishing mustn't end it.
    private struct Wait: Hashable {
        var agent: String
        var tool: String
    }
    private struct Session {
        var thinking = false
        var waits: Set<Wait> = []
        var waiting: Bool { !waits.isEmpty }
        var updated: Double
    }
    private var sessions: [String: Session] = [:]
    /// When anything last reported a state, or nil since Murmur opened.
    private(set) var lastHeard: Double?
    /// With no word from a session for this long, drop its state, in case
    /// its "done" never came. Waiting for a person can take a lot longer.
    private static let thinkingLimit = 300.0, waitingLimit = 1800.0

    /// With a tool named, `thinking` and `resumed` end only that tool's wait.
    /// Without one (a new prompt, or a whole batch of tools finished) they end
    /// all of that agent's waits, including one whose tool never ran because
    /// the user said no. `done` ends everything in the session.
    func report(_ report: Report, session id: String, agent: String = "", tool: String = "",
                now: Double = CACurrentMediaTime()) {
        lastHeard = now
        var s = sessions[id] ?? Session(updated: now)
        s.updated = now
        func endWaits() {
            s.waits = s.waits.filter { $0.agent != agent || (!tool.isEmpty && $0.tool != tool) }
        }
        switch report {
        case .thinking: s.thinking = true; endWaits()
        case .waiting: s.waits.insert(Wait(agent: agent, tool: tool))
        case .resumed: endWaits()
        case .done: sessions[id] = nil; return
        }
        sessions[id] = s.thinking || s.waiting ? s : nil
    }

    /// Any session waiting for the user counts first, then any thinking.
    func state(now: Double = CACurrentMediaTime()) -> State {
        if sessions.isEmpty { return .idle }
        sessions = sessions.filter { now - $0.value.updated < ($0.value.waiting ? Self.waitingLimit : Self.thinkingLimit) }
        if sessions.values.contains(where: \.waiting) { return .waiting }
        return sessions.isEmpty ? .idle : .thinking
    }

    // MARK: The look

    /// How far each look has faded in, 0...1.
    private var thinking: Float = 0, waiting: Float = 0
    /// The same for the breathing, which only the built-in look has.
    private var breath: Float = 0
    private var phase = 0.0
    /// How gathered into the orb the dots were in the last frame.
    private var gather: Float = 0
    private var lastTime: Double?

    /// The settings with the current state's look laid over them. Call once
    /// a frame.
    func look(_ t: FlockTuning, working: StateLook = .builtIn, waiting: StateLook = .builtIn,
              now: Double) -> FlockTuning {
        let dt = min(max(now - (lastTime ?? now), 0), 0.1)
        lastTime = now
        let state = state(now: now)
        let ease = Float(1 - exp(-dt / 0.5))
        func fade(_ value: inout Float, on: Bool) {
            value += ((on ? 1 : 0) - value) * ease
            if !on, value < 0.002 { value = 0 }
        }
        fade(&thinking, on: state == .thinking)
        fade(&self.waiting, on: state == .waiting)
        fade(&breath, on: state == .thinking && working == .builtIn)
        guard thinking > 0 || self.waiting > 0 else { phase = 0; return t }
        phase += dt

        var t = t
        // The orb keeps its own look.
        show(working, by: thinking * (1 - gather), in: &t, blend: workingBlend, builtIn: Self.work)
        show(waiting, by: self.waiting * (1 - gather), in: &t, blend: waitingBlend, builtIn: wait)
        return t
    }

    private let workingBlend = PresetBlend(), waitingBlend = PresetBlend()

    private func show(_ look: StateLook, by amount: Float, in t: inout FlockTuning, blend: PresetBlend,
                      builtIn: (inout FlockTuning, Float) -> Void) {
        guard amount > 0 else { return }
        switch look {
        case .builtIn: builtIn(&t, amount)
        case .preset(let goal): t = blend.mix(t, toward: goal, by: amount)
        case .unchanged: break
        }
    }

    private static func mix(_ value: inout Float, _ goal: Float, _ amount: Float) { value += (goal - value) * amount }

    /// Thinking: blue, a tighter body, churning faster, with more sparkle.
    /// The color is what says it's Claude working and not a changed setting,
    /// so the shimmer turns pale blue too.
    private static func work(_ t: inout FlockTuning, _ amount: Float) {
        mix(&t.timeScale, max(min(t.timeScale * 2 + 0.4, 1.6), t.timeScale), amount)
        mix(&t.bodySize, t.bodySize * 0.7, amount)
        mix(&t.streams, max(t.streams, 1.8), amount)
        mix(&t.shimmer, max(t.shimmer, 1), amount)
        mix(&t.colorRed, 0.12, amount)
        mix(&t.colorGreen, 0.5, amount)
        mix(&t.colorBlue, 1, amount)
        mix(&t.colorVariation, 0.3, amount)
        mix(&t.shimmerRed, 0.65, amount)
        mix(&t.shimmerGreen, 0.8, amount)
        mix(&t.shimmerBlue, 1, amount)
    }

    /// Waiting: nearly still, all amber, brightening and dimming slowly.
    private func wait(_ t: inout FlockTuning, _ amount: Float) {
        Self.mix(&t.timeScale, 0.05, amount)
        Self.mix(&t.colorRed, 1, amount)
        Self.mix(&t.colorGreen, 0.68, amount)
        Self.mix(&t.colorBlue, 0.08, amount)
        Self.mix(&t.colorVariation, 0.15, amount)
        Self.mix(&t.shimmer, 0, amount)
        Self.mix(&t.quietBrightness, 0.75 + 0.25 * Float(sin(phase * 2 * .pi * 0.5)), amount)
    }

    /// Thinking's own look also breathes: the flock draws in and eases out around its
    /// own center. The orb is left alone.
    func breathe(_ snapshot: FlockSimulation.Snapshot) -> FlockSimulation.Snapshot {
        gather = snapshot.gather
        let amount = breath * (1 - gather)
        guard amount > 0.001, !snapshot.positions.isEmpty else { return snapshot }
        var s = snapshot
        let center = s.positions.reduce(SIMD3<Float>(), +) / Float(s.positions.count)
        let scale = 1 - amount * (0.10 + 0.10 * Float(sin(phase * 2 * .pi * 0.6)))
        for i in s.positions.indices { s.positions[i] = center + (s.positions[i] - center) * scale }
        return s
    }
}
