import AppKit
import CoreGraphics
import Observation
import ScreenCaptureKit

/// An app whose voice we can listen to.
enum VoiceSource: String, CaseIterable, Sendable {
    case duet, desktop

    /// Bundle ID prefix. A prefix, so helper processes shipped under the same
    /// ID family (for example Claude Desktop's Electron "Claude Helper"
    /// processes, which is where its audio actually plays) are included too.
    var bundlePrefix: String {
        switch self {
        case .duet: "com.anthropic.aibo"
        case .desktop: "com.anthropic.claudefordesktop"
        }
    }

    var displayName: String {
        switch self {
        case .duet: "Claude Duet"
        case .desktop: "Claude Desktop"
        }
    }

    static func matching(bundleID: String?) -> VoiceSource? {
        guard let bundleID else { return nil }
        return allCases.first { bundleID.hasPrefix($0.bundlePrefix) }
    }
}

/// Which sources to listen to. With `.both`, audio from both apps is mixed
/// into one stream, so the visual reacts to whichever one is speaking.
enum SourceSelection: String, CaseIterable, Identifiable, Sendable {
    case duet, desktop, both

    var id: String { rawValue }

    var sources: Set<VoiceSource> {
        switch self {
        case .duet: [.duet]
        case .desktop: [.desktop]
        case .both: [.duet, .desktop]
        }
    }

    var label: String {
        switch self {
        case .duet: "Claude Duet"
        case .desktop: "Claude Desktop"
        case .both: "Both"
        }
    }

    /// Names for messages like "Waiting for Claude Duet or Claude Desktop…".
    var waitingName: String {
        switch self {
        case .both: "Claude Duet or Claude Desktop"
        default: label
        }
    }
}

/// Owns the capture lifecycle: permission, finding the target apps,
/// starting/stopping the stream, and recovering when an app quits or launches.
@MainActor
@Observable
final class CaptureController {
    enum Status: Equatable {
        case starting
        case needsPermission
        case waitingForApp
        case capturing(sources: [VoiceSource])
        case failed(String)
    }

    private static let selectionKey = "sourceSelection"

    private(set) var status: Status = .starting
    let meter = LevelMeter()

    var selection: SourceSelection {
        didSet {
            guard selection != oldValue else { return }
            UserDefaults.standard.set(selection.rawValue, forKey: Self.selectionKey)
            reconnect()
        }
    }

    @ObservationIgnored private lazy var capture = AppAudioCapture(meter: meter)
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var hasRequestedAccess = false

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey)
        selection = saved.flatMap(SourceSelection.init(rawValue:)) ?? .both
    }

    func start() {
        capture.onStop = { [weak self] _ in
            Task { @MainActor in self?.handleStreamStopped() }
        }
        observeWorkspace()
        Task { await connect() }
    }

    // MARK: Permission

    func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    /// macOS only applies a newly granted Screen Recording permission after relaunch.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }

    func retry() {
        Task { await connect() }
    }

    // MARK: Connecting

    /// Tear down the current stream and build a new one for the current
    /// selection and the apps running right now.
    private func reconnect(after seconds: Double = 0) {
        // Without permission there is nothing to reconnect, and trying again
        // would only re-trigger the system prompt. Wait for the user to grant
        // it and relaunch.
        if status == .needsPermission { return }
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled, let self else { return }
            await self.capture.stop()
            self.status = .starting
            await self.connect()
        }
    }

    private func connect() async {
        if case .capturing = status { return }

        // Ask the system for permission at most once per launch. Asking again
        // (for example every time a Claude helper process starts) would show
        // the prompt over and over.
        if !CGPreflightScreenCaptureAccess() {
            if !hasRequestedAccess {
                hasRequestedAccess = true
                CGRequestScreenCaptureAccess()
            }
            status = .needsPermission
            return
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let wanted = selection.sources
            let apps = content.applications.filter {
                guard let source = VoiceSource.matching(bundleID: $0.bundleIdentifier) else { return false }
                return wanted.contains(source)
            }
            guard !apps.isEmpty else {
                status = .waitingForApp
                scheduleRetry()
                return
            }
            guard let display = content.displays.first else {
                status = .failed("No display found to attach the capture to.")
                return
            }
            try await capture.start(apps: apps, display: display)
            let found = Set(apps.compactMap { VoiceSource.matching(bundleID: $0.bundleIdentifier) })
            status = .capturing(sources: VoiceSource.allCases.filter(found.contains))
        } catch {
            if Self.isPermissionError(error) {
                status = .needsPermission
            } else {
                status = .failed(error.localizedDescription)
                scheduleRetry()
            }
        }
    }

    private func handleStreamStopped() {
        status = .waitingForApp
        scheduleRetry()
    }

    private func scheduleRetry(after seconds: Double = 2) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.connect()
        }
    }

    /// An SCContentFilter is fixed when the stream starts, so when a selected
    /// app launches or quits we rebuild the stream to include exactly the
    /// apps that are running now.
    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        let sourceOf: @Sendable (Notification) -> VoiceSource? = { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            return VoiceSource.matching(bundleID: app?.bundleIdentifier)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let source = sourceOf(note) else { return }
                Task { @MainActor in
                    guard let self, self.selection.sources.contains(source) else { return }
                    // Give a launching app a moment to finish starting up.
                    self.reconnect(after: 1)
                }
            })
        }
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.Code.userDeclined.rawValue
    }
}
