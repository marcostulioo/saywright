import Foundation
import Testing
@testable import Saywright

struct VoiceIndicatorTests {
    let size = NSSize(width: 160, height: 60)

    @Test func itIsCenteredAtTheBottom() {
        let frame = indicatorFrame(for: size, in: NSRect(x: 0, y: 70, width: 1440, height: 800))
        #expect(frame == NSRect(x: 640, y: 78, width: 160, height: 60))
    }

    /// Screens are placed around the main one, so their origins can be anywhere, even negative.
    @Test func itIsCenteredOnAnyScreen() {
        let screen = NSRect(x: -1920, y: -200, width: 1920, height: 1080)
        let frame = indicatorFrame(for: size, in: screen)
        #expect(frame.midX == screen.midX)
        #expect(frame.minY == -192)
    }

    /// A half point would blur the text on a screen that is not Retina.
    @Test func itStartsOnAWholePoint() {
        let frame = indicatorFrame(for: NSSize(width: 161, height: 60), in: NSRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(frame.minX == frame.minX.rounded())
    }
}
