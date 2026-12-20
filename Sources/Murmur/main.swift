import AppKit
import SwiftUI

/// AppKit owns the window (not a SwiftUI WindowGroup) so later steps can
/// make it borderless, transparent, click-through, always-on-top, or move
/// the app to the menu bar, without restructuring.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = CaptureController()
    private let flockSettings = FlockSettings()
    private var mcp: MurmurMCP?
    private var mainMenu: MainMenu?
    private var statusMenu: StatusMenu?
    private var mcpServer: MCPServer?
    /// Target state for later steps (shapes, MCP commands). Unused in step 1.
    private let scene = OrbScene()
    private var window: NSWindow?
    static let frameName = "MurmurWindow"

    func applicationDidFinishLaunching(_ notification: Notification) {
        MicListener.shared.startIfEnabled()
        let window = MurmurWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: MurmurWindow.normalStyle,
            backing: .buffered,
            defer: false
        )
        window.title = "Murmur"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // With no title bar to grab, drag the window by the flock (see
        // WindowDragArea in FlockView).
        window.isMovableByWindowBackground = false
        window.frosted = flockSettings.frostedGlass
        window.applyNormalBackground()
        let hosting = NSHostingView(rootView: MeterView(controller: controller, flockSettings: flockSettings))
        // Don't let SwiftUI resize the window to fit its content (opening the
        // tuning panel, a relaunch): the window keeps the size Paul gave it.
        hosting.sizingOptions = []
        window.contentView = hosting
        // Reopen at the last size and position. The frame is saved on every
        // move and resize, so it survives a kill or crash, not only a quit.
        if !window.setFrameUsingName(Self.frameName) { window.center() }
        window.setFrameAutosaveName(Self.frameName)
        window.makeKeyAndOrderFront(nil)
        self.window = window

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
                MainActor.assumeIsolated {
                    // The borderless murmur-only frame isn't the normal window's.
                    guard !window.isMurmurOnly else { return }
                    window.saveFrame(usingName: Self.frameName)
                    UserDefaults.standard.synchronize()
                }
            }
        }

        flockSettings.onMurmurOnlyChange = { [weak window] on in window?.setMurmurOnly(on) }
        flockSettings.onFrostedGlassChange = { [weak window] on in window?.frosted = on }
        window.panelOpen = flockSettings.showTuningPanel
        flockSettings.onTuningPanelChange = { [weak window] open in window?.panelOpen = open }
        // Esc leaves murmur-only mode.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let settings = self?.flockSettings, settings.murmurOnly {
                settings.murmurOnly = false
                return nil
            }
            return event
        }

        let menu = MainMenu(settings: flockSettings, capture: controller)
        menu.install()
        mainMenu = menu
        let status = StatusMenu(settings: flockSettings, window: { [weak self] in self?.window })
        status.install()
        statusMenu = status

        NSApp.activate()
        controller.start()
        startMCPServer()
    }

    /// Lets Claude change settings and presets mid-conversation (localhost only).
    private func startMCPServer() {
        let mcp = MurmurMCP(settings: flockSettings, capture: controller, window: { [weak self] in self?.window })
        let saved = UserDefaults.standard.integer(forKey: "mcpPort")
        let port = (1...65535).contains(saved) ? UInt16(saved) : MCPServer.defaultPort
        do {
            let server = try MCPServer(port: port) { body in mcp.handle(body) }
            server.start()
            self.mcp = mcp
            mcpServer = server
        } catch {
            NSLog("Murmur: couldn't start the MCP server on port \(port): \(error)")
        }
    }

    /// Hiding the window (from the icon by the clock or MCP) keeps Murmur
    /// running; closing it still quits, as before.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// The main window. In murmur-only mode it turns borderless and see-through
/// and floats above other windows, showing just the flock; it can still be
/// dragged around by the flock and resized from its edges.
@MainActor
final class MurmurWindow: NSWindow {
    private(set) var isMurmurOnly = false

    /// Small enough to tuck in a corner, big enough that the controls at the
    /// top right fit with room for the flock below them. Fixed here because
    /// the SwiftUI hosting view resets a plain minSize to zero.
    static let minimum = NSSize(width: 360, height: 360)
    /// Width of the tuning panel while it's open, added to the minimum so the
    /// controls never get squeezed off the flock area.
    static let panelWidth: CGFloat = 291
    var panelOpen = false {
        didSet {
            guard panelOpen, !isMurmurOnly, frame.width < minSize.width else { return }
            // Grow to the right to make room for the panel.
            var f = frame
            f.size.width = minSize.width
            setFrame(f, display: true, animate: false)
        }
    }
    override var minSize: NSSize {
        get { NSSize(width: Self.minimum.width + (panelOpen && !isMurmurOnly ? Self.panelWidth : 0),
                     height: Self.minimum.height) }
        set {}
    }
    /// Whether the normal window is see-through frosted glass.
    var frosted = true {
        didSet { if !isMurmurOnly { applyNormalBackground() } }
    }
    /// No visible title bar: the frosted glass and flock fill the whole
    /// window, with the close/minimize/zoom buttons floating at the top left.
    static let normalStyle: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]

    // A borderless window can't take key focus by default; it needs to, so
    // Esc reaches it.
    override var canBecomeKey: Bool { true }

    // The window moves by dragging the flock (WindowDragArea), not by
    // isMovableByWindowBackground, so a drag on a size-guide ring or a
    // control never moves it.
    override var canBecomeMain: Bool { true }

    func setMurmurOnly(_ on: Bool) {
        guard on != isMurmurOnly else { return }
        // Keep the flock where it is on screen: the content area stays put
        // and the title bar comes or goes around it.
        let content = contentRect(forFrameRect: frame)
        isMurmurOnly = on
        if on {
            styleMask = [.borderless, .resizable]
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
            level = .floating
            isMovableByWindowBackground = false
            collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
        } else {
            styleMask = Self.normalStyle
            applyNormalBackground()
            hasShadow = true
            level = .normal
            isMovableByWindowBackground = false
            collectionBehavior.remove([.canJoinAllSpaces, .fullScreenAuxiliary])
            title = "Murmur"
        }
        var target = frameRect(forContentRect: content)
        if !on {
            // Back to the normal window: at least its minimum size (the
            // panel may be open again), and fully on the visible screen.
            target.size.width = max(target.width, minSize.width)
            target.size.height = max(target.height, minSize.height)
            target = Self.fit(target, on: screen ?? NSScreen.main)
        }
        setFrame(target, display: true)
        makeKeyAndOrderFront(nil)
    }

    /// Moves (and if needed shrinks) a frame so all of it is within the
    /// screen's visible area, clear of the menu bar and the Dock.
    static func fit(_ frame: NSRect, on screen: NSScreen?) -> NSRect {
        guard let area = screen?.visibleFrame else { return frame }
        var f = frame
        f.size.width = min(f.width, area.width)
        f.size.height = min(f.height, area.height)
        f.origin.x = min(max(f.minX, area.minX), area.maxX - f.width)
        f.origin.y = min(max(f.minY, area.minY), area.maxY - f.height)
        return f
    }

    /// Frosted glass needs a see-through window; the blur itself is drawn
    /// by the SwiftUI background.
    func applyNormalBackground() {
        isOpaque = !frosted
        backgroundColor = frosted ? .clear : .windowBackgroundColor
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
