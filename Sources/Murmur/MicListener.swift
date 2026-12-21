import AVFoundation
import CoreAudio
import Observation
import QuartzCore

/// Listens to the user's own voice (the Mac's microphone, or another input
/// they pick) so the flock can bounce lightly while they talk: a sign Murmur
/// is listening. It never gathers the flock into the orb; that stays Claude's.
///
/// Off until switched on. The first time it starts, macOS asks for
/// microphone permission. The audio is only measured for a voice and its
/// loudness, never recorded or sent anywhere.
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
        let voice = VoiceDetector(sampleRate: sampleRate)
        let channels = ChannelPicker()
        return { _, frameCount, audio in
            let frames = Int(frameCount)
            guard frames > 0 else { return noErr }
            guard let (samples, stride, count) = channels.loudest(audio, frames: frames) else { return noErr }
            let duration = Double(count) / sampleRate
            let level = voice.level(samples, stride: stride, count: count)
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

/// Picks the channel to listen to: the loudest (a MacBook's mic array has
/// several, and they aren't equally loud). It changes only when another is
/// clearly louder, since every change is a small click in the sound. Used
/// only on the audio thread.
private final class ChannelPicker: @unchecked Sendable {
    private var current = 0
    private var currentPower: Float = 0

    func loudest(_ audio: UnsafePointer<AudioBufferList>, frames: Int)
        -> (samples: UnsafePointer<Float>, stride: Int, count: Int)? {
        var index = 0
        var best = (index: 0, power: Float(-1))
        var chosen: (UnsafePointer<Float>, Int, Int)?, bestChannel: (UnsafePointer<Float>, Int, Int)?
        for buffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audio)) {
            let channels = max(Int(buffer.mNumberChannels), 1)
            let count = min(frames, Int(buffer.mDataByteSize) / (4 * channels))
            defer { index += channels }
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self), count > 0 else { continue }
            for c in 0..<channels {
                var sum: Float = 0
                for i in 0..<count { sum += samples[i * channels + c] * samples[i * channels + c] }
                let power = sum / Float(count)
                let channel = (UnsafePointer(samples + c), channels, count)
                if index + c == current { chosen = channel; currentPower = power }
                if power > best.power { best = (index + c, power); bestChannel = channel }
            }
        }
        if chosen == nil || best.power > currentPower * 4 {
            current = best.index
            chosen = bestChannel
        }
        return chosen
    }
}
