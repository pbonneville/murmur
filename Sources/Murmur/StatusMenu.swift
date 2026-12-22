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
    /// The app icon's bands, traced by hand as points along each one, in the
    /// menu bar image's 18 by 18 points.
    private static let bands: [[(x: Double, y: Double)]] = [
        [(7.8, 16.9), (5.6, 15.8), (3.3, 14.1), (2.4, 12.0), (1.0, 10.7), (1.0, 9.2)],
        [(3.2, 7.4), (1.9, 6.5), (2.4, 5.1), (3.9, 3.1)],
        [(10.1, 17.1), (9.8, 15.3), (7.7, 13.1), (4.8, 11.5), (3.6, 10.2), (4.2, 8.3)],
        [(11.7, 15.8), (13.5, 14.9), (13.5, 13.1), (11.3, 10.6), (8.0, 8.2), (5.3, 5.7), (3.9, 3.1)],
        [(14.6, 13.8), (15.2, 12.0), (15.8, 10.6), (14.8, 8.6), (12.2, 6.8), (8.9, 5.4), (8.0, 3.9)],
        [(16.7, 10.1), (17.0, 8.8), (15.6, 6.8), (13.6, 4.9), (11.8, 2.8), (9.8, 0.9)],
    ]

    /// The app icon's orb as solid lines: its dots would vanish at menu bar
    /// size. A template image, so macOS colors it for light and dark.
    fileprivate static var orbIcon: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            for band in bands {
                let points = band.map { NSPoint(x: $0.x, y: $0.y) }
                let line = NSBezierPath()
                line.lineWidth = 1.3
                line.lineCapStyle = .round
                line.lineJoinStyle = .round
                line.move(to: points[0])
                // A smooth curve through every point (Catmull-Rom).
                for i in 0..<points.count - 1 {
                    let from = points[i], to = points[i + 1]
                    let before = points[max(i - 1, 0)], after = points[min(i + 2, points.count - 1)]
                    line.curve(to: to,
                               controlPoint1: NSPoint(x: from.x + (to.x - before.x) / 6, y: from.y + (to.y - before.y) / 6),
                               controlPoint2: NSPoint(x: to.x - (after.x - from.x) / 6, y: to.y - (after.y - from.y) / 6))
                }
                line.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Murmur"
        return image
    }
}
