import Foundation

/// Every tuning setting, grouped as in the tuning panel. The panel and the
/// MCP server both read this, so the two always agree on names, ranges and
/// descriptions.
struct SettingInfo: Sendable, Identifiable {
    /// The FlockTuning property name (and JSON key).
    let key: String
    let label: String
    let min: Double
    let max: Double
    let isInteger: Bool
    let help: String
    var id: String { key }
}

struct SettingGroup: Sendable, Identifiable {
    let title: String
    let explanation: String
    let settings: [SettingInfo]
    var id: String { title }
}

enum SettingsCatalog {
    static let groups: [SettingGroup] = [
        SettingGroup(title: "Feel", explanation: "The main dials. Calm to Chaotic and Tight to Loose each move a set of the sliders in the other tabs together, in a blend that works, so you tune the feel instead of the physics.", settings: [
            SettingInfo(key: "chaos", label: "Calm to Chaotic", min: 0, max: 1, isInteger: false,
                        help: "Left is slow and smooth with gentle, rare turns. Right is fast and restless with sharp turns and strong waves. Sets Min and Max speed, Wander speed, Turn wave, Density waves, Shape morph and Streams."),
            SettingInfo(key: "looseness", label: "Tight to Loose", min: 0, max: 1, isInteger: false,
                        help: "Left moves as one tight body that turns together. Right lets each bird drift its own way in a looser, wider flock. Sets Alignment, Wander pull, Bird drift, Edge tightness and Body size."),
            SettingInfo(key: "timeScale", label: "Speed", min: 0.1, max: 2, isInteger: false,
                        help: "Plays the whole flock slower or faster, doing exactly what it's doing: 1 is normal, 0.5 is half speed, 2 is double. Leaves the other sliders alone, and the orb still answers the voice right away."),
            SettingInfo(key: "count", label: "Dots", min: 200, max: 4000, isInteger: true,
                        help: "How many dots (birds) there are. More looks richer but uses more CPU. Changing it starts the flock afresh."),
        ]),
        SettingGroup(title: "Flock", explanation: "How the dots move while Claude is quiet: the murmuration.", settings: [
            SettingInfo(key: "mouseReaction", label: "Mouse reaction", min: 0, max: 1, isInteger: false,
                        help: "How far the birds dart aside when you move the mouse through the flock. They drift back when it passes or stops. 0 turns it off."),
            SettingInfo(key: "separationWeight", label: "Separation", min: 0, max: 8, isInteger: false,
                        help: "How hard birds push away from neighbors that get too close. Higher spreads the flock out."),
            SettingInfo(key: "alignmentWeight", label: "Alignment", min: 0, max: 5, isInteger: false,
                        help: "How much each bird copies its neighbors' direction. Higher makes the flock turn together, in sweeping waves."),
            SettingInfo(key: "cohesionWeight", label: "Cohesion", min: 0, max: 5, isInteger: false,
                        help: "How much birds steer toward their neighbors. Higher makes tighter clumps."),
            SettingInfo(key: "neighborRadius", label: "Neighbor radius", min: 0.04, max: 0.4, isInteger: false,
                        help: "How far each bird looks for neighbors. Larger means bigger groups move as one."),
            SettingInfo(key: "separationRadius", label: "Personal space", min: 0.01, max: 0.2, isInteger: false,
                        help: "How close neighbors can get before Separation pushes them apart."),
            SettingInfo(key: "maxNeighbors", label: "Neighbors tracked", min: 1, max: 30, isInteger: true,
                        help: "How many neighbors each bird pays attention to. Real starlings track about 7."),
            SettingInfo(key: "minSpeed", label: "Min speed", min: 0, max: 1.5, isInteger: false,
                        help: "The slowest a bird ever flies. Keeps the flock from stalling."),
            SettingInfo(key: "maxSpeed", label: "Max speed", min: 0.1, max: 2.5, isInteger: false,
                        help: "The fastest a bird flies in the murmuration."),
            SettingInfo(key: "roamRadius", label: "Roam radius", min: 0.4, max: 1.6, isInteger: false,
                        help: "How big an area the flock wanders in, relative to the screen (1 = about a third of the screen's height across). Resizing the window doesn't change it."),
            SettingInfo(key: "boundaryWeight", label: "Wall strength", min: 0, max: 8, isInteger: false,
                        help: "How firmly birds are turned back at the edge of the roam area."),
            SettingInfo(key: "wanderPull", label: "Wander pull", min: 0, max: 3, isInteger: false,
                        help: "How closely birds follow the flock's shared heading. Higher means the whole flock wheels together in bolder sweeps."),
            SettingInfo(key: "wanderSpeed", label: "Wander speed", min: 0, max: 0.5, isInteger: false,
                        help: "How often the flock changes direction. Higher means more frequent turns."),
            SettingInfo(key: "bodySize", label: "Body size", min: 0.2, max: 1, isInteger: false,
                        help: "How wide the flock's body is, as a share of the roam area. Smaller leaves more room to sweep around."),
            SettingInfo(key: "flatness", label: "Flatness", min: 0, max: 1, isInteger: false,
                        help: "How thin the flock is, like a sheet. As it banks into turns the sheet tilts, folding into thin dark ribbons and opening out again. 0 is a round cloud."),
            SettingInfo(key: "edgeTightness", label: "Edge tightness", min: 0, max: 8, isInteger: false,
                        help: "How firmly birds keep to the flock's outline. Higher gives the crisp edge of a real murmuration; 0 lets it scatter."),
            SettingInfo(key: "turnWave", label: "Turn wave (s)", min: 0, max: 2, isInteger: false,
                        help: "How long a turn takes to ripple across the flock, from the birds on the inside of the turn to the rest. Makes the waves of density. 0 turns everyone at once."),
            SettingInfo(key: "shapeMorph", label: "Shape morph", min: 0, max: 1.5, isInteger: false,
                        help: "How much the flock's outline changes shape over time, growing lobes and folding. 0 keeps a smooth oval."),
            SettingInfo(key: "densityWaves", label: "Density waves", min: 0, max: 1.5, isInteger: false,
                        help: "Bands of tightly packed birds that roll through the flock, the dark pulses of a real murmuration. 0 turns them off."),
            SettingInfo(key: "streams", label: "Streams", min: 0, max: 2, isInteger: false,
                        help: "Lanes of birds that flow past each other inside the flock, circling slowly while the flock keeps its shape. 0 turns them off."),
            SettingInfo(key: "shapePull", label: "Shape pull", min: 0, max: 3, isInteger: false,
                        help: "When the flock is sent a shape (an SF Symbol, over MCP), how strongly the birds hold it: low is a loose hint they swirl around, high is a crisp outline. They keep moving either way."),
            SettingInfo(key: "drift", label: "Bird drift", min: 0, max: 1.5, isInteger: false,
                        help: "How much each bird wanders off on its own random path instead of copying the group, so the flock looks looser and less in lockstep. 0 turns it off."),
            SettingInfo(key: "breathing", label: "Breathing amount", min: 0, max: 1, isInteger: false,
                        help: "How deeply the flock and its backdrop breathe while it's quiet: a slow swell and settle. 0 is off. It fades away as the orb forms."),
            SettingInfo(key: "breathingSpeed", label: "Breathing speed", min: 3, max: 40, isInteger: false,
                        help: "How fast they breathe, in breaths a minute. 12 is calm, like someone resting. Needs Breathing amount above 0."),
        ]),
        SettingGroup(title: "Orb", explanation: "How the orb looks and moves while Claude talks.", settings: [
            SettingInfo(key: "gatherStart", label: "Gather starts at", min: 0, max: 0.5, isInteger: false,
                        help: "How loud the voice must be (the 0-100 readout ÷ 100) before the flock starts to gather."),
            SettingInfo(key: "gatherFull", label: "Fully gathered at", min: 0.05, max: 1, isInteger: false,
                        help: "Loudness at which the flock is pulled fully into the orb."),
            SettingInfo(key: "orbRadius", label: "Orb size", min: 0.1, max: 0.8, isInteger: false,
                        help: "Size of the orb, relative to the screen. Resizing the window doesn't change it."),
            SettingInfo(key: "orbMaxRadius", label: "Orb max size", min: 0.1, max: 1.4, isInteger: false,
                        help: "The biggest the orb can get when Claude is loud. Louder syllables swell toward this and never pass it. Relative to the screen; never smaller than Orb size."),
            SettingInfo(key: "voiceShape", label: "Voice shape reaction", min: 0, max: 3, isInteger: false,
                        help: "How much Claude's voice changes the orb's shape: it swells with loudness, surges outward on louder syllables, and its waves grow. 0 turns this off."),
            SettingInfo(key: "voiceBounce", label: "Voice bounce", min: 0, max: 2, isInteger: false,
                        help: "How far the orb jumps out with each syllable. Louder syllables jump farther, up to Orb max size. 0 turns the bounce off."),
            SettingInfo(key: "voiceCurve", label: "Bounce curve", min: 0.4, max: 3, isInteger: false,
                        help: "How the bounce answers volume. 1 follows it evenly. Higher is punchier: only the loudest syllables jump far. Lower lets quiet ones jump too."),
            SettingInfo(key: "voiceFall", label: "Bounce fall (s)", min: 0.02, max: 0.4, isInteger: false,
                        help: "How quickly the orb drops back after each syllable. Smaller is snappier, larger is rounder and smoother."),
            SettingInfo(key: "orbSpin", label: "Orb spin", min: -2, max: 2, isInteger: false,
                        help: "How fast the orb turns even at low volume. Negative spins the other way."),
            SettingInfo(key: "spinWithVoice", label: "Spin with voice", min: 0, max: 5, isInteger: false,
                        help: "Extra spin added as Claude gets louder."),
            SettingInfo(key: "bandShear", label: "Band shear", min: 0, max: 2, isInteger: false,
                        help: "Makes the top and bottom of the orb spin at different speeds, so particles flow past each other."),
            SettingInfo(key: "swirl", label: "Swirl", min: 0, max: 4, isInteger: false,
                        help: "Sideways push around the orb, on top of the spin. High values smear the sphere out of shape."),
            SettingInfo(key: "ripple", label: "Ripple", min: 0, max: 0.8, isInteger: false,
                        help: "How much waves bulge the orb's surface in and out. Grows with the voice."),
            SettingInfo(key: "rippleSpeed", label: "Ripple speed", min: 0, max: 10, isInteger: false,
                        help: "How fast the waves travel across the surface."),
            SettingInfo(key: "rippleDetail", label: "Ripple detail", min: 0.5, max: 6, isInteger: false,
                        help: "How many waves there are. Low is a few big swells, high is many small ripples."),
        ]),
        SettingGroup(title: "Timing", explanation: "How fast the flock snaps into the orb, how long it holds, and how slowly it lets go.", settings: [
            SettingInfo(key: "gatherAttack", label: "Gather time (s)", min: 0.01, max: 1, isInteger: false,
                        help: "How fast the flock commits to the orb when Claude starts talking. Smaller is snappier."),
            SettingInfo(key: "snapSpeed", label: "Snap speed", min: 0.5, max: 15, isInteger: false,
                        help: "Top speed of particles flying into the orb. Higher snaps together faster."),
            SettingInfo(key: "springStrength", label: "Spring", min: 5, max: 600, isInteger: false,
                        help: "How hard each particle is pulled to its spot on the orb. Higher is faster and tighter."),
            SettingInfo(key: "springDamping", label: "Spring damping", min: 0, max: 60, isInteger: false,
                        help: "Calms the pull so particles settle instead of bouncing. Too low wobbles, too high is sluggish."),
            SettingInfo(key: "gatherHold", label: "Hold after voice stops (s)", min: 0, max: 30, isInteger: false,
                        help: "How long the orb stays together after the voice goes quiet. Bridges pauses between words."),
            SettingInfo(key: "gatherRelease", label: "Release time (s)", min: 0.1, max: 8, isInteger: false,
                        help: "After the hold, how many seconds the orb takes to fade back into the murmuration. Higher is gentler."),
        ]),
        SettingGroup(title: "Look", explanation: "The dots' size, brightness, glow and color, and the backdrop behind them (the number of dots is in the Feel tab).", settings: [
            SettingInfo(key: "particleSize", label: "Particle size", min: 0.5, max: 8, isInteger: false,
                        help: "Size of each particle."),
            SettingInfo(key: "flockDotSize", label: "Flock dot size", min: 0.5, max: 3, isInteger: false,
                        help: "How big the dots are while they fly as a flock, compared with Particle size. 1 is the same, 2 is twice as big. The orb's dots don't change; they ease between the two as the orb forms."),
            SettingInfo(key: "loudSizeBoost", label: "Loud size boost", min: 0, max: 4, isInteger: false,
                        help: "How much particles grow when Claude is loud."),
            SettingInfo(key: "quietBrightness", label: "Quiet brightness", min: 0, max: 1, isInteger: false,
                        help: "Brightness of the particles when it's silent."),
            SettingInfo(key: "loudBrightness", label: "Loud brightness", min: 0, max: 1, isInteger: false,
                        help: "Brightness at full loudness."),
            SettingInfo(key: "glow", label: "Glow", min: 0, max: 2, isInteger: false,
                        help: "Strength of the soft halo behind the orb while Claude talks."),
            SettingInfo(key: "colorRed", label: "Red", min: 0, max: 1, isInteger: false,
                        help: "Particle color: red amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "colorGreen", label: "Green", min: 0, max: 1, isInteger: false,
                        help: "Particle color: green amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "colorBlue", label: "Blue", min: 0, max: 1, isInteger: false,
                        help: "Particle color: blue amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "colorVariation", label: "Color variation", min: 0, max: 1, isInteger: false,
                        help: "Gives each dot its own slight shade of the picked color (a little warmer or cooler, lighter or darker), so the flock isn't one flat color. 0 is one color."),
            SettingInfo(key: "depthFade", label: "Depth fade", min: 0, max: 1, isInteger: false,
                        help: "How see-through the dots at the back of the flock are, so it looks deep. Only the farthest are darkest; dots brighten quickly as they come forward. 0 is flat, 1 makes the very back nearly vanish."),
            SettingInfo(key: "shimmer", label: "Shimmer", min: 0, max: 1.5, isInteger: false,
                        help: "A band of extra light that rolls through the flock with the density waves, like light catching wings. 0 turns it off."),
            SettingInfo(key: "shimmerRed", label: "Shimmer red", min: 0, max: 1, isInteger: false,
                        help: "Shimmer (sparkle) color: red amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "shimmerGreen", label: "Shimmer green", min: 0, max: 1, isInteger: false,
                        help: "Shimmer (sparkle) color: green amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "shimmerBlue", label: "Shimmer blue", min: 0, max: 1, isInteger: false,
                        help: "Shimmer (sparkle) color: blue amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "backdropRed", label: "Backdrop red", min: 0, max: 1, isInteger: false,
                        help: "Backdrop color: red amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "backdropGreen", label: "Backdrop green", min: 0, max: 1, isInteger: false,
                        help: "Backdrop color: green amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "backdropBlue", label: "Backdrop blue", min: 0, max: 1, isInteger: false,
                        help: "Backdrop color: blue amount (0-1). The panel shows the three as one color picker."),
            SettingInfo(key: "backdropOpacity", label: "Backdrop opacity", min: 0, max: 1, isInteger: false,
                        help: "How solid the round backdrop behind the dots is, in the normal window and murmur-only mode. 0 hides it, 1 is fully solid."),
            SettingInfo(key: "backdropBlur", label: "Backdrop blur", min: 0, max: 1, isInteger: false,
                        help: "Blurs whatever is behind the backdrop, like frosted glass in its shape, in murmur-only mode (the normal window has its own glass). Lower Backdrop opacity to see through it: around 0.4 tints the glass. 0 is no blur."),
            SettingInfo(key: "backdropLiquid", label: "Backdrop liquid", min: 0, max: 1, isInteger: false,
                        help: "Makes the backdrop look like a puddle of poured paint in its own color (oil in black): flat in the middle, with a shiny, rounded edge that creeps very slowly. 0 is flat color. Backdrop opacity has to be above 0 to see it."),
            SettingInfo(key: "liquidThickness", label: "Liquid thickness", min: 0, max: 2, isInteger: false,
                        help: "How thick the liquid looks, by how wide its shiny edge is. 0 is a very thin puddle with a fine line around it, 1 is normal, 2 is thick. Needs Backdrop liquid above 0."),
            SettingInfo(key: "puddleRandomness", label: "Puddle randomness", min: 0, max: 1, isInteger: false,
                        help: "After Claude stops talking, the backdrop slowly relaxes from a circle into a puddle, a different one each time, and pulls back into a perfect circle for the orb. This is how irregular the puddle is, not how far it spreads: low is a soft oval, high is a wavy splat with round lobes. 0 keeps it a circle."),
            SettingInfo(key: "puddleMotion", label: "Puddle motion", min: 0, max: 1, isInteger: false,
                        help: "How much the puddle keeps slowly morphing and shifting while it's a flock. 0 flows out to one shape and holds still. Needs Puddle randomness above 0."),
            SettingInfo(key: "backdropPadding", label: "Orb padding", min: 0, max: 150, isInteger: false,
                        help: "Space, in points, between the orb and the backdrop's edge. The backdrop hugs the orb while Claude talks, growing and shrinking with it."),
            SettingInfo(key: "flockPadding", label: "Flock padding", min: 0, max: 150, isInteger: false,
                        help: "Space, in points, between the circle the flock flies in and the backdrop's edge. 0 lets the dots fly right up to it. Dots never leave the backdrop: it grows if they swell past the edge. A puddle spreads out from here, so it leaves more room."),
        ]),
        SettingGroup(title: "Listening", explanation: "The flock swells and springs back lightly while you talk, to show it's listening. It never gathers into the orb; that stays Claude's. It answers voices, not other noise. Nothing is recorded.", settings: [
            SettingInfo(key: "listenBounce", label: "Listening bounce", min: 0, max: 1.5, isInteger: false,
                        help: "How much the flock swells and springs back while you talk, when \"Bounce when I talk\" is on. 0 turns the bounce off."),
            SettingInfo(key: "listenSnap", label: "Listening snappiness", min: 0, max: 1, isInteger: false,
                        help: "How quickly the flock answers you. 0 is a gentle sway that follows the whole phrase, 1 a quick bounce on each syllable."),
        ]),
    ]

    static let all: [SettingInfo] = groups.flatMap(\.settings)
    static func info(_ key: String) -> SettingInfo? { all.first { $0.key == key } }

    /// The Feel dials: what each sets, from its 0 end to its 1 end.
    static let macros: [String: [(key: String, at0: Double, at1: Double)]] = [
        "chaos": [
            ("minSpeed", 0.02, 0.35), ("maxSpeed", 0.15, 0.9), ("wanderSpeed", 0.02, 0.2),
            ("turnWave", 1.4, 0.4), ("densityWaves", 0.5, 1.3), ("shapeMorph", 0.5, 1.3),
            ("streams", 0.6, 1.6),
        ],
        "looseness": [
            ("alignmentWeight", 3.0, 0.4), ("wanderPull", 1.2, 0.2), ("drift", 0, 1.3),
            ("edgeTightness", 4.0, 0.8), ("bodySize", 0.65, 0.95),
        ],
    ]
}
