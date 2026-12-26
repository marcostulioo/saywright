import Foundation

/// A WAV file with 16-bit mono audio.
public func wavFile(samples: [Int16], sampleRate: Int) -> Data {
    let bytesPerSample = 2
    let size = UInt32(samples.count * bytesPerSample)
    var data = Data(capacity: 44 + Int(size))
    func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    data.append(contentsOf: "RIFF".utf8)
    append(36 + size)
    data.append(contentsOf: "WAVEfmt ".utf8)
    append(UInt32(16))
    append(UInt16(1)) // PCM
    append(UInt16(1)) // channels
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * bytesPerSample))
    append(UInt16(bytesPerSample))
    append(UInt16(16)) // bits per sample
    data.append(contentsOf: "data".utf8)
    append(size)
    samples.forEach { append($0) }
    return data
}

/// How loud audio is, from 0 (−60 dB or less) to 1 (full scale), for the voice indicator.
public func loudness(of samples: [Int16]) -> Double {
    guard !samples.isEmpty else { return 0 }
    let power = samples.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) } / Double(samples.count)
    guard power > 0 else { return 0 }
    return min(1, max(0, 1 + 10 * log10(power) / 60))
}
