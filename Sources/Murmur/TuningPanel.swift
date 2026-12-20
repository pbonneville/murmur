import SwiftUI

/// Live sliders for `FlockTuning`. Changes apply immediately and are saved.
struct TuningPanel: View {
    @Bindable var settings: FlockSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tuning").font(.headline)
                    Spacer()
                    Button("Reset") { settings.reset() }
                }

                section("Particles")
                intSlider("Count", \.count, 200...4000, step: 100)

                section("Murmuration (quiet)")
                slider("Separation", \.separationWeight, 0...8)
                slider("Alignment", \.alignmentWeight, 0...5)
                slider("Cohesion", \.cohesionWeight, 0...5)
                slider("Neighbor radius", \.neighborRadius, 0.04...0.4)
                slider("Personal space", \.separationRadius, 0.01...0.2)
                intSlider("Neighbors tracked", \.maxNeighbors, 1...30, step: 1)
                slider("Min speed", \.minSpeed, 0...1.5)
                slider("Max speed", \.maxSpeed, 0.1...2.5)
                slider("Roam radius", \.roamRadius, 0.4...1.6)
                slider("Wall strength", \.boundaryWeight, 0...8)
                slider("Wander pull", \.wanderPull, 0...3)
                slider("Wander speed", \.wanderSpeed, 0...0.5)

                section("Orb (talking)")
                slider("Orb size", \.orbRadius, 0.1...0.8)
                slider("Gather starts at", \.gatherStart, 0...0.5)
                slider("Fully gathered at", \.gatherFull, 0.05...1)
                slider("Gather time (s)", \.gatherAttack, 0.02...2)
                slider("Hold after voice stops (s)", \.gatherHold, 0...5)
                slider("Release time (s)", \.gatherRelease, 0.1...8)
                slider("Spring", \.springStrength, 1...40)
                slider("Spring damping", \.springDamping, 0...15)
                slider("Swirl", \.swirl, 0...4)
                slider("Orb spin", \.orbSpin, -2...2)

                section("Orb motion (talking)")
                slider("Spin with voice", \.spinWithVoice, 0...5)
                slider("Band shear", \.bandShear, 0...2)
                slider("Ripple", \.ripple, 0...0.8)
                slider("Ripple speed", \.rippleSpeed, 0...10)
                slider("Ripple detail", \.rippleDetail, 0.5...6)

                section("Look")
                slider("Particle size", \.particleSize, 0.5...8)
                slider("Loud size boost", \.loudSizeBoost, 0...4)
                slider("Quiet brightness", \.quietBrightness, 0...1)
                slider("Loud brightness", \.loudBrightness, 0...1)
                slider("Glow", \.glow, 0...2)
                slider("Red", \.colorRed, 0...1)
                slider("Green", \.colorGreen, 0...1)
                slider("Blue", \.colorBlue, 0...1)
            }
            .padding(14)
        }
        .frame(width: 270)
        .background(.ultraThinMaterial)
        .font(.caption)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 6)
    }

    private func slider(_ label: String, _ key: WritableKeyPath<FlockTuning, Float>, _ range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text(String(format: "%.2f", settings.tuning[keyPath: key])).monospacedDigit()
            }
            Slider(value: Binding(
                get: { settings.tuning[keyPath: key] },
                set: { settings.tuning[keyPath: key] = $0 }
            ), in: range)
            .controlSize(.mini)
        }
    }

    private func intSlider(_ label: String, _ key: WritableKeyPath<FlockTuning, Int>, _ range: ClosedRange<Int>, step: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text("\(settings.tuning[keyPath: key])").monospacedDigit()
            }
            Slider(value: Binding(
                get: { Double(settings.tuning[keyPath: key]) },
                set: { settings.tuning[keyPath: key] = Int($0) }
            ), in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
            .controlSize(.mini)
        }
    }
}
