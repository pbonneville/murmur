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
    private var tuningWindow: TuningWindow?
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
        window.frosted = flockSettings.windowBackground == .glass
        window.glassBlur = flockSettings.glassBlur
        window.backdropBlur = Double(flockSettings.tuning.backdropBlur)
        window.applyNormalBackground()
        let hosting = NSHostingView(rootView: MeterView(controller: controller, flockSettings: flockSettings))
        // Don't let SwiftUI resize the window to fit its content (a
        // relaunch, say): the window keeps the size Paul gave it.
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
        flockSettings.onWindowBackgroundChange = { [weak window] kind in window?.frosted = kind == .glass }
        flockSettings.onGlassBlurChange = { [weak window] amount in window?.glassBlur = amount }
        flockSettings.onBackdropBlurChange = { [weak window] amount in window?.backdropBlur = amount }
        let tuning = TuningWindow(settings: flockSettings, mainWindow: { [weak window] in window })
        flockSettings.onTuningPanelChange = { [weak tuning] open in tuning?.setOpen(open) }
        tuningWindow = tuning
        if flockSettings.showTuningPanel { tuning.setOpen(true) }
        // Esc leaves murmur-only mode (in the tuning window it closes that).
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, event.window == nil || event.window is MurmurWindow, let settings = self?.flockSettings, settings.murmurOnly {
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
        let mcp = MurmurMCP(settings: flockSettings, capture: controller, window: { [weak self] in self?.window },
                            tuningWindow: { [weak self] in self?.tuningWindow?.window })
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
    override var minSize: NSSize {
        get { Self.minimum }
        set {}
    }
    /// Whether the normal window is see-through frosted glass, rather than
    /// an opaque background drawn by SwiftUI (MeterView).
    var frosted = false {
        didSet { if !isMurmurOnly { applyNormalBackground() } }
    }
    /// How much the glass blurs what's behind it: 0 is clear, 1 the most.
    var glassBlur = 0.55 {
        didSet { applyBlur() }
    }
    /// The same in murmur-only mode, where only the backdrop (and the dots)
    /// cover anything, so the blur takes the backdrop's shape.
    var backdropBlur = 0.0 {
        didSet { if backdropBlur != oldValue { applyBlur() } }
    }
    /// No visible title bar: the background and flock fill the whole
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
            applyBlur()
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
            // Back to the normal window: at least its minimum size, and
            // fully on the visible screen.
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

    /// Frosted glass needs a see-through window; the window server blurs
    /// what's behind it, and SwiftUI draws a dark tint on top.
    func applyNormalBackground() {
        isOpaque = !frosted
        // Not fully clear: with no background at all, macOS blurs the whole
        // square behind the rounded window after murmur-only mode or a blur
        // change, and it shows as a square border around the corners.
        backgroundColor = frosted ? NSColor.black.withAlphaComponent(0.01) : .black
        applyBlur()
    }

    /// Sets the blur on the window itself, as terminal apps do, instead of an
    /// NSVisualEffectView, which in test captures came back much darker after
    /// murmur-only mode. Check blur by eye: CGWindowList captures draw any
    /// blurred background as the same flat gray, whatever is behind it.
    /// The call isn't public; without it the glass is clear, just unblurred.
    private func applyBlur() {
        guard windowNumber > 0, let call = Self.setBlurRadius else { return }
        let amount = isMurmurOnly ? backdropBlur : frosted ? glassBlur : 0
        // Never quite 0 in murmur-only mode: once a borderless window's blur
        // has been 0, macOS blurs its whole square instead of just what's
        // drawn in it. 1 point is too little to notice.
        call(UInt32(windowNumber), Int32(max(30 * min(max(amount, 0), 1), isMurmurOnly ? 1 : 0).rounded()))
    }

    private static let setBlurRadius: ((UInt32, Int32) -> Void)? = {
        typealias Connection = @convention(c) () -> UInt32
        typealias SetRadius = @convention(c) (UInt32, UInt32, Int32) -> Int32
        let loaded = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let connection = dlsym(loaded, "CGSMainConnectionID"),
              let setRadius = dlsym(loaded, "CGSSetWindowBackgroundBlurRadius") else { return nil }
        let connect = unsafeBitCast(connection, to: Connection.self)
        let set = unsafeBitCast(setRadius, to: SetRadius.self)
        return { window, radius in _ = set(connect(), window, radius) }
    }()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
