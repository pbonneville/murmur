import SwiftUI

/// Main window content: the visual (step 3: the particle
/// flock), the tuning panel, and status / permission messages.
struct MeterView: View {
    let controller: CaptureController
    let flockSettings: FlockSettings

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
        HStack(spacing: 0) {
            content
            if flockSettings.showTuningPanel {
                Divider()
                TuningPanel(settings: flockSettings)
            }
        }
        .animation(.easeOut(duration: 0.2), value: flockSettings.showTuningPanel)
        .background {
            if flockSettings.frostedGlass {
                // Frosted glass: what's behind the window shows through,
                // blurred, under a dark tint so the flock stays readable.
                ZStack {
                    // Fading the system blur lets some of the sharp view
                    // behind show through, so less blur reads as clearer glass.
                    FrostedGlass()
                        .opacity(flockSettings.glassBlur)
                    Color.black.opacity(0.35)
                }
                .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var content: some View {
        // Which Claude app to follow is chosen from the Listen To menu (or MCP).
        return VStack(spacing: 16) {
            switch controller.status {
            case .capturing:
                FlockView(meter: controller.meter, settings: flockSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) { controls }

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
        .frame(minWidth: 360, minHeight: 360)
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
            ControlButton(symbol: "bird",
                          help: "Murmur-only: just the flock, floating over other windows. Press Esc to come back.") {
                flockSettings.murmurOnly = true
            }
            ControlButton(symbol: flockSettings.showSizeGuides ? "circle.circle.fill" : "circle.circle",
                          help: "Show or hide the size guides (drag a ring to resize)") {
                flockSettings.showSizeGuides.toggle()
            }
            ControlButton(symbol: "slider.horizontal.3", help: "Show or hide the tuning sliders") {
                withAnimation(.easeOut(duration: 0.2)) { flockSettings.showTuningPanel.toggle() }
            }
        }
        .fixedSize()
        .foregroundStyle(.white.opacity(0.4))
        .tint(.white.opacity(0.4))
    }
}

/// A quiet icon button with a generous hit area.
private struct ControlButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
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

/// A blur of whatever is behind the window.
private struct FrostedGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
