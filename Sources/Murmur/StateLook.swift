import Foundation

/// How the flock shows one of Claude Code's states: Murmur's own look for it,
/// a preset, or nothing at all.
enum StateLook: Equatable {
    case builtIn, unchanged
    case preset(FlockTuning)

    static let builtInName = "Built-in", unchangedName = "No change"
}

/// Blends the current settings toward a preset's, for the states that show
/// one. Remembers the last pair, so a settled look costs nothing per frame.
final class PresetBlend {
    /// What a preset doesn't bring along: the orb and how it answers the
    /// voices (Claude talking looks the same in every state), and the number
    /// of dots, which would start the flock afresh.
    static let kept: Set<String> = Set(SettingsCatalog.groups
        .filter { ["Orb", "Timing", "Listening"].contains($0.title) }
        .flatMap(\.settings).map(\.key)).union(["count"])
    private static let whole = Set(SettingsCatalog.all.filter(\.isInteger).map(\.key))

    private var base: FlockTuning?, goal: FlockTuning?
    private var baseValues: [String: Double] = [:], goalValues: [String: Double] = [:]
    private var settled: FlockTuning?

    /// `base` moved toward `goal` by `amount`, 0...1.
    func mix(_ base: FlockTuning, toward goal: FlockTuning, by amount: Float) -> FlockTuning {
        guard amount > 0 else { return base }
        if base != self.base { self.base = base; baseValues = Self.values(base); settled = nil }
        if goal != self.goal { self.goal = goal; goalValues = Self.values(goal); settled = nil }
        let done = amount > 0.998
        if done, let settled { return settled }
        var mixed: [String: Any] = [:]
        for (key, a) in baseValues {
            let b = Self.kept.contains(key) ? a : goalValues[key] ?? a
            let v = done ? b : a + (b - a) * Double(amount)
            mixed[key] = Self.whole.contains(key) ? Int(v.rounded()) as Any : v as Any
        }
        guard let data = try? JSONSerialization.data(withJSONObject: mixed),
              let result = try? JSONDecoder().decode(FlockTuning.self, from: data) else { return base }
        if done { settled = result }
        return result
    }

    private static func values(_ t: FlockTuning) -> [String: Double] {
        guard let data = try? JSONEncoder().encode(t),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return dict.compactMapValues { ($0 as? NSNumber)?.doubleValue }
    }
}
