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

    /// Murmur's own bird (the one on the app icon), as a template image so
    /// it follows the menu bar's light or dark look.
    private static func birdImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let r = rect.insetBy(dx: 1, dy: 1)
            ctx.addPath(BirdShape.outline(in: r))
            ctx.setStrokeColor(.black)
            ctx.setLineWidth(BirdShape.lineWidth(in: r))
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.addPath(BirdShape.eye(in: r))
            ctx.setFillColor(.black)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Murmur"
        return image
    }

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
        item.button?.image = Self.birdImage()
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
        let visible = window()?.isVisible ?? false
        // In murmur-only mode the flock is the window, so there's nothing
        // separate to hide; Show stays for when the window has been hidden.
        if !visible {
            menu.addItem(action("Show Murmur Window", #selector(toggleWindow)))
        } else if !settings.murmurOnly {
            menu.addItem(action("Hide Murmur Window", #selector(toggleWindow)))
        }
        let murmur = action("Murmur-Only", #selector(toggleMurmurOnly))
        murmur.state = settings.murmurOnly ? .on : .off
        menu.addItem(murmur)
        let guides = action("Size Guides", #selector(toggleGuides))
        guides.state = settings.showSizeGuides ? .on : .off
        menu.addItem(guides)

        menu.addItem(.separator())
        menu.addItem(header("Presets"))
        let current = settings.currentPresetName
        let def = action("Default", #selector(applyDefault))
        def.state = current == "Default" ? .on : .off
        menu.addItem(def)
        for preset in settings.presets where preset.name != "Default" {
            let it = action(preset.name, #selector(applyPreset(_:)))
            it.representedObject = preset.name
            it.state = current == preset.name ? .on : .off
            menu.addItem(it)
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

    @objc private func toggleWindow() {
        guard let w = window() else { return }
        if w.isVisible {
            w.orderOut(nil)
        } else {
            NSApp.activate()
            w.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func toggleMurmurOnly() {
        settings.murmurOnly.toggle()
        if let w = window(), !w.isVisible { NSApp.activate(); w.makeKeyAndOrderFront(nil) }
    }

    @objc private func toggleGuides() { settings.showSizeGuides.toggle() }
    @objc private func applyDefault() { settings.reset() }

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
