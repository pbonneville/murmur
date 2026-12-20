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
                PresetMenu(settings: settings, showButtons: true)

                Group {
                    section("Flock", "How the dots move while Claude is quiet: the murmuration.")
                    slider("Separation", \.separationWeight, 0...8,
                           "How hard birds push away from neighbors that get too close. Higher spreads the flock out.")
                    slider("Alignment", \.alignmentWeight, 0...5,
                           "How much each bird copies its neighbors' direction. Higher makes the flock turn together, in sweeping waves.")
                    slider("Cohesion", \.cohesionWeight, 0...5,
                           "How much birds steer toward their neighbors. Higher makes tighter clumps.")
                    slider("Neighbor radius", \.neighborRadius, 0.04...0.4,
                           "How far each bird looks for neighbors. Larger means bigger groups move as one.")
                    slider("Personal space", \.separationRadius, 0.01...0.2,
                           "How close neighbors can get before Separation pushes them apart.")
                    intSlider("Neighbors tracked", \.maxNeighbors, 1...30, step: 1,
                              "How many neighbors each bird pays attention to. Real starlings track about 7.")
                    slider("Min speed", \.minSpeed, 0...1.5,
                           "The slowest a bird ever flies. Keeps the flock from stalling.")
                    slider("Max speed", \.maxSpeed, 0.1...2.5,
                           "The fastest a bird flies in the murmuration.")
                    slider("Roam radius", \.roamRadius, 0.4...1.6,
                           "How big an area the flock wanders in, relative to the screen (1 = about a third of the screen's height across). Resizing the window doesn't change it.")
                    slider("Wall strength", \.boundaryWeight, 0...8,
                           "How firmly birds are turned back at the edge of the roam area.")
                    slider("Wander pull", \.wanderPull, 0...3,
                           "How strongly the whole flock is steered around the space. Higher means bigger, bolder sweeps.")
                    slider("Wander speed", \.wanderSpeed, 0...0.5,
                           "How quickly the flock's overall path changes.")
                }

                Group {
                    section("Orb", "How the orb looks and moves while Claude talks.")
                    slider("Gather starts at", \.gatherStart, 0...0.5,
                           "How loud the voice must be (the 0-100 readout ÷ 100) before the flock starts to gather.")
                    slider("Fully gathered at", \.gatherFull, 0.05...1,
                           "Loudness at which the flock is pulled fully into the orb.")
                    slider("Orb size", \.orbRadius, 0.1...0.8,
                           "Size of the orb, relative to the screen. Resizing the window doesn't change it.")
                    slider("Voice shape reaction", \.voiceShape, 0...3,
                           "How much Claude's voice changes the orb's shape: it swells with loudness, surges outward on louder syllables, and its waves grow. 0 turns this off.")
                    slider("Orb spin", \.orbSpin, -2...2,
                           "How fast the orb turns even at low volume. Negative spins the other way.")
                    slider("Spin with voice", \.spinWithVoice, 0...5,
                           "Extra spin added as Claude gets louder.")
                    slider("Band shear", \.bandShear, 0...2,
                           "Makes the top and bottom of the orb spin at different speeds, so particles flow past each other.")
                    slider("Swirl", \.swirl, 0...4,
                           "Sideways push around the orb, on top of the spin. Off by default: it smears the sphere out of shape.")
                    slider("Ripple", \.ripple, 0...0.8,
                           "How much waves bulge the orb's surface in and out. Grows with the voice.")
                    slider("Ripple speed", \.rippleSpeed, 0...10,
                           "How fast the waves travel across the surface.")
                    slider("Ripple detail", \.rippleDetail, 0.5...6,
                           "How many waves there are. Low is a few big swells, high is many small ripples.")
                }

                Group {
                    section("Timing", "How fast the flock snaps into the orb, how long it holds, and how slowly it lets go.")
                    slider("Gather time (s)", \.gatherAttack, 0.01...1,
                           "How fast the flock commits to the orb when Claude starts talking. Smaller is snappier.")
                    slider("Snap speed", \.snapSpeed, 0.5...15,
                           "Top speed of particles flying into the orb. Higher snaps together faster.")
                    slider("Spring", \.springStrength, 5...600,
                           "How hard each particle is pulled to its spot on the orb. Higher is faster and tighter.")
                    slider("Spring damping", \.springDamping, 0...60,
                           "Calms the pull so particles settle instead of bouncing. Too low wobbles, too high is sluggish.")
                    slider("Hold after voice stops (s)", \.gatherHold, 0...5,
                           "How long the orb stays together after the voice goes quiet. Bridges pauses between words.")
                    slider("Release time (s)", \.gatherRelease, 0.1...8,
                           "After the hold, how many seconds the orb takes to fade back into the murmuration. Higher is gentler.")
                }

                Group {
                    section("Look", "Number of dots, their size, brightness, glow and color.")
                    intSlider("Count", \.count, 200...4000, step: 100,
                              "How many particles there are. More looks richer but uses more CPU.")
                    slider("Particle size", \.particleSize, 0.5...8,
                           "Size of each particle.")
                    slider("Loud size boost", \.loudSizeBoost, 0...4,
                           "How much particles grow when Claude is loud.")
                    slider("Quiet brightness", \.quietBrightness, 0...1,
                           "Brightness of the particles when it's silent.")
                    slider("Loud brightness", \.loudBrightness, 0...1,
                           "Brightness at full loudness.")
                    slider("Glow", \.glow, 0...2,
                           "Strength of the soft halo behind the orb while Claude talks.")
                    slider("Red", \.colorRed, 0...1, "Particle color: red amount.")
                    slider("Green", \.colorGreen, 0...1, "Particle color: green amount.")
                    slider("Blue", \.colorBlue, 0...1, "Particle color: blue amount.")
                }
            }
            .padding(14)
        }
        .frame(width: 290)
        .background(.ultraThinMaterial)
        .font(.caption)
    }

    private func description(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 4)
    }

    private func section(_ title: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 15, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(Color(red: 0.95, green: 0.62, blue: 0.45))
            Text(explanation)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .padding(.top, 18)
        .padding(.bottom, 4)
    }

    private func slider(_ label: String, _ key: WritableKeyPath<FlockTuning, Float>, _ range: ClosedRange<Float>, _ help: String) -> some View {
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
            description(help)
        }
    }

    private func intSlider(_ label: String, _ key: WritableKeyPath<FlockTuning, Int>, _ range: ClosedRange<Int>, step: Int, _ help: String) -> some View {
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
            description(help)
        }
    }
}

/// Pick, save and delete named tuning presets.
struct PresetMenu: View {
    @Bindable var settings: FlockSettings
    /// Also show Save and Delete buttons beside the menu (in the panel).
    var showButtons = false
    @State private var naming = false
    @State private var newName = ""
    @State private var confirmingDelete: String?

    private var savedPresetName: String? {
        settings.currentPresetName.flatMap { $0 == "Default" ? nil : $0 }
    }

    private func startSaving() {
        newName = savedPresetName ?? ""
        naming = true
    }

    var body: some View {
        HStack(spacing: 6) {
            menu
            if showButtons {
                Spacer(minLength: 0)
                Button("Save…", action: startSaving)
                    .help("Save every slider as it is now as a named preset")
                Button {
                    confirmingDelete = savedPresetName
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(savedPresetName == nil)
                .help("Delete the selected preset")
            }
        }
        .alert("Save Preset", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { settings.savePreset(named: newName) }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves every slider as it is now. Using an existing name replaces that preset.")
        }
        .confirmationDialog("Delete the preset \u{201C}\(confirmingDelete ?? "")\u{201D}?",
                            isPresented: Binding(get: { confirmingDelete != nil },
                                                 set: { if !$0 { confirmingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let name = confirmingDelete { settings.deletePreset(named: name) }
                confirmingDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmingDelete = nil }
        } message: {
            Text("The sliders stay where they are. This can't be undone.")
        }
    }

    private var menu: some View {
        Menu {
            Button("Default") { settings.reset() }
            if !settings.presets.isEmpty {
                Divider()
                ForEach(settings.presets) { preset in
                    Button(preset.name) { settings.apply(preset) }
                }
            }
            Divider()
            Button("Save Current Settings as Preset…", action: startSaving)
            if !settings.presets.isEmpty {
                Menu("Delete Preset") {
                    ForEach(settings.presets) { preset in
                        Button(preset.name, role: .destructive) { confirmingDelete = preset.name }
                    }
                }
            }
        } label: {
            Label(settings.currentPresetName ?? "Custom", systemImage: "square.stack.3d.up")
        }
        .fixedSize()
        .help("Switch between saved slider settings, or save the current ones")
    }
}
