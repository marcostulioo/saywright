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

    // MARK: A chord with a key

    let option: UInt64 = 0x80000
    let space: Int64 = 49

    /// The engine lets `down` pass, but a space typed into the prompt is never wanted.
    @Test func theKeyOfTheChordNeverReachesTheApp() {
        filter.chord = KeyChord(flags: option, key: space)
        _ = filter.read(.modifiers(flags: option), at: 0)
        #expect(filter.read(.key(code: space), at: 0))
        #expect(filter.read(.key(code: space, isRepeat: true), at: 0.5))
        _ = filter.read(.modifiers(flags: 0), at: 1)
        #expect(events.all == [.down, .up])
        #expect(filter.read(.key(code: space, isRepeat: true), at: 1.1), "the modifier came up first")
        #expect(filter.read(.keyUp(code: space), at: 1.2))
        #expect(!filter.read(.key(code: space), at: 2), "alone it is a space again")
    }

    @Test func aLostReleaseOfItsKeyIsNoticed() {
        filter.chord = KeyChord(flags: 0, key: 96)
        _ = filter.read(.key(code: 96), at: 0)
        filter.catchUp(flags: 0, isKeyDown: { _ in true }, at: 1)
        #expect(events.all == [.down])
        #expect(filter.read(.key(code: 96, isRepeat: true), at: 1.5))
        filter.catchUp(flags: 0, isKeyDown: { _ in false }, at: 2)
        #expect(events.all == [.down, .up])
    }

    // MARK: Choosing another

    @Test func whileRecordingAShortcutNothingIsDictatedOrTyped() {
        var seen: [RawKey] = []
        filter.onRecording = { seen.append($0) }
        _ = filter.read(.modifiers(flags: shiftFn), at: 0)
        #expect(filter.read(.key(code: 0), at: 0.1))
        #expect(filter.read(.keyUp(code: 0), at: 0.2))
        _ = filter.read(.modifiers(flags: 0), at: 0.3)
        #expect(seen == [.modifiers(flags: shiftFn), .key(code: 0), .modifiers(flags: 0)])
        #expect(events.all.isEmpty)

        filter.onRecording = nil
        _ = filter.read(.modifiers(flags: shiftFn), at: 1)
        #expect(events.all == [.down])
    }

    /// The dialog may stay open behind another app.
    @Test func keysForAnotherAppAreNotTaken() {
        var seen: [RawKey] = []
        var isInFront = true
        filter.onRecording = { seen.append($0) }
        filter.mayRecord = { isInFront }
        #expect(filter.read(.key(code: 0), at: 0))
        isInFront = false
        #expect(filter.read(.keyUp(code: 0), at: 0.1), "its press was kept")
        #expect(!filter.read(.key(code: 1), at: 1))
        #expect(!filter.read(.key(code: 1, isRepeat: true), at: 1.1))
        #expect(!filter.read(.keyUp(code: 1), at: 1.2))
        #expect(!filter.read(.modifiers(flags: shiftFn), at: 2))
        #expect(seen == [.key(code: 0)])
        #expect(events.all.isEmpty, "and nothing is dictated")
    }

    @Test(arguments: [Int64(53), 36, 76]) func returnAndEscStillReachTheDialog(code: Int64) {
        var seen: [RawKey] = []
        filter.onRecording = { seen.append($0) }
        #expect(!filter.read(.key(code: code), at: 0))
        #expect(!filter.read(.keyUp(code: code), at: 0.1))
        #expect(seen.isEmpty)
        _ = filter.read(.modifiers(flags: option), at: 1)
        #expect(filter.read(.key(code: code), at: 1), "with a modifier they are a shortcut like any other")
    }

    // MARK: Two keys

    let controlFn: UInt64 = 0x840000
    let fn: UInt64 = 0x800000

    @Test func eachKeySaysWhichItIs() {
        filter.promptChord = .controlFn
        for (time, flags) in [shiftFn, 0, fn, controlFn, fn, 0].enumerated() { _ = filter.read(.modifiers(flags: flags), at: Double(time)) }
        #expect(events.all == [.down, .up, .promptDown, .up])
    }

    @Test func whatIsPressedWithEitherKeyHeldIsReportedOnce() {
        filter.promptChord = .controlFn
        for flags in [shiftFn, controlFn] {
            events.all = []
            _ = filter.read(.modifiers(flags: flags), at: 0)
            for code in [48, 9, 0] as [Int64] { _ = filter.read(.key(code: code), at: 0.1) }
            _ = filter.read(.modifiers(flags: 0), at: 1)
            #expect(events.all.dropFirst() == [.switchMode, .insertLast, .otherKey, .up])
        }
    }

    @Test func withNoneHeldEscAndTabAreReportedOnce() {
        filter.promptChord = .controlFn
        #expect(filter.read(.key(code: escape), at: 0))
        _ = filter.read(.key(code: 48), at: 1)
        #expect(events.all == [.escape, .switchMode])
    }

    /// Option for speech and Option + Space for prompts: the first is on the way to the second.
    @Test func aKeyInsideTheOtherGivesWayToIt() {
        filter.chord = KeyChord(flags: option | 0x20)
        filter.promptChord = KeyChord(flags: option, key: space)
        _ = filter.read(.modifiers(flags: option | 0x20), at: 0)
        #expect(filter.read(.key(code: space), at: 0.2))
        #expect(filter.read(.keyUp(code: space), at: 3))
        _ = filter.read(.modifiers(flags: 0), at: 3.1)
        #expect(events.all == [.down, .otherKey, .promptDown, .up])
    }

    /// After a while it is a finger that slipped, and its release must not end the Dictation.
    @Test func aKeyInsideTheOtherDoesNotTakeOverLater() {
        filter.chord = KeyChord(flags: option | 0x20)
        filter.promptChord = KeyChord(flags: option, key: space)
        _ = filter.read(.modifiers(flags: option | 0x20), at: 0)
        _ = filter.read(.key(code: space), at: 5)
        _ = filter.read(.keyUp(code: space), at: 5.1)
        #expect(events.all == [.down, .otherKey])
        _ = filter.read(.modifiers(flags: 0), at: 9)
        #expect(events.all == [.down, .otherKey, .up])
    }

    @Test func aLostReleaseOfTheSecondKeyIsNoticed() {
        filter.promptChord = .controlFn
        _ = filter.read(.modifiers(flags: controlFn), at: 0)
        filter.catchUp(flags: 0, at: 2)
        #expect(events.all == [.promptDown, .up])
    }
}
