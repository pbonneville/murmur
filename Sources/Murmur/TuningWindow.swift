import AppKit
import SwiftUI

/// The tuning sliders in a window of their own, so they never take space
/// from the flock and also work in murmur-only mode. It stays above the
/// flock but doesn't block it: changes show live while you drag. Open or
/// closed follows `FlockSettings.showTuningPanel`.
@MainActor
final class TuningWindow: NSObject, NSWindowDelegate {
    private let settings: FlockSettings
    private let mainWindow: () -> NSWindow?
    private var panel: NSPanel?
    private static let frameName = "TuningWindow"

    init(settings: FlockSettings, mainWindow: @escaping () -> NSWindow?) {
        self.settings = settings
        self.mainWindow = mainWindow
        super.init()
    }

    /// The window, made the first time it's needed.
    var window: NSPanel {
        if let panel { return panel }
        let size = NSSize(width: 340, height: 560)
        let p = TuningNSPanel(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .utilityWindow],
                              backing: .buffered, defer: false)
        p.title = "Tuning"
        p.appearance = NSAppearance(named: .darkAqua)
        // Solid, title bar included, so the text reads well over anything
        // (macOS's own dark panel style is see-through).
        p.isOpaque = true
        p.backgroundColor = NSColor(white: 0.12, alpha: 1)
        p.titlebarAppearsTransparent = true
        // Above the flock, which itself floats in murmur-only mode.
        p.level = NSWindow.Level(NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: TuningPanel(settings: settings))
        host.sizingOptions = []
        p.contentView = host
        if !p.setFrameUsingName(Self.frameName) { p.setFrame(beside(p.frame), display: false) }
        p.setFrameAutosaveName(Self.frameName)
        p.delegate = self
        panel = p
        return p
    }

    func setOpen(_ open: Bool) {
        if open {
            let p = window
            // It may have been left on a screen that's gone.
            p.setFrame(MurmurWindow.fit(p.frame, on: p.screen ?? mainWindow()?.screen ?? NSScreen.main), display: true)
            p.orderFront(nil)
        } else {
            panel?.orderOut(nil)
        }
    }

    func windowWillClose(_ notification: Notification) { settings.showTuningPanel = false }

    /// First opening: next to the flock, on whichever side has room.
    private func beside(_ frame: NSRect) -> NSRect {
        guard let main = mainWindow(), let screen = main.screen ?? NSScreen.main else { return frame }
        var f = frame
        let right = main.frame.maxX + 12, left = main.frame.minX - 12 - f.width
        f.origin.x = right + f.width <= screen.visibleFrame.maxX || left < screen.visibleFrame.minX ? right : left
        f.origin.y = main.frame.maxY - f.height
        return MurmurWindow.fit(f, on: screen)
    }
}

/// Keeps the tuning window big enough to use. Fixed here because the SwiftUI
/// hosting view resets a plain minSize to zero (as for MurmurWindow).
private final class TuningNSPanel: NSPanel {
    override var minSize: NSSize {
        get { NSSize(width: 340, height: 340) }
        set {}
    }
}
