import SwiftUI

/// Main window content: the source picker, the visual (step 3: the particle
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
        .background(.black)
        .environment(\.colorScheme, .dark)
    }

    private var content: some View {
        @Bindable var controller = controller
        return VStack(spacing: 16) {
            Picker("Listen to", selection: $controller.selection) {
                ForEach(SourceSelection.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch controller.status {
            case .capturing(let sources):
                FlockView(meter: controller.meter, settings: flockSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Text("Listening to \(sources.map(\.displayName).joined(separator: " + "))")
                    Spacer()
                    LevelReadout(meter: controller.meter)
                    PresetMenu(settings: flockSettings)
                        .menuStyle(.borderlessButton)
                    Button {
                        flockSettings.murmurOnly = true
                    } label: {
                        Image(systemName: "bird")
                    }
                    .buttonStyle(.borderless)
                    .help("Murmur-only: just the flock, floating over other windows. Press Esc to come back.")
                    Button {
                        flockSettings.showSizeGuides.toggle()
                    } label: {
                        Image(systemName: flockSettings.showSizeGuides ? "circle.circle.fill" : "circle.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Show or hide the size guides (drag a ring to resize)")
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { flockSettings.showTuningPanel.toggle() }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .buttonStyle(.borderless)
                    .help("Show or hide the tuning sliders")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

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

/// Small 0-100 number, kept for tuning the loudness mapping by eye.
private struct LevelReadout: View {
    let meter: LevelMeter

    var body: some View {
        TimelineView(.animation) { _ in
            Text("\(Int((meter.level() * 100).rounded()))")
                .monospacedDigit()
        }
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
