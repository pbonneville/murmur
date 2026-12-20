import AppKit
import Observation

/// The menu bar. Mirrors every bottom-bar control (murmur-only, size guides,
/// tuning panel, presets, source) with keyboard shortcuts, so they still work
/// in murmur-only mode, where there are no buttons on screen. Everything here
/// is also settable over MCP (set_app_options, apply_preset, save_preset...).
@MainActor
final class MainMenu: NSObject {
    private let settings: FlockSettings
    private let capture: CaptureController
    private let viewMenu = NSMenu(title: "View")
    private let presetsMenu = NSMenu(title: "Presets")
    private let sourceMenu = NSMenu(title: "Listen To")

    init(settings: FlockSettings, capture: CaptureController) {
        self.settings = settings
        self.capture = capture
        super.init()
    }

    func install() {
        let main = NSMenu()
        main.addItem(submenu: appMenu())
        main.addItem(submenu: editMenu())
        main.addItem(submenu: viewMenu)
        main.addItem(submenu: presetsMenu)
        main.addItem(submenu: sourceMenu)
        main.addItem(submenu: windowMenu())
        NSApp.mainMenu = main
        refresh()
    }

    /// Rebuilds the dynamic menus, then again whenever anything they show
    /// changes (presets, checkmarks), however it changed: UI, menu or MCP.
    private func refresh() {
        withObservationTracking {
            rebuildView()
            rebuildPresets()
            rebuildSource()
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: Static menus

    private func appMenu() -> NSMenu {
        let m = NSMenu(title: "Murmur")
        m.addItem(withTitle: "About Murmur", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Hide Murmur", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = m.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        m.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Murmur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    /// Standard editing commands, so typing a preset name (copy, paste) works.
    private func editMenu() -> NSMenu {
        let m = NSMenu(title: "Edit")
        m.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = m.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        m.addItem(.separator())
        m.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        m.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        m.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        m.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        return m
    }

    private func windowMenu() -> NSMenu {
        let m = NSMenu(title: "Window")
        m.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        m.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = m
        return m
    }

    // MARK: Dynamic menus

    private func rebuildView() {
        viewMenu.removeAllItems()
        let murmur = item("Murmur-Only", key: "m", mods: [.command, .shift], action: #selector(toggleMurmurOnly))
        murmur.state = settings.murmurOnly ? .on : .off
        viewMenu.addItem(murmur)
        if settings.murmurOnly {
            viewMenu.addItem(item("Leave Murmur-Only", key: "\u{1b}", mods: [], action: #selector(leaveMurmurOnly)))
        }
        viewMenu.addItem(.separator())
        let guides = item("Size Guides", key: "g", action: #selector(toggleGuides))
        guides.state = settings.showSizeGuides ? .on : .off
        viewMenu.addItem(guides)
        if let shape = settings.shapeName {
            viewMenu.addItem(.separator())
            viewMenu.addItem(item("Clear Shape (\(shape))", key: "", action: #selector(clearShape)))
            viewMenu.addItem(.separator())
        }
        let panel = item("Tuning", key: "t", action: #selector(togglePanel))
        panel.state = settings.showTuningPanel ? .on : .off
        viewMenu.addItem(panel)
    }

    private func rebuildPresets() {
        presetsMenu.removeAllItems()
        // A dash marks the loaded preset once its sliders have changed.
        let active = settings.activePreset
        let mark: NSControl.StateValue = settings.presetEdited ? .mixed : .on
        let def = item("Default", key: "0", action: #selector(applyDefault))
        def.state = active == "Default" ? mark : .off
        presetsMenu.addItem(def)
        if !settings.presets.isEmpty { presetsMenu.addItem(.separator()) }
        // Command-1 to 9 for the first nine presets, in the order they were saved.
        var number = 0
        for preset in settings.presets where preset.name != "Default" {
            number += 1
            let it = item(preset.name, key: number <= 9 ? "\(number)" : "", action: #selector(applyPreset(_:)))
            it.representedObject = preset.name
            it.state = active == preset.name ? mark : .off
            presetsMenu.addItem(it)
        }
        presetsMenu.addItem(.separator())
        // Command-S updates the loaded preset, or names a new one if there's
        // nothing to update.
        if let name = settings.presetToUpdate {
            presetsMenu.addItem(item("Save Changes to \u{201C}\(name)\u{201D}", key: "s", action: #selector(updatePreset)))
            presetsMenu.addItem(item("Save as New Preset…", key: "s", mods: [.command, .shift], action: #selector(savePreset)))
        } else {
            presetsMenu.addItem(item("Save as New Preset…", key: "s", action: #selector(savePreset)))
        }
        if settings.presetEdited, let active {
            presetsMenu.addItem(item("Revert to \u{201C}\(active)\u{201D}", key: "", action: #selector(revertPreset)))
        }
        let deletable = settings.presets.filter { $0.name != "Default" }
        if !deletable.isEmpty {
            let sub = NSMenu(title: "Delete Preset")
            for preset in deletable {
                let it = item(preset.name, key: "", action: #selector(deletePreset(_:)))
                it.representedObject = preset.name
                sub.addItem(it)
            }
            let parent = NSMenuItem(title: "Delete Preset", action: nil, keyEquivalent: "")
            parent.submenu = sub
            presetsMenu.addItem(parent)
        }
    }

    private func rebuildSource() {
        sourceMenu.removeAllItems()
        for (n, sel) in SourceSelection.allCases.enumerated() {
            let it = item(sel.label, key: "\(n + 1)", mods: [.command, .option], action: #selector(selectSource(_:)))
            it.representedObject = sel.rawValue
            it.state = capture.selection == sel ? .on : .off
            sourceMenu.addItem(it)
        }
    }

    private func item(_ title: String, key: String, mods: NSEvent.ModifierFlags = [.command],
                      action: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.keyEquivalentModifierMask = mods
        it.target = self
        return it
    }

    // MARK: Actions

    @objc private func toggleMurmurOnly() { settings.murmurOnly.toggle() }
    @objc private func leaveMurmurOnly() { settings.murmurOnly = false }
    @objc private func toggleGuides() { settings.showSizeGuides.toggle() }
    @objc private func clearShape() { settings.clearShape() }
    @objc private func togglePanel() { settings.showTuningPanel.toggle() }
    @objc private func applyDefault() { settings.reset() }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let preset = settings.presets.first(where: { $0.name == name }) else { return }
        settings.apply(preset)
    }

    @objc private func selectSource(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let sel = SourceSelection(rawValue: raw) else { return }
        capture.selection = sel
    }

    @objc private func updatePreset() {
        if let name = settings.presetToUpdate { settings.savePreset(named: name) }
    }
    @objc private func revertPreset() { settings.revertToPreset() }

    @objc private func savePreset() {
        let alert = NSAlert()
        alert.messageText = "Save as New Preset"
        alert.informativeText = "Saves every slider as it is now. Using an existing name replaces that preset."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { settings.savePreset(named: name) }
    }

    @objc private func deletePreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "Delete the preset \u{201C}\(name)\u{201D}?"
        alert.informativeText = "The sliders stay where they are. This can't be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { settings.deletePreset(named: name) }
    }
}

private extension NSMenu {
    func addItem(submenu: NSMenu) {
        let it = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        it.submenu = submenu
        addItem(it)
    }
}
