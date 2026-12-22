import Foundation
import simd
import Observation

/// Every knob for the flock in one place. Units: the flock roams inside a
/// sphere of radius `roamRadius` (1.0 by default); the orb has radius
/// `orbRadius` in the same units. Times are in seconds.
struct FlockTuning: Codable, Equatable {
    // MARK: Particles
    var count: Int = 2500

    // MARK: Murmuration (when quiet)
    /// How far a bird looks for neighbors.
    var neighborRadius: Float = 0.16
    /// Birds closer than this push apart.
    var separationRadius: Float = 0.033169445
    /// Starlings track about 7 neighbors; more is smoother but slower.
    var maxNeighbors: Int = 2
    var separationWeight: Float = 0.8945122
    var alignmentWeight: Float = 2.5757706
    var cohesionWeight: Float = 0.0
    var minSpeed: Float = 0.32839513
    var maxSpeed: Float = 0.850898
    /// Soft wall: birds past this distance from center are steered back.
    var roamRadius: Float = 0.5933497
    var boundaryWeight: Float = 5.7454166
    /// The flock as a whole follows a slowly wandering point, which gives
    /// the big sweeping motions of a murmuration.
    var wanderPull: Float = 1.0368348
    var wanderSpeed: Float = 0.18821552
    /// Starling look: the flock is one body shaped like a flattened,
    /// wide ellipsoid that travels along a shared heading and banks into its
    /// turns. `bodySize` is its half-width as a fraction of `roamRadius`.
    var bodySize: Float = 0.6989495
    /// How thin the body is, like a sheet (0 = round, 1 = very flat).
    /// Banking tilts the sheet, so it thins into ribbons and opens out again.
    var flatness: Float = 0.23442708
    /// How firmly birds keep to the body's outline (sharp edges).
    var edgeTightness: Float = 3.4778717
    /// Seconds a turn takes to sweep across the flock. 0 = all turn at once.
    var turnWave: Float = 0.46546927
    /// How much the outline morphs into lobes and folds over time.
    var shapeMorph: Float = 1.2476246
    /// Bands of density rolling through the flock.
    var densityWaves: Float = 1.2476246
    /// Lanes of birds streaming past each other inside the flock.
    var streams: Float = 1.5345308
    /// Each bird's own slowly wandering drift, so it doesn't just copy the
    /// group. 0 (off) keeps the flock as tight as before.
    var drift: Float = 0.21211465
    /// How strongly birds hold a shape sent to the flock (0 is a faint hint).
    var shapePull: Float = 1.5
    /// How much the user's own voice (the microphone, when listening is on)
    /// makes the flock bounce. It never gathers the flock.
    var listenBounce: Float = 0.5
    /// How closely that bounce follows the user's syllables: 0 is a gentle
    /// sway over the phrase, 1 a quick bounce on each one.
    var listenSnap: Float = 0.7

    // MARK: Feel (the two big dials; each sets a blend of the sliders above)
    /// 0 calm (slow, smooth, rare turns) ... 1 chaotic (fast, restless).
    var chaos: Float = 0.93453074
    /// 0 tight (moves as one body) ... 1 loose (birds go their own way).
    var looseness: Float = 0.16316512
    /// How fast the flock moves, as a multiple of normal: same motion and
    /// shape, just slower or faster. 1 is normal.
    var timeScale: Float = 0.2725335

    // MARK: Gathering into the orb (when Claude talks)
    var orbRadius: Float = 0.30338868
    /// Loudness (0...1) where gathering starts and where it is complete.
    var gatherStart: Float = 0.033315297
    var gatherFull: Float = 0.30348462
    /// How fast the flock gathers when speech starts (smaller = snappier).
    var gatherAttack: Float = 0.06
    /// Top speed of particles while flying into the orb.
    var snapSpeed: Float = 8.886831
    /// After the voice drops below `gatherStart`, keep the orb together this
    /// long before releasing. Bridges the short pauses between words.
    var gatherHold: Float = 3.0
    /// How slowly the orb comes apart into the murmuration after the hold.
    var gatherRelease: Float = 3.0
    /// Spring pulling each particle to its spot on the orb.
    var springStrength: Float = 417.13266
    var springDamping: Float = 13.318201
    /// Speed of the swirl around the orb's axis while talking.
    var swirl: Float = 0.7792701
    /// Slow rotation of the orb itself (radians per second).
    var orbSpin: Float = 0.40292215
    /// Extra spin at full loudness, so the orb visibly turns faster as
    /// Claude talks louder.
    var spinWithVoice: Float = 0.40903452
    /// Bands of the orb spin at different speeds (top vs bottom), which
    /// makes particles flow past each other over the surface.
    var bandShear: Float = 1.7892208
    /// The largest the orb may grow when the voice swells it (world radius).
    /// Loud syllables approach this smoothly and never pass it.
    var orbMaxRadius: Float = 0.48691556
    /// How strongly the voice changes the orb's shape: swelling with
    /// loudness, surging out on louder syllables, bigger waves. 0 = off.
    var voiceShape: Float = 1.963247
    /// How far the orb jumps out with each syllable, by its loudness.
    var voiceBounce: Float = 0.1446896
    /// The bounce's curve: 1 follows loudness evenly, higher saves the big
    /// jumps for the loudest syllables, lower lets quiet ones jump too.
    var voiceCurve: Float = 1.0728172
    /// How fast the bounce falls back after each syllable (seconds).
    var voiceFall: Float = 0.28757864
    /// Waves rippling across the orb's surface, scaled by loudness.
    var ripple: Float = 0.14518581
    var rippleSpeed: Float = 3.0
    var rippleDetail: Float = 2.269993

    /// How far birds dart aside when the mouse pointer moves through the
    /// flock. 0 is off.
    var mouseReaction: Float = 0.5

    // MARK: Look
    var particleSize: Float = 2.218816
    /// How big the dots are while they're a flock, times `particleSize`.
    var flockDotSize: Float = 1

    /// The dots' size in points before any loudness boost, easing from the
    /// flock's size to the orb's as they gather.
    func dotSize(gather: Float) -> Float { particleSize * (flockDotSize + (1 - flockDotSize) * gather) }
    /// Extra particle size at full loudness (1 = double).
    var loudSizeBoost: Float = 0.66860217
    var quietBrightness: Float = 0.6857184
    var loudBrightness: Float = 1.0
    /// Soft glow behind the orb while talking.
    var glow: Float = 0.0
    var colorRed: Float = 1.0
    var colorGreen: Float = 0.0
    var colorBlue: Float = 0.0
    /// How far each dot's color strays from the picked color (hue,
    /// saturation, brightness), fixed per dot. 0 is one flat color.
    var colorVariation: Float = 1.0
    /// A band of extra light rolling through the flock with the density
    /// waves. 0 is off.
    var shimmer: Float = 1.5
    /// The color of that light.
    var shimmerRed: Float = 0.9948676
    var shimmerGreen: Float = 0.25790724
    var shimmerBlue: Float = 0.0
    /// How faint the back of the flock is (0 to 1); dots brighten quickly
    /// as they come forward.
    var depthFade: Float = 1.0
    /// A disc behind the dots: 0 is invisible, 1 solid.
    var backdropOpacity: Float = 1 - 0.12231111
    /// How much the backdrop blurs what's behind Murmur, 0 to 1. Murmur-only
    /// mode only: the normal window has its own glass.
    var backdropBlur: Float = 0
    /// The backdrop's surface: 0 is flat color, 1 poured paint with a shiny edge.
    var backdropLiquid: Float = 0
    /// How thick the liquid looks, times normal: 0 is a thin film.
    var liquidThickness: Float = 1
    /// How irregular a puddle the backdrop relaxes into while it's a flock.
    /// 0 keeps it a perfect circle.
    var puddleRandomness: Float = 0
    /// How much the puddle keeps morphing. 0 settles into one shape and holds.
    var puddleMotion: Float = 0
    /// How deeply the flock and its backdrop breathe while it's quiet.
    var breathing: Float = 0

    /// Breaths a minute.
    var breathingSpeed: Float = 12

    /// How big the breath makes the flock and its backdrop at this point in
    /// it (0...1), times their normal size: 10 percent either way at 1. In is
    /// a little quicker than out, and it fades away as the dots gather.
    func breath(at phase: Double, gather: Float) -> Float {
        guard breathing > 0 else { return 1 }
        let wave = phase < 0.4 ? -cos(.pi * phase / 0.4) : cos(.pi * (phase - 0.4) / 0.6)
        return 1 + 0.1 * breathing * Float(wave) * (1 - min(max(gather, 0), 1))
    }
    /// Extra points around the backdrop, past the farthest the dots reach.
    var backdropPadding: Float = 26.011944
    /// The same while it's a flock: from the flock's circle to the edge.
    var flockPadding: Float = 26.011944
    var backdropRed: Float = 0.0
    var backdropGreen: Float = 0.0
    var backdropBlue: Float = 0.0
}

/// Holds the live tuning, saved between launches so tweaks stick.
@MainActor
@Observable
final class FlockSettings {
    private static let key = "flockTuning"

    var tuning: FlockTuning {
        didSet { save() }
    }

    private static let versionKey = "flockTuningVersion"
    private static let currentVersion = 5

    /// Named snapshots of the tuning, in the order they were saved.
    private(set) var presets: [Preset] = []
    struct Preset: Identifiable {
        var name: String
        var tuning: FlockTuning
        var id: String { name }
    }
    private static let presetsKey = "flockPresets"

    init() {
        tuning = Self.load()
        migrate()
        loadPresets()
        // The preset in use when Murmur last quit, if it still exists.
        let saved = UserDefaults.standard.string(forKey: Self.activePresetKey)
        activePreset = saved.flatMap { tuning(ofPreset: $0) == nil ? nil : $0 } ?? matchingPresetName
    }

    /// The preset the sliders started from. Moving a slider doesn't clear
    /// it, so changes can be saved back to it. Nil if none was ever picked.
    private(set) var activePreset: String? {
        didSet { UserDefaults.standard.set(activePreset, forKey: Self.activePresetKey) }
    }
    private static let activePresetKey = "activePreset"

    /// Whether the sliders have moved since the active preset was loaded or saved.
    var presetEdited: Bool {
        guard let name = activePreset, let saved = tuning(ofPreset: name) else { return false }
        return saved != tuning
    }

    /// What to call the current settings: "Name", "Name (edited)" or "Custom".
    var presetLabel: String {
        guard let name = activePreset else { return "Custom" }
        return presetEdited ? "\(name) (edited)" : name
    }

    /// The saved preset that Save would update: the active one, if it has
    /// changes. Default is built in, so it's never updated.
    var presetToUpdate: String? {
        presetEdited && activePreset != "Default" ? activePreset : nil
    }

    private func tuning(ofPreset name: String) -> FlockTuning? {
        name == "Default" ? FlockTuning() : presets.first { $0.name == name }?.tuning
    }

    /// Drops the changes made since the active preset was loaded or saved.
    func revertToPreset() {
        if let name = activePreset, let saved = tuning(ofPreset: name) { tuning = saved }
    }

    /// Name of the preset the sliders match exactly, or nil if they've been
    /// changed since.
    var currentPresetName: String? {
        if let activePreset, !presetEdited { return activePreset }
        return matchingPresetName
    }

    private var matchingPresetName: String? {
        if tuning == FlockTuning() { return "Default" }
        return presets.last { $0.tuning == tuning }?.name
    }

    func apply(_ preset: Preset) {
        tuning = preset.tuning
        activePreset = preset.name
    }

    /// Saves the current tuning under `name`, replacing a preset of that name.
    func savePreset(named name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != "Default" else { return }
        if let i = presets.firstIndex(where: { $0.name == name }) {
            presets[i].tuning = tuning
        } else {
            presets.append(Preset(name: name, tuning: tuning))
        }
        savePresets()
        activePreset = name
    }

    /// What to show while Claude Code works, and while it waits for the user:
    /// a preset's name, `StateLook.builtInName` or `.unchangedName`. Saved,
    /// but not part of presets.
    var workingLook: String = UserDefaults.standard.string(forKey: "workingLook") ?? StateLook.builtInName {
        didSet { UserDefaults.standard.set(workingLook, forKey: "workingLook") }
    }
    var waitingLook: String = UserDefaults.standard.string(forKey: "waitingLook") ?? StateLook.builtInName {
        didSet { UserDefaults.standard.set(waitingLook, forKey: "waitingLook") }
    }
    var stateLookNames: [String] { [StateLook.builtInName, StateLook.unchangedName, "Default"] + presets.map(\.name) }

    /// The look by that name. A preset that's since been deleted gives the
    /// built-in one.
    func stateLook(_ name: String) -> StateLook {
        if name == StateLook.builtInName { return .builtIn }
        if name == StateLook.unchangedName { return .unchanged }
        return tuning(ofPreset: name).map(StateLook.preset) ?? .builtIn
    }

    func deletePreset(named name: String) {
        presets.removeAll { $0.name == name }
        savePresets()
        if activePreset == name { activePreset = matchingPresetName }
    }

    private func loadPresets() {
        guard let data = UserDefaults.standard.data(forKey: Self.presetsKey) else {
            // First run with presets: keep the user's current tweaks as one.
            if tuning != FlockTuning() { savePreset(named: "My tune") } else { savePresets() }
            return
        }
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        presets = list.compactMap { entry in
            guard let name = entry["name"] as? String,
                  let values = entry["tuning"] as? [String: Any],
                  let raw = try? JSONSerialization.data(withJSONObject: values),
                  let tuning = Self.decode(raw) else { return nil }
            return Preset(name: name, tuning: tuning)
        }
    }

    private func savePresets() {
        let list: [[String: Any]] = presets.compactMap { preset in
            guard let data = try? JSONEncoder().encode(preset.tuning),
                  let values = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return ["name": preset.name, "tuning": values]
        }
        if let data = try? JSONSerialization.data(withJSONObject: list) {
            UserDefaults.standard.set(data, forKey: Self.presetsKey)
        }
    }

    private static func load() -> FlockTuning {
        UserDefaults.standard.data(forKey: key).flatMap(decode) ?? FlockTuning()
    }

    /// Saved values laid over the current defaults, so knobs added in a
    /// newer version get their defaults instead of wiping saved tweaks.
    private static func decode(_ savedData: Data) -> FlockTuning? {
        let defaults = FlockTuning()
        guard let saved = try? JSONSerialization.jsonObject(with: savedData) as? [String: Any],
              let defaultData = try? JSONEncoder().encode(defaults),
              var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any]
        else { return defaults }
        // Saved before the shimmer had a color and the flock a backdrop:
        // keep that look (white, none) rather than take today's defaults.
        for (key, before) in ["shimmerRed": 1.0, "shimmerGreen": 1, "shimmerBlue": 1, "backdropOpacity": 0]
        where saved[key] == nil { merged[key] = before }
        merged.merge(saved) { _, new in new }
        // The backdrop's slider used to run the other way.
        if saved["backdropOpacity"] == nil, let old = (saved["backdropTransparency"] as? NSNumber)?.floatValue {
            merged["backdropOpacity"] = 1 - old
        }
        // One padding used to do for both the orb and the flock.
        if saved["flockPadding"] == nil, let both = saved["backdropPadding"] { merged["flockPadding"] = both }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              let tuning = try? JSONDecoder().decode(FlockTuning.self, from: mergedData)
        else { return defaults }
        return tuning
    }

    /// One-time updates to saved values when a default changes, applied only
    /// if the user never moved that slider away from the old default.
    private func migrate() {
        let version = UserDefaults.standard.integer(forKey: Self.versionKey)
        if version < 2, tuning.gatherRelease == 1.5 {
            tuning.gatherRelease = FlockTuning().gatherRelease
        }
        if version < 3 {
            let new = FlockTuning()
            if tuning.gatherAttack == 0.25 { tuning.gatherAttack = new.gatherAttack }
            if tuning.springStrength == 10 { tuning.springStrength = new.springStrength }
            if tuning.springDamping == 3.5 { tuning.springDamping = new.springDamping }
        }
        if version < 4 {
            let new = FlockTuning()
            // The voice now shows in the shape, so color and size change less.
            if tuning.swirl == 0.8 { tuning.swirl = new.swirl }
            if tuning.loudSizeBoost == 0.8 { tuning.loudSizeBoost = new.loudSizeBoost }
            if tuning.quietBrightness == 0.55 { tuning.quietBrightness = new.quietBrightness }
            if tuning.loudBrightness == 1.0 { tuning.loudBrightness = new.loudBrightness }
        }
        if version < 5, tuning.gatherHold == 1.2 {
            // Paul wants a longer pause before the flock lets go.
            tuning.gatherHold = FlockTuning().gatherHold
        }
        UserDefaults.standard.set(Self.currentVersion, forKey: Self.versionKey)
    }

    /// Whether the tuning window is open. Saved, so it reopens at launch.
    var showTuningPanel: Bool = UserDefaults.standard.bool(forKey: "showTuningPanel") {
        didSet {
            UserDefaults.standard.set(showTuningPanel, forKey: "showTuningPanel")
            if showTuningPanel != oldValue { onTuningPanelChange?(showTuningPanel) }
        }
    }

    /// The tuning panel's open tab. Saved, not part of presets.
    var tuningTab: TuningTab = UserDefaults.standard.string(forKey: "tuningTab")
        .flatMap(TuningTab.init(rawValue:)) ?? .feel {
        didSet { UserDefaults.standard.set(tuningTab.rawValue, forKey: "tuningTab") }
    }

    /// Show outlines of the orb's and the flock's maximum size on screen.
    /// A view option, not part of the tuning or presets.
    var showSizeGuides: Bool = UserDefaults.standard.bool(forKey: "showSizeGuides") {
        didSet { UserDefaults.standard.set(showSizeGuides, forKey: "showSizeGuides") }
    }

    /// Murmur-only mode: just the flock, on a see-through, borderless window
    /// floating above other windows. Not saved: Murmur always opens normally.
    var murmurOnly: Bool = false {
        didSet { if murmurOnly != oldValue { onMurmurOnlyChange?(murmurOnly) } }
    }
    /// The normal window's background. Saved, but not part of presets.
    /// Murmur-only mode has no background, whatever this says.
    var windowBackground = WindowBackground.saved {
        didSet {
            UserDefaults.standard.set(windowColor.hex, forKey: "windowColor")
            UserDefaults.standard.set(windowBackground.rawValue, forKey: "windowBackground")
            if windowBackground != oldValue { onWindowBackgroundChange?(windowBackground) }
        }
    }
    /// The solid background's color, or the frosted glass's tint.
    var windowColor = WindowColor.saved {
        didSet { UserDefaults.standard.set(windowColor.hex, forKey: "windowColor") }
    }
    @ObservationIgnored var onWindowBackgroundChange: ((WindowBackground) -> Void)?
    /// The app delegate opens and closes the tuning window.
    @ObservationIgnored var onTuningPanelChange: ((Bool) -> Void)?

    /// How strong the frosted glass's tint is: 0 is just the blur, 1 hides
    /// what's behind the window. Saved, not part of presets.
    var glassOpacity: Double = UserDefaults.standard.object(forKey: "glassOpacity") as? Double ?? 0.45 {
        didSet { UserDefaults.standard.set(glassOpacity, forKey: "glassOpacity") }
    }

    /// How much the frosted glass blurs what's behind the window: 0 is
    /// clear glass, 1 is the heaviest blur. Saved, not part of presets.
    var glassBlur: Double = UserDefaults.standard.object(forKey: "glassBlur") as? Double ?? 0.55 {
        didSet {
            UserDefaults.standard.set(glassBlur, forKey: "glassBlur")
            if glassBlur != oldValue { onGlassBlurChange?(glassBlur) }
        }
    }
    @ObservationIgnored var onGlassBlurChange: ((Double) -> Void)?
    @ObservationIgnored var onBackdropBlurChange: ((Double) -> Void)?

    /// The app delegate restyles the window when murmur-only mode changes.
    @ObservationIgnored var onMurmurOnlyChange: ((Bool) -> Void)?

    /// The shape the flock is loosely forming (an SF Symbol name), or nil
    /// for the free murmuration. Not saved and not part of presets.
    private(set) var shapeName: String?
    /// Points spread over the shape, its larger side spanning -1...1.
    private(set) var shapePoints: [SIMD2<Float>]?

    /// Forms the named SF Symbol. Returns false (and changes nothing) if
    /// there's no symbol with that name.
    @discardableResult
    func formShape(symbol: String) -> Bool {
        guard let pts = ShapeSampler.points(symbol: symbol) else { return false }
        shapeName = symbol
        shapePoints = pts
        return true
    }

    func clearShape() {
        shapeName = nil
        shapePoints = nil
    }

    /// The size guides show when switched on, in the window and in murmur-only mode.
    var guidesVisible: Bool { showSizeGuides }

    func reset() {
        tuning = FlockTuning()
        activePreset = "Default"
    }

    /// All settings as a key → number dictionary (keys as in SettingsCatalog).
    var values: [String: Double] {
        guard let data = try? JSONEncoder().encode(tuning),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return dict.compactMapValues { ($0 as? NSNumber)?.doubleValue }
    }

    func value(_ key: String) -> Double { values[key] ?? 0 }

    /// Sets any subset of settings by key, clamped to each slider's range.
    /// Returns the keys that aren't settings (nothing is changed for those).
    @discardableResult
    func set(_ updates: [String: Double]) -> [String] {
        var unknown: [String] = []
        guard let data = try? JSONEncoder().encode(tuning),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return Array(updates.keys) }
        // Feel dials first, so a slider set in the same call wins over the
        // dial's blend for that one slider.
        for (dial, targets) in SettingsCatalog.macros {
            guard let raw = updates[dial], raw.isFinite else { continue }
            let x = Swift.min(Swift.max(raw, 0), 1)
            for t in targets {
                let info = SettingsCatalog.info(t.key)
                let v = t.at0 + (t.at1 - t.at0) * x
                dict[t.key] = Swift.min(Swift.max(v, info?.min ?? v), info?.max ?? v)
            }
        }
        for (key, raw) in updates {
            guard let info = SettingsCatalog.info(key), raw.isFinite else { unknown.append(key); continue }
            let v = Swift.min(Swift.max(raw, info.min), info.max)
            dict[key] = info.isInteger ? Int(v.rounded()) as Any : v as Any
        }
        if let merged = try? JSONSerialization.data(withJSONObject: dict),
           let new = try? JSONDecoder().decode(FlockTuning.self, from: merged), new != tuning {
            tuning = new
        }
        return unknown
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tuning) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
