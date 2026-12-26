import Foundation
import Testing
@testable import SaywrightCore

struct AudioTests {
    @Test func theWavFileDescribesMono16BitAudio() {
        let wav = wavFile(samples: [1, -2], sampleRate: 16_000)
        let expected: [UInt8] = Array("RIFF".utf8) + [40, 0, 0, 0] + Array("WAVEfmt ".utf8)
            + [16, 0, 0, 0, 1, 0, 1, 0, 0x80, 0x3E, 0, 0, 0x00, 0x7D, 0, 0, 2, 0, 16, 0]
            + Array("data".utf8) + [4, 0, 0, 0, 1, 0, 0xFE, 0xFF]
        #expect(Array(wav) == expected)
    }

    @Test func loudnessGoesFromSilenceToFullScale() {
        #expect(loudness(of: []) == 0)
        #expect(loudness(of: [0, 0]) == 0)
        #expect(loudness(of: [.max, .min]) > 0.99)
        let speech = loudness(of: Array(repeating: 1500, count: 100))
        #expect(speech > 0.3 && speech < 0.9)
    }
}
