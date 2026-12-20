import SwiftUI

/// Live sliders for `FlockTuning`. Changes apply immediately and are saved.
struct TuningPanel: View {
    @Bindable var settings: FlockSettings
    @AppStorage("advancedOpen") private var advancedOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tuning").font(.headline)
                    Spacer()
                    Button("Reset") { settings.reset() }
                }
                PresetMenu(settings: settings, showButtons: true)

                // The Feel dials up top; every individual slider under Advanced.
                if let feel = SettingsCatalog.groups.first {
                    section(feel.title, feel.explanation)
                    ForEach(feel.settings) { settingSlider($0) }
                }
                DisclosureGroup(isExpanded: $advancedOpen) {
                    advanced
                } label: {
                    Text("ADVANCED")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(Color(red: 0.95, green: 0.62, blue: 0.45))
                }
                .padding(.top, 18)

                ListeningSection()

                section("Developer", "Aids for setting things up. Not saved in presets, and never shown in the murmur-only mode.")
                Toggle("Show size guides", isOn: $settings.showSizeGuides)
                    .toggleStyle(.checkbox)
                description("Dashed circles for the orb and the flock's maximum area, labeled with their size on screen. Drag a ring or its dot to resize it.")
            }
            .padding(14)
            .background(SlimScroller())
        }
        .frame(width: 290)
        .background(.ultraThinMaterial)
        .font(.caption)
    }

    /// Every individual slider, grouped as before.
    private var advanced: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(SettingsCatalog.groups.dropFirst()) { group in
                section(group.title, group.explanation)
                ForEach(group.settings) { info in
                    // The color's red, green and blue are one color well.
                    if info.key == "colorRed" {
                        colorWell
                    } else if !Self.colorKeys.contains(info.key) {
                        settingSlider(info)
                    }
                }
            }
        }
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

    private func settingSlider(_ info: SettingInfo) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(info.label)
                Spacer()
                Text(info.isInteger ? "\(Int(settings.value(info.key)))"
                                    : String(format: "%.2f", settings.value(info.key)))
                    .monospacedDigit()
            }
            // Whole-number sliders snap in code, not with a SwiftUI step, which
            // draws a row of tick marks under the slider.
            Slider(value: binding(info.key, step: info.isInteger ? (info.key == "count" ? 100 : 1) : nil),
                   in: info.min...info.max)
                .controlSize(.mini)
            description(info.help)
        }
    }

    private static let colorKeys: Set<String> = ["colorRed", "colorGreen", "colorBlue"]

    /// One standard color well for the particle color. It still sets the
    /// colorRed / colorGreen / colorBlue values, so presets and MCP are
    /// unchanged.
    private var colorWell: some View {
        let color = Binding<Color>(
            get: {
                Color(.sRGB, red: settings.value("colorRed"), green: settings.value("colorGreen"),
                      blue: settings.value("colorBlue"))
            },
            set: { newValue in
                guard let c = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                settings.set(["colorRed": Double(c.redComponent),
                              "colorGreen": Double(c.greenComponent),
                              "colorBlue": Double(c.blueComponent)])
            })
        return VStack(alignment: .leading, spacing: 2) {
            ColorPicker("Color", selection: color, supportsOpacity: false)
            description("The particles' color. Click the swatch to pick one.")
        }
    }

    private func binding(_ key: String, step: Double? = nil) -> Binding<Double> {
        Binding(get: { settings.value(key) },
                set: { v in
                    guard let step else { settings.set([key: v]); return }
                    let snapped = (v / step).rounded() * step
                    if snapped != settings.value(key) { settings.set([key: snapped]) }
                })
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

/// Gives the panel's scroll view macOS's slim overlay scroll bar (light, at
/// the right edge, shown while scrolling) instead of the wide one with a
/// track that appears when "Show scroll bars" is set to always.
private struct SlimScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> SlimScrollerView { SlimScrollerView() }
    func updateNSView(_ nsView: SlimScrollerView, context: Context) { nsView.apply() }
}

final class SlimScrollerView: NSView {
    private var observer: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
        if observer == nil {
            // macOS resets the style when the system preference changes.
            observer = NotificationCenter.default.addObserver(
                forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.apply() } }
        }
    }

    func apply() {
        DispatchQueue.main.async { [weak self] in
            guard let scroll = self?.enclosingScrollView else { return }
            scroll.scrollerStyle = .overlay
            scroll.scrollerKnobStyle = .light
            scroll.autohidesScrollers = true
        }
    }
}

/// Switches on listening to the user's own voice, picks the input, and shows
/// the status (including when macOS microphone permission is off).
private struct ListeningSection: View {
    @Bindable private var mic = MicListener.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LISTENING")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            Toggle("Bounce when I talk", isOn: $mic.enabled)
                .toggleStyle(.checkbox)
            Picker("Input", selection: $mic.inputUID) {
                Text("Default input").tag("")
                ForEach(MicListener.inputs(), id: \.uid) { Text($0.name).tag($0.uid) }
            }
            .disabled(!mic.enabled)
            Text(statusText)
                .foregroundStyle(mic.status == .denied || mic.status == .unavailable ? .orange : .secondary)
                .fixedSize(horizontal: false, vertical: true)
            if mic.status == .denied {
                Button("Open Microphone Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }
        }
    }

    private var statusText: String {
        switch mic.status {
        case .off: "The flock bounces lightly while you talk, to show it's listening. Listening bounce (under Advanced, Flock) sets how much."
        case .starting: "Waiting for microphone permission..."
        case .listening: "Listening to \(mic.inputName). Only loudness is measured; nothing is recorded."
        case .denied, .unavailable: mic.detail
        }
    }
}
