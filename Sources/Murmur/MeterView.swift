import SwiftUI

/// Main window content: the visual (step 3: the particle
/// flock), and status / permission messages.
struct MeterView: View {
    let controller: CaptureController
    let flockSettings: FlockSettings
    /// Whether the cursor is over the window: the controls (and the window
    /// buttons) only show then, so otherwise it's just the flock.
    @State private var hovering = false

    var body: some View {
        if flockSettings.murmurOnly {
            // Murmur-only: just the flock, on a clear background.
            FlockView(meter: controller.meter, settings: flockSettings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .contextMenu {
                    Button("Leave Murmur-Only (Esc)") { flockSettings.murmurOnly = false }
                }
                .environment(\.colorScheme, .dark)
        } else {
            normal
        }
    }

    private var normal: some View {
        // Fill the window in every state, so the background does too.
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The title bar is hidden, so use its space too: the flock and the
        // controls reach the top edge (the window buttons float over it).
        .ignoresSafeArea(edges: .top)
        .background {
            Group {
                switch flockSettings.windowBackground {
                case .solid:
                    flockSettings.windowColor.color
                case .glass:
                    // What's behind the window shows through, blurred by the
                    // window itself (MurmurWindow.applyBlur), under a tint
                    // (black by default, so the flock stays readable). Never
                    // quite clear, or clicks could fall through the window.
                    flockSettings.windowColor.color.opacity(max(flockSettings.glassOpacity, 0.03))
                }
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .onHover { inside in
            withAnimation(.easeInOut(duration: inside ? 0.2 : 0.6)) { hovering = inside }
            WindowButtons.setVisible(inside)
        }
        .onAppear { WindowButtons.setVisible(false) }
    }

    private var content: some View {
        // Which Claude app to follow is chosen from the Listen To menu (or MCP).
        return VStack(spacing: 16) {
            switch controller.status {
            case .capturing:
                FlockView(meter: controller.meter, settings: flockSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Undo the padding below: the flock and its backdrop
                    // have the whole window, as in murmur-only mode.
                    .padding(-20)

            case .starting:
                Spacer(minLength: 0)
                ProgressView()
                Text("Starting…").foregroundStyle(.secondary)

            case .waitingForApp:
                Spacer(minLength: 0)
                Image(systemName: "waveform.slash")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Waiting for \(controller.selection.waitingName) to open…")
                    .foregroundStyle(.secondary)

            case .needsPermission:
                Spacer(minLength: 0)
                PermissionView(controller: controller)

            case .failed(let message):
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40))
                    .foregroundStyle(.orange)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Try Again") { controller.retry() }
            }
            if !controller.status.isCapturing { Spacer(minLength: 0) }
        }
        .padding(20)
        // No minimum here: the window sets it (360 by 360). A taller minimum
        // here pushed the content past the window's top edge.
        .overlay(alignment: .topTrailing) {
            if controller.status.isCapturing {
                // Tucked into the top right corner, in the space the title
                // bar used to take, the same distance from the top as from
                // the right.
                controls
                    .padding(.top, 8)
                    .padding(.trailing, 8)
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
            }
        }
    }
}

extension MeterView {
    /// The window's controls, top right, quiet so they don't pull the eye
    /// from the flock, and big enough to hit easily.
    fileprivate var controls: some View {
        HStack(spacing: 4) {
            PresetMenu(settings: flockSettings)
                .menuStyle(.borderlessButton)
                .font(.system(size: 13))
                .fixedSize()
                .frame(maxWidth: 160, alignment: .trailing)
                .padding(.trailing, 6)
            ControlButton(image: Image(nsImage: OrbMark.buttonImage),
                          help: "Murmur-only: just the flock, floating over other windows. Press Esc to come back.") {
                flockSettings.murmurOnly = true
            }
            ControlButton(image: Image(systemName: flockSettings.showSizeGuides ? "circle.circle.fill" : "circle.circle"),
                          help: "Show or hide the size guides (drag a ring to resize)") {
                flockSettings.showSizeGuides.toggle()
            }
            ControlButton(image: Image(systemName: "slider.horizontal.3"), help: "Open or close the tuning window") {
                flockSettings.showTuningPanel.toggle()
            }
        }
        .fixedSize()
        .foregroundStyle(.white.opacity(0.4))
        .tint(.white.opacity(0.4))
    }
}

/// A quiet icon button with a generous hit area.
private struct ControlButton: View {
    let image: Image
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            image
                .font(.system(size: 17))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
                .foregroundStyle(.white.opacity(hovering ? 0.75 : 0.4))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private extension CaptureController.Status {
    var isCapturing: Bool {
        if case .capturing = self { true } else { false }
    }
}

private struct PermissionView: View {
    let controller: CaptureController

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("Screen Recording permission needed")
                .font(.headline)
            Text("Murmur uses Screen Recording to hear Claude's voice. Nothing is recorded or saved.\n\nTurn on Murmur in System Settings → Privacy & Security → Screen & System Audio Recording, then relaunch.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open System Settings") { controller.openPrivacySettings() }
                Button("Relaunch Murmur") { controller.relaunch() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: 380)
    }
}

/// Fades the window's close, minimize and zoom buttons with the controls.
@MainActor
enum WindowButtons {
    static func setVisible(_ visible: Bool) {
        guard let window = NSApp.windows.first(where: { $0 is MurmurWindow }) else { return }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind) else { continue }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = visible ? 0.2 : 0.6
                button.animator().alphaValue = visible ? 1 : 0
            }
        }
    }
}
