import AppKit
import SwiftUI

/// AppKit owns the window (not a SwiftUI WindowGroup) so later steps can
/// make it borderless, transparent, click-through, always-on-top, or move
/// the app to the menu bar, without restructuring.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = CaptureController()
    /// Target state for later steps (shapes, MCP commands). Unused in step 1.
    private let scene = OrbScene()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Murmur"
        window.contentView = NSHostingView(rootView: MeterView(controller: controller))
        window.center()
        window.setFrameAutosaveName("MurmurWindow")
        window.makeKeyAndOrderFront(nil)
        self.window = window

        NSApp.activate()
        controller.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
