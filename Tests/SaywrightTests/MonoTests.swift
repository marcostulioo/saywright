import AVFoundation
import Testing
@testable import Saywright

struct MonoTests {
    /// The microphone of an audio interface may be on any channel.
    @Test(arguments: [(2, 0), (2, 1), (8, 7)], [true, false]) func everyChannelIsHeard(channels: (count: Int, used: Int), isInterleaved: Bool) throws {
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels.count)))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, interleaved: isInterleaved, channelLayout: layout)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 4
        let data = try #require(buffer.floatChannelData)
        for frame in 0..<4 {
            for channel in 0..<channels.count {
                let sample: Float = channel == channels.used ? 0.8 : 0
                if isInterleaved { data[0][frame * channels.count + channel] = sample } else { data[channel][frame] = sample }
            }
        }
        let mixed = mono(buffer)
        #expect(mixed.format.channelCount == 1)
        #expect(mixed.format.sampleRate == 48_000)
        #expect((0..<4).allSatisfy { abs(mixed.floatChannelData![0][$0] - 0.8 / Float(channels.count)) < 0.001 })
    }
}
