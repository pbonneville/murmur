import SwiftUI

/// The tuning panel's tabs: one per settings group (the raw value is the
/// group's title in lowercase), plus the developer aids.
enum TuningTab: String, CaseIterable, Identifiable {
    case feel, flock, orb, timing, look, listening, developer

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var group: SettingGroup? { SettingsCatalog.groups.first { $0.title == title } }
    var explanation: String {
        group?.explanation ?? "Aids for setting things up. Off by default and not saved in presets."
    }
}

/// The tuning window's content: live sliders for `FlockTuning`, one section per tab. Changes apply
/// immediately and are saved.
struct TuningPanel: View {
    @Bindable var settings: FlockSettings

    /// The open tab: a soft white, so the only colors here are the user's own.
    private static let accent = Color(white: 0.88)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Always in view: presets, the tabs and the open tab's description.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    PresetMenu(settings: settings, showButtons: true)
                    Button("Reset") { settings.reset() }
                        .help("Put every slider, in all tabs, back to the defaults")
                }
                tabs
                Text(settings.tuningTab.explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    tabContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(SlimScroller())
            }
            // A fresh scroll view per tab, so each one opens at its top.
            .id(settings.tuningTab)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .font(.body)
    }

    /// The tabs, in two rows so every name is readable at the panel's width.
    private var tabs: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(TuningTab.allCases) { tab in
                let selected = settings.tuningTab == tab
                Button { settings.tuningTab = tab } label: {
                    Text(tab.title)
                        .font(.callout.weight(selected ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Color.black : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(selected ? Self.accent : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var tabContent: some View {
        if settings.tuningTab == .listening { ListeningControls() }
        if settings.tuningTab == .flock {
            ClaudeCodeSection(settings: settings)
            Divider()
        }
        if settings.tuningTab == .look {
            Text("Window Background").font(.headline)
            Picker("Style", selection: $settings.windowBackground) {
                ForEach(WindowBackground.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            ColorPicker(settings.windowBackground == .glass ? "Glass tint" : "Color", selection: windowColor, supportsOpacity: false)
            if settings.windowBackground == .glass {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Glass opacity")
                        Spacer()
                        Text(String(format: "%.2f", settings.glassOpacity)).monospacedDigit()
                    }
                    Slider(value: $settings.glassOpacity, in: 0...1)
                        .controlSize(.small)
                    description("How strong the tint is. 0 is just blurred glass, 1 is solid.")
                }
            }
            description("Behind the flock in the normal window. Murmur-only mode is always see-through. Not saved in presets.")
            Divider()
        }
        if settings.tuningTab == .developer {
            TestSpeechControls()
            Divider()
            Toggle("Show size guides", isOn: $settings.showSizeGuides)
                .toggleStyle(.checkbox)
            description("Dashed circles for the orb and the flock's maximum area, labeled with their size on screen. Drag a ring or its dot to resize it.")
        }
        ForEach(settings.tuningTab.group?.settings ?? []) { info in
            // The color's red, green and blue are one color well.
            if info.key == "colorRed" {
                colorWell("Color", keys: Self.dotColor, help: "The particles' color. Click the swatch to pick one.")
            } else if info.key == "shimmerRed" {
                colorWell("Shimmer color", keys: Self.shimmerColor,
                          help: "The color of the sparkle that rolls through the flock. Click the swatch to pick one.")
            } else if info.key == "backdropRed" {
                colorWell("Backdrop color", keys: Self.backdropColor,
                          help: "The color of the round backdrop behind the dots. Click the swatch to pick one.")
            } else if !Self.colorKeys.contains(info.key) {
                settingSlider(info)
            }
        }
    }

    private func description(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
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
                .controlSize(.small)
            description(info.help)
        }
    }

    private static let dotColor = ["colorRed", "colorGreen", "colorBlue"]
    private static let backdropColor = ["backdropRed", "backdropGreen", "backdropBlue"]
    private static let shimmerColor = ["shimmerRed", "shimmerGreen", "shimmerBlue"]
    private static let colorKeys = Set(dotColor + shimmerColor + backdropColor)

    /// One standard color well for a color stored as three settings (red,
    /// green, blue), which is how presets and MCP see it.
    private func colorWell(_ title: String, keys: [String], help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ColorPicker(title, selection: colorBinding(keys), supportsOpacity: false)
            description(help)
        }
    }

    private var windowColor: Binding<Color> {
        Binding(get: { settings.windowColor.color },
                set: { if let color = WindowColor($0) { settings.windowColor = color } })
    }

    private func colorBinding(_ keys: [String]) -> Binding<Color> {
        Binding<Color>(
            get: {
                Color(.sRGB, red: settings.value(keys[0]), green: settings.value(keys[1]),
                      blue: settings.value(keys[2]))
            },
            set: { newValue in
                guard let c = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                settings.set([keys[0]: Double(c.redComponent),
                              keys[1]: Double(c.greenComponent),
                              keys[2]: Double(c.blueComponent)])
            })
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

/// What Claude Code's hooks are up to: whether they're installed and being
/// heard, and the states they report, each with the preset it shows.
struct ClaudeCodeSection: View {
    @Bindable var settings: FlockSettings
    @State private var hooks = ClaudeHooks.read()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = CACurrentMediaTime()
            let state = ClaudeActivity.shared.state(now: now)
            let heard = ClaudeActivity.shared.lastHeard.map { now - $0 }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: hooks.enabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hooks.enabled ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claude Code hooks").font(.headline)
                        Text(hooks.summary + " " + Self.heardText(heard))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .help(hooks.folders.joined(separator: "\n"))
                if !hooks.installed {
                    Text("To install, type this in Claude Code:\n/plugin install murmur --marketplace pbonneville/murmur")
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                row("Resting", "Nothing's running", on: state == .idle) { PresetMenu(settings: settings) }
                row("Working", "Thinking or using tools", on: state == .thinking) {
                    lookPicker("Working", $settings.workingLook, builtIn: "Built-in (blue)")
                }
                row("Waiting for you", "A question or permission", on: state == .waiting) {
                    lookPicker("Waiting for you", $settings.waitingLook, builtIn: "Built-in (amber)")
                }
                Text("Resting is your sliders, the same menu as at the top. Working and waiting blend into their preset and back. The orb and the number of dots stay yours.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            // Pick up the plugin being installed or switched on meanwhile.
            while !Task.isCancelled {
                hooks = ClaudeHooks.read()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func row(_ title: String, _ detail: String, on: Bool, @ViewBuilder menu: () -> some View) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(on ? Color.green : Color.white.opacity(0.15))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(on ? title + " (now)" : title).fontWeight(on ? .bold : .regular)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize()
            Spacer(minLength: 4)
            menu().frame(maxWidth: 145, alignment: .trailing)
        }
    }

    private func lookPicker(_ title: String, _ name: Binding<String>, builtIn: String) -> some View {
        // A preset that's since been deleted shows as the built-in look,
        // which is what the flock does.
        let choice = Binding(get: { settings.stateLookNames.contains(name.wrappedValue) ? name.wrappedValue : StateLook.builtInName },
                             set: { name.wrappedValue = $0 })
        return Picker(title, selection: choice) {
            Text(builtIn).tag(StateLook.builtInName)
            Text(StateLook.unchangedName).tag(StateLook.unchangedName)
            Divider()
            ForEach(settings.stateLookNames.dropFirst(2), id: \.self) { Text($0).tag($0) }
        }
        .labelsHidden()
    }

    static func heardText(_ seconds: Double?) -> String {
        guard let seconds else { return "Nothing heard since Murmur opened." }
        switch seconds {
        case ..<10: return "Heard from just now."
        case ..<120: return "Last heard from \(Int(seconds)) seconds ago."
        case ..<7200: return "Last heard from \(Int(seconds / 60)) minutes ago."
        default: return "Last heard from \(Int(seconds / 3600)) hours ago."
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
        settings.activePreset.flatMap { $0 == "Default" ? nil : $0 }
    }

    /// Saves changes back to the loaded preset, or asks for a name if there's
    /// no preset to update.
    private func save() {
        if let name = settings.presetToUpdate { settings.savePreset(named: name) } else { startSaving() }
    }

    private func startSaving() {
        newName = ""
        naming = true
    }

    var body: some View {
        HStack(spacing: 6) {
            menu
            if showButtons {
                Spacer(minLength: 0)
                Button(settings.presetToUpdate == nil ? "Save…" : "Save", action: save)
                    .help(settings.presetToUpdate.map { "Save your changes to \u{201C}\($0)\u{201D}" }
                          ?? "Save every slider as it is now as a new preset")
                Button {
                    confirmingDelete = savedPresetName
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(savedPresetName == nil)
                .help("Delete the selected preset")
            }
        }
        .alert("Save as New Preset", isPresented: $naming) {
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
            if let name = settings.presetToUpdate {
                Button("Save Changes to \u{201C}\(name)\u{201D}", action: save)
            }
            if settings.presetEdited, let name = settings.activePreset {
                Button("Revert to \u{201C}\(name)\u{201D}") { settings.revertToPreset() }
            }
            Button("Save as New Preset…", action: startSaving)
            if !settings.presets.isEmpty {
                Menu("Delete Preset") {
                    ForEach(settings.presets) { preset in
                        Button(preset.name, role: .destructive) { confirmingDelete = preset.name }
                    }
                }
            }
        } label: {
            // In the narrow panel a dot marks unsaved changes: "(edited)" at
            // the end would be cut off.
            Label(showButtons && settings.presetEdited ? "\u{2022} \(settings.activePreset ?? "")" : settings.presetLabel,
                  systemImage: "square.stack.3d.up")
                .lineLimit(1)
        }
        // Beside the buttons, a long name is cut short instead of pushing
        // them out of the window.
        .fixedSize(horizontal: !showButtons, vertical: true)
        .help(settings.presetEdited ? "\(settings.presetLabel). Save keeps the changes; the menu can also revert them."
              : "Switch between saved slider settings, or save the current ones")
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

/// Plays the test speech, so the tuning can be tried without Claude talking.
private struct TestSpeechControls: View {
    private let speech = TestSpeech.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if speech.isPlaying { speech.stop() } else { speech.start() }
            } label: {
                Label(speech.isPlaying ? "Stop Test Speech" : "Test Speech",
                      systemImage: speech.isPlaying ? "stop.fill" : "play.fill")
            }
            .controlSize(.regular)
            Text(speech.problem ?? "Plays a short passage out loud in your Mac's voice, and the orb reacts as it does to Claude. It keeps playing while you change sliders in the other tabs.")
                .font(.callout)
                .foregroundStyle(speech.problem == nil ? Color.secondary : .orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Switches on listening to the user's own voice, picks the input, and shows
/// the status (including when macOS microphone permission is off).
private struct ListeningControls: View {
    @Bindable private var mic = MicListener.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
        case .off: "Off."
        case .starting: "Waiting for microphone permission..."
        case .listening: "Listening to \(mic.inputName)."
        case .denied, .unavailable: mic.detail
        }
    }
}
