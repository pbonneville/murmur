import AppKit
import Observation

/// The icon by the clock: quick access to Murmur's controls while in
/// murmur-only mode, when there are no buttons on screen. It shows only
/// while murmur-only mode is on. Everything here is also settable over MCP.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let settings: FlockSettings
    private let window: () -> NSWindow?
    private var item: NSStatusItem?
    private static let autosaveName = "MurmurBird"


    init(settings: FlockSettings, window: @escaping () -> NSWindow?) {
        self.settings = settings
        self.window = window
        super.init()
    }

    func install() {
        // Start near the clock rather than at the far left of the icons, where a
        // full menu bar puts a new icon behind a MacBook's notch. If Paul
        // Command-drags it elsewhere, macOS saves that and it wins.
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position \(Self.autosaveName)": 220])
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = Self.autosaveName
        item.button?.image = Self.orbIcon
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
        followMurmurOnly()
    }

    /// Show the icon only while murmur-only mode is on (set from anywhere:
    /// the bottom bar, the menu, the icon itself or MCP).
    private func followMurmurOnly() {
        withObservationTracking {
            item?.isVisible = settings.murmurOnly
        } onChange: { [weak self] in
            Task { @MainActor in self?.followMurmurOnly() }
        }
    }

    /// Rebuilt each time it opens, so it always shows the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // The icon only shows in murmur-only mode, so this is the way back
        // to the normal window, not a switch.
        menu.addItem(action("Open Murmur Window", #selector(openWindow)))
        // The flock can be hidden over MCP; offer it back without leaving.
        if window()?.isVisible == false {
            menu.addItem(action("Show Flock", #selector(showFlock)))
        }
        menu.addItem(.separator())
        let guides = action("Size Guides", #selector(toggleGuides))
        guides.state = settings.showSizeGuides ? .on : .off
        menu.addItem(guides)
        let tuning = action("Tuning", #selector(toggleTuning))
        tuning.state = settings.showTuningPanel ? .on : .off
        menu.addItem(tuning)

        menu.addItem(.separator())
        menu.addItem(header("Presets"))
        // A dash marks the loaded preset once its sliders have changed.
        let active = settings.activePreset
        let mark: NSControl.StateValue = settings.presetEdited ? .mixed : .on
        let def = action("Default", #selector(applyDefault))
        def.state = active == "Default" ? mark : .off
        menu.addItem(def)
        for preset in settings.presets where preset.name != "Default" {
            let it = action(preset.name, #selector(applyPreset(_:)))
            it.representedObject = preset.name
            it.state = active == preset.name ? mark : .off
            menu.addItem(it)
        }

        if let name = settings.presetToUpdate {
            menu.addItem(action("Save Changes to \u{201C}\(name)\u{201D}", #selector(updatePreset)))
        }
        if settings.presetEdited, let active {
            menu.addItem(action("Revert to \u{201C}\(active)\u{201D}", #selector(revertPreset)))
        }

        menu.addItem(.separator())
        menu.addItem(header("Feel"))
        for key in ["chaos", "looseness", "timeScale", "count"] {
            guard let info = SettingsCatalog.info(key) else { continue }
            let it = NSMenuItem()
            it.view = DialView(info: info, value: settings.value(key)) { [weak self] v in
                self?.settings.set([key: v])
            }
            menu.addItem(it)
        }

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Murmur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        it.target = self
        return it
    }

    private func header(_ title: String) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        it.isEnabled = false
        return it
    }

    @objc private func openWindow() {
        settings.murmurOnly = false
        showFlock()
    }

    @objc private func showFlock() {
        NSApp.activate()
        window()?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleTuning() { settings.showTuningPanel.toggle() }
    @objc private func toggleGuides() { settings.showSizeGuides.toggle() }
    @objc private func applyDefault() { settings.reset() }
    @objc private func updatePreset() {
        if let name = settings.presetToUpdate { settings.savePreset(named: name) }
    }
    @objc private func revertPreset() { settings.revertToPreset() }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let preset = settings.presets.first(where: { $0.name == name }) else { return }
        settings.apply(preset)
    }
}

/// A labeled slider inside the status menu, for one main dial.
private final class DialView: NSView {
    private let onChange: (Double) -> Void

    init(info: SettingInfo, value: Double, onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 44))
        let label = NSTextField(labelWithString: info.label)
        label.font = .menuFont(ofSize: 12)
        label.frame = NSRect(x: 20, y: 24, width: 200, height: 16)
        let slider = NSSlider(value: value, minValue: info.min, maxValue: info.max,
                              target: self, action: #selector(changed(_:)))
        slider.isContinuous = true
        // Whole-number dials (the dots) snap to steps of 100 in changed(),
        // so a drag doesn't restart the flock on every pixel. No tick marks.
        step = info.isInteger ? 100 : nil
        slider.controlSize = .small
        slider.frame = NSRect(x: 18, y: 4, width: 204, height: 18)
        addSubview(label)
        addSubview(slider)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var last: Double?
    private var step: Double?

    @objc private func changed(_ sender: NSSlider) {
        var v = sender.doubleValue
        if let step { v = (v / step).rounded() * step }
        guard v != last else { return }
        last = v
        onChange(v)
    }
}

extension StatusMenu {
    /// The app icon's swirling orb, reduced to four bands so it reads at menu
    /// bar size. A template image, so macOS colors it for light and dark.
    fileprivate static var orbIcon: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let radius = 7.6, tilt = -38.0 * .pi / 180
            NSColor.black.setStroke()
            for longitude in [-82.0, -28, 28, 82].map({ $0 * .pi / 180 }) {
                let band = NSBezierPath()
                band.lineWidth = 1.7
                band.lineCapStyle = .round
                band.lineJoinStyle = .round
                for step in 0...24 {
                    // Down the band, from one end (-1) to the other (1), bowed
                    // around the ball with a slight S.
                    let along = -1 + 2 * Double(step) / 24
                    let latitude = along * 68 * .pi / 180
                    let x = sin(longitude) * cos(latitude) + 0.13 * sin(along * .pi) * cos(longitude)
                    let y = sin(latitude)
                    let point = NSPoint(x: rect.midX + radius * (x * cos(tilt) - y * sin(tilt)),
                                        y: rect.midY + radius * (x * sin(tilt) + y * cos(tilt)))
                    if step == 0 { band.move(to: point) } else { band.line(to: point) }
                }
                band.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Murmur"
        return image
    }
}
