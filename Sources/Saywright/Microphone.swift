@preconcurrency import AVFoundation
import CoreAudio
import SaywrightCore
import Synchronization

/// Records a microphone into memory as 16 kHz mono, which is what Whisper wants.
@MainActor final class Microphone: Recorder {
    /// Audio arrives in buffers of about 100 ms, so the last syllable is still on its way when the key is released.
    private static let tail: Duration = .milliseconds(120)

    /// How loud the User is speaking, from 0 to 1, many times a second.
    var onLevel: (Double) -> Void = { _ in }
    /// The microphone to use; the system's when nil or unplugged.
    var deviceID: () -> String? = { nil }
    /// The recording could not go on, because no microphone is left.
    var onStopped: () -> Void = {}
    private var current: (opening: Task<OpenMicrophone, Error>, samples: SampleStore)?

    func start(opened: @escaping @MainActor (Error?) -> Void) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return opened(UserError("Allow the microphone in System Settings"))
        }
        open(into: SampleStore(), opened: opened)
    }

    private func open(into samples: SampleStore, opened: @escaping @MainActor (Error?) -> Void) {
        let opening = Task { [device = deviceID().flatMap(Self.audioDevice)] in
            try await OpenMicrophone.open(device, into: samples) { [weak self] level in
                Task { @MainActor in self?.onLevel(level) }
            } onChange: { [weak self] microphone in
                Task { @MainActor in await self?.continueRecording(after: microphone) }
            }
        }
        current = (opening, samples)
        Task {
            let result = await opening.result
            guard current?.opening == opening else { return }
            if case .failure(let error) = result { opened(error) } else { opened(nil) }
        }
    }

    /// The engine stops by itself when the microphone is unplugged or changes format, as AirPods do.
    /// The recording goes on with the microphone there is now, and keeps what it has.
    private func continueRecording(after stopped: OpenMicrophone) async {
        guard let (opening, samples) = current, let microphone = try? await opening.value, microphone === stopped,
              current?.opening == opening, !stopped.isRunning else { return }
        open(into: samples) { [weak self] error in
            if error != nil { self?.onStopped() }
        }
        await stopped.close()
    }

    func stop() async throws -> Recording {
        // Taken over first: the User may cancel and start another recording during the wait.
        guard let (opening, samples) = current else { throw UserError("No microphone found") }
        current = nil
        do {
            let microphone = try await opening.value
            try? await Task.sleep(for: Self.tail)
            await microphone.close()
        } catch {
            // It may be the microphone that should have taken over, after the first one was unplugged.
            if samples.all.isEmpty { throw error }
        }
        let all = samples.all
        return Recording(wav: wavFile(samples: all, sampleRate: OpenMicrophone.sampleRate),
                         duration: Double(all.count) / Double(OpenMicrophone.sampleRate))
    }

    func cancel() {
        guard let opening = current?.opening else { return }
        current = nil
        Task { try? await opening.value.close() }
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
}

/// An audio engine that is recording. Opening and closing one can take over a second with a Bluetooth headset,
/// so both happen on a queue of their own: the main thread has the whole Mac's keyboard waiting for it.
private final class OpenMicrophone: @unchecked Sendable {
    static let sampleRate = 16_000
    private static let queue = DispatchQueue(label: "microphone", qos: .userInteractive)

    private let engine: AVAudioEngine
    private var observer: (any NSObjectProtocol)?
    var isRunning: Bool { engine.isRunning }

    static func open(_ device: AudioDeviceID?, into samples: SampleStore, onLevel: @escaping @Sendable (Double) -> Void,
                     onChange: @escaping @Sendable (OpenMicrophone) -> Void) async throws -> OpenMicrophone {
        try await withCheckedThrowingContinuation { opened in
            queue.async {
                opened.resume(with: Result { try OpenMicrophone(device, into: samples, onLevel: onLevel, onChange: onChange) })
            }
        }
    }

    private init(_ device: AudioDeviceID?, into samples: SampleStore, onLevel: @escaping @Sendable (Double) -> Void,
                 onChange: @escaping @Sendable (OpenMicrophone) -> Void) throws {
        engine = Self.engine(for: device)
        guard engine.inputNode.outputFormat(forBus: 0).sampleRate > 0 else { throw UserError("No microphone found") }
        // Before it starts, because starting can be what makes a headset change its format.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            if let self { onChange(self) }
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil, block: Self.collector(into: samples, onLevel: onLevel))
        do {
            try engine.start()
        } catch {
            end()
            throw UserError("The microphone could not start")
        }
    }

    /// Recording in a format other than the device's ends the app, so one that is not ready gives way to the system's.
    private static func engine(for device: AudioDeviceID?) -> AVAudioEngine {
        let engine = AVAudioEngine()
        guard let device else { return engine }
        let input = engine.inputNode
        do { try input.auAudioUnit.setDeviceID(device) } catch { return AVAudioEngine() }
        return input.inputFormat(forBus: 0).sampleRate == input.outputFormat(forBus: 0).sampleRate ? engine : AVAudioEngine()
    }

    func close() async {
        await withCheckedContinuation { closed in
            Self.queue.async {
                self.end()
                closed.resume()
            }
        }
    }

    private func end() {
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// What it returns runs on the audio thread, one buffer at a time.
    private static func collector(into samples: SampleStore, onLevel: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true)!
        nonisolated(unsafe) var converter: AVAudioConverter?
        return { buffer, _ in
            let buffer = mono(buffer)
            if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 16
            guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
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

/// The average of all channels: on an audio interface the microphone can be on any of them, and a converter
/// takes only the first.
func mono(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
    let channels = Int(buffer.format.channelCount)
    guard channels > 1, let input = buffer.floatChannelData,
          let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
          let mixed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength), let output = mixed.floatChannelData?[0]
    else { return buffer }
    mixed.frameLength = buffer.frameLength
    for frame in 0..<Int(buffer.frameLength) {
        var sum: Float = 0
        for channel in 0..<channels {
            sum += buffer.format.isInterleaved ? input[0][frame * channels + channel] : input[channel][frame]
        }
        output[frame] = sum / Float(channels)
    }
    return mixed
}

/// Samples written on the audio thread and read on the main one.
private final class SampleStore: Sendable {
    private let samples = Mutex<[Int16]>([])
    var all: [Int16] { samples.withLock { $0 } }
    func append(_ new: [Int16]) { samples.withLock { $0 += new } }
}
