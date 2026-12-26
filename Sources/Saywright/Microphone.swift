@preconcurrency import AVFoundation
import CoreAudio
import SaywrightCore
import Synchronization

/// Records the default microphone into memory as 16 kHz mono, which is what Whisper wants.
@MainActor final class Microphone: Recorder {
    private static let sampleRate = 16_000
    /// Audio arrives in buffers of about 100 ms, so the last syllable is still on its way when the key is released.
    private static let tail: Duration = .milliseconds(120)

    /// How loud the User is speaking, from 0 to 1, many times a second.
    var onLevel: (Double) -> Void = { _ in }
    /// The microphone to use; the system's when nil or unplugged.
    var deviceID: () -> String? = { nil }
    private var engine: AVAudioEngine?
    private var samples = SampleStore()

    func start() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw UserError("Allow the microphone in System Settings")
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if let id = deviceID(), let device = Self.audioDevice(withUID: id) { try? input.auAudioUnit.setDeviceID(device) }
        let from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0,
              let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Self.sampleRate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: from, to: to) else { throw UserError("No microphone found") }
        let samples = SampleStore()
        input.installTap(onBus: 0, bufferSize: 1024, format: from,
                         block: Self.collector(into: samples, converter: converter, format: to) { [weak self] level in
            Task { @MainActor in self?.onLevel(level) }
        })
        do { try engine.start() } catch { throw UserError("The microphone could not start") }
        self.engine = engine
        self.samples = samples
    }

    static var available: [(id: String, name: String)] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map { ($0.uniqueID, $0.localizedName) }
    }

    /// Nil when it is not plugged in.
    private static func audioDevice(withUID uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    func stop() async -> Recording {
        // Taken over first: the User may cancel and start another recording during the wait.
        let (engine, samples) = (self.engine, self.samples)
        self.engine = nil
        try? await Task.sleep(for: Self.tail)
        Self.end(engine)
        let all = samples.all
        return Recording(wav: wavFile(samples: all, sampleRate: Self.sampleRate), duration: Double(all.count) / Double(Self.sampleRate))
    }

    func cancel() {
        Self.end(engine)
        engine = nil
        samples = SampleStore()
    }

    private static func end(_ engine: AVAudioEngine?) {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
    }

    /// Runs on the audio thread, so it is built outside the main actor.
    private nonisolated static func collector(into samples: SampleStore, converter: AVAudioConverter, format: AVAudioFormat,
                                              onLevel: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 16
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            converter.convert(to: output, error: nil) { _, status in
                status.pointee = pending == nil ? .noDataNow : .haveData
                defer { pending = nil }
                return pending
            }
            guard output.frameLength > 0, let data = output.int16ChannelData else { return }
            let new = Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
            samples.append(new)
            onLevel(loudness(of: new))
        }
    }
}

/// Samples written on the audio thread and read on the main one.
private final class SampleStore: Sendable {
    private let samples = Mutex<[Int16]>([])
    var all: [Int16] { samples.withLock { $0 } }
    func append(_ new: [Int16]) { samples.withLock { $0 += new } }
}
