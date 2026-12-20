import SwiftUI

/// Step 1 visual: one big number (0-100) and a bar.
/// Later steps swap this view for the dot / particle renderers; they read
/// the same `controller.meter.level()` every frame.
struct MeterView: View {
    let controller: CaptureController

    var body: some View {
        @Bindable var controller = controller
        VStack(spacing: 16) {
            Picker("Listen to", selection: $controller.selection) {
                ForEach(SourceSelection.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Spacer(minLength: 0)
            switch controller.status {
            case .capturing(let sources):
                LiveMeter(meter: controller.meter)
                Text("Listening to \(sources.map(\.displayName).joined(separator: " + "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)

            case .starting:
                ProgressView()
                Text("Starting…").foregroundStyle(.secondary)

            case .waitingForApp:
                Image(systemName: "waveform.slash")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Waiting for \(controller.selection.waitingName) to open…")
                    .foregroundStyle(.secondary)

            case .needsPermission:
                PermissionView(controller: controller)

            case .failed(let message):
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40))
                    .foregroundStyle(.orange)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Try Again") { controller.retry() }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(minWidth: 360, minHeight: 300)
    }
}

private struct LiveMeter: View {
    let meter: LevelMeter

    var body: some View {
        TimelineView(.animation) { _ in
            let level = meter.level()
            let value = Int((level * 100).rounded())
            VStack(spacing: 14) {
                Text("\(value)")
                    .font(.system(size: 96, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.identity)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(level > 0.8 ? Color.orange : Color.accentColor)
                            .frame(width: max(geo.size.width * CGFloat(level), 0))
                    }
                }
                .frame(height: 14)
            }
        }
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
