import AVFoundation
import CoreAudio
import Observation
import QuartzCore

/// Listens to the user's own voice (the Mac's microphone, or another input
/// they pick) so the flock can bounce lightly while they talk: a sign Murmur
/// is listening. It never gathers the flock into the orb; that stays Claude's.
///
/// Off until switched on. The first time it starts, macOS asks for
/// microphone permission. The audio is only measured for loudness, never
/// recorded or sent anywhere.
@MainActor
@Observable
final class MicListener {
    static let shared = MicListener()

    enum Status: String {
        case off, starting, listening, denied, unavailable
    }

    struct Input: Equatable {
        let id: AudioDeviceID
        let uid: String
        let name: String
    }

    /// Loudness of the user's voice, 0...1, read once per frame.
    nonisolated let meter = LevelMeter()

    private(set) var status: Status = .off
    private(set) var detail: String = ""

    /// Whether the flock listens to the user's voice. Saved.
    var enabled: Bool = UserDefaults.standard.bool(forKey: "listenToMe") {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "listenToMe")
            restart()
        }
    }

    /// The input device's UID, or "" for the system's default input. Saved.
    var inputUID: String = UserDefaults.standard.string(forKey: "micInput") ?? "" {
        didSet {
            UserDefaults.standard.set(inputUID, forKey: "micInput")
            restart()
        }
    }

    @ObservationIgnored private var engine: AVAudioEngine?

    private init() {}

    /// Starts listening if it's switched on. Call once at launch.
    func startIfEnabled() { restart() }

    private func restart() {
        stopEngine()
        guard enabled else {
            status = .off
            detail = ""
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startEngine()
        case .notDetermined:
            status = .starting
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in
                    let me = MicListener.shared
                    guard me.enabled else { return }
                    if granted { me.startEngine() } else { me.markDenied() }
                }
            }
        default:
            markDenied()
        }
    }

    private func markDenied() {
        status = .denied
        detail = "Microphone access is off. Allow Murmur in System Settings, Privacy & Security, Microphone."
    }

    private func startEngine() {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if !inputUID.isEmpty {
            guard let device = Self.inputs().first(where: { $0.uid == inputUID }),
                  let unit = input.audioUnit else {
                status = .unavailable
                detail = "That input isn't connected. Pick another, or the default."
                return
            }
            var id = device.id
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = .unavailable
            detail = "No microphone input is available."
            return
        }
        // A sink node, not a tap: macOS hands a tap 0.1 s at a time, too
        // coarse to see syllables, while a sink gets each piece as it comes.
        let sink = AVAudioSinkNode(receiverBlock: Self.makeReceiver(meter: meter, sampleRate: format.sampleRate))
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
        do {
            try engine.start()
            self.engine = engine
            status = .listening
            detail = ""
        } catch {
            status = .unavailable
            detail = "Couldn't start the microphone: \(error.localizedDescription)"
        }
    }

    /// The audio callback, made outside the main actor: it runs on a realtime
    /// audio thread, and a closure written inside this class would assert it's
    /// on the main thread and crash. It must not allocate or wait.
    nonisolated private static func makeReceiver(meter: LevelMeter, sampleRate: Double) -> AVAudioSinkNodeReceiverBlock {
        let gain = AutoGain()
        return { _, frameCount, audio in
            let frames = Int(frameCount)
            guard frames > 0 else { return noErr }
            // The loudest channel (a MacBook's mic array has several, and
            // they aren't equally loud).
            var loudest: Float = 0
            for buffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audio)) {
                guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let channels = max(Int(buffer.mNumberChannels), 1)
                let count = min(frames, Int(buffer.mDataByteSize) / (4 * channels))
                for c in 0..<channels {
                    var sum: Float = 0
                    for i in 0..<count { sum += samples[i * channels + c] * samples[i * channels + c] }
                    loudest = max(loudest, sum / Float(frames))
                }
            }
            let duration = Double(frames) / sampleRate
            let level = gain.normalize(db: 10 * log10(max(loudest, 1e-12)), duration: duration)
            // Hand the meter the loudness that maps to this level on its scale.
            let t = meter.tuning
            let db = t.floorDB + level * (t.ceilingDB - t.floorDB)
            meter.ingest(rms: level > 0 ? pow(10, db / 20) : 0, duration: duration)
            return noErr
        }
    }

    private func stopEngine() {
        engine?.stop()
        engine = nil
        meter.reset()
    }

    /// The name of the input in use.
    var inputName: String {
        if inputUID.isEmpty { return "Default input" }
        return Self.inputs().first(where: { $0.uid == inputUID })?.name ?? "Disconnected input"
    }

    /// Audio devices that can record.
    static func inputs() -> [Input] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
        else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr
        else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioObjectPropertyScopeInput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0
            else { return nil }
            guard let uid = stringProperty(id, kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(id, kAudioObjectPropertyName) else { return nil }
            return Input(id: id, uid: uid, name: name)
        }
    }

    private static func stringProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let string = value?.takeRetainedValue() else { return nil }
        return string as String
    }
}

/// Maps microphone loudness to 0...1 relative to what this input actually
/// delivers: the room's noise floor and the recent loudest speech. Input
/// levels vary a lot (another app's voice processing, like a call in Claude
/// Duet, can leave other apps a very quiet signal), so fixed decibel limits
/// would miss the voice entirely. Used only on the audio thread.
private final class AutoGain: @unchecked Sendable {
    private var floor: Float = -70
    private var peak: Float = -40

    func normalize(db: Float, duration: Double) -> Float {
        let d = Float(duration)
        // The floor drops quickly to quiet moments and creeps up slowly.
        floor = db < floor ? floor + (db - floor) * min(d / 0.5, 1) : floor + min(d * 1.0, db - floor)
        // The peak jumps to loud moments and relaxes over about 20 seconds.
        peak = db > peak ? db : peak - d * 0.75
        peak = max(peak, floor + 18)
        // Speech starts a few dB above the floor; the top is the recent peak.
        let start = floor + 6
        return min(max((db - start) / max(peak - start, 6), 0), 1)
    }
}
