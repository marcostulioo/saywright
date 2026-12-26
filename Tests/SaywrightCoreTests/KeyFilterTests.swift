import Foundation
import Testing
@testable import SaywrightCore

@MainActor struct KeyFilterTests {
    let shiftFn: UInt64 = 0x820000
    let escape: Int64 = 53
    let filter = KeyFilter(chord: .shiftFn)
    let events = Events()
    final class Events { var all: [KeyEvent] = [] }

    /// Consumes the first Esc only, like the engine, which is idle after it.
    init() {
        filter.onEvent = { [events] event, _ in
            events.all.append(event)
            return event == .escape && events.all.filter { $0 == .escape }.count == 1
        }
    }

    @Test func holdingAConsumedKeyLeaksNothing() {
        #expect(filter.read(.key(code: escape), at: 0))
        #expect(filter.read(.key(code: escape, isRepeat: true), at: 0.5))
        #expect(filter.read(.key(code: escape, isRepeat: true), at: 0.6))
        #expect(filter.read(.keyUp(code: escape), at: 0.7), "the app never saw it go down")
        #expect(events.all == [.escape], "holding a key is one press")
    }

    @Test func pressingItAgainIsANewPress() {
        _ = filter.read(.key(code: escape), at: 0)
        _ = filter.read(.keyUp(code: escape), at: 0.1)
        #expect(!filter.read(.key(code: escape), at: 1))
        #expect(!filter.read(.key(code: escape, isRepeat: true), at: 1.5))
        #expect(!filter.read(.keyUp(code: escape), at: 2))
    }

    /// macOS turns the listener off when it is slow, and the release can be lost meanwhile.
    @Test func aLostReleaseIsNoticed() {
        _ = filter.read(.modifiers(flags: shiftFn), at: 0)
        filter.catchUp(flags: 0, at: 2)
        #expect(events.all == [.down, .up])
        filter.catchUp(flags: 0, at: 3)
        #expect(events.all == [.down, .up])
    }

    @Test func aKeyStillHeldStaysHeld() {
        _ = filter.read(.modifiers(flags: shiftFn), at: 0)
        filter.catchUp(flags: shiftFn, at: 2)
        #expect(events.all == [.down])
    }

    /// The low bits that tell right from left are not promised outside of keyboard events.
    @Test func catchingUpDoesNotNeedTheSideOfTheKey() {
        filter.chord = .rightCommand
        _ = filter.read(.modifiers(flags: 0x100010), at: 0)
        filter.catchUp(flags: 0x100000, at: 2)
        #expect(events.all == [.down])
    }
}
