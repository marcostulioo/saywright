import Testing
@testable import SaywrightCore

struct KeyChordTests {
    let shift: UInt64 = 0x20000, fn: UInt64 = 0x800000, control: UInt64 = 0x40000
    let option: UInt64 = 0x80000, leftOption: UInt64 = 0x20, rightOption: UInt64 = 0x40
    let command: UInt64 = 0x100000, rightCommand: UInt64 = 0x10

    func events(_ chord: KeyChord, _ raw: [RawKey]) -> [KeyEvent] {
        var detector = KeyChordDetector(chord: chord)
        return raw.compactMap { detector.read($0) }
    }

    @Test func shiftAndFnTogetherAreTheKey() {
        #expect(events(.shiftFn, [.modifiers(flags: shift), .modifiers(flags: shift | fn), .modifiers(flags: fn), .modifiers(flags: 0)]) == [.down, .up])
    }

    @Test func eitherOneAloneIsNot() {
        #expect(events(.shiftFn, [.modifiers(flags: shift), .modifiers(flags: 0), .modifiers(flags: fn), .modifiers(flags: 0)]) == [])
    }

    @Test func rightOptionIsToldApartFromLeft() {
        #expect(events(.rightOption, [.modifiers(flags: option | leftOption), .modifiers(flags: 0)]) == [])
        #expect(events(.rightOption, [.modifiers(flags: option | rightOption), .modifiers(flags: 0)]) == [.down, .up])
    }

    @Test func rightCommandWorksToo() {
        #expect(events(.rightCommand, [.modifiers(flags: command | rightCommand), .modifiers(flags: 0)]) == [.down, .up])
    }

    @Test func otherKeysAndEscAreReported() {
        #expect(events(.shiftFn, [.key(code: 0), .key(code: 53)]) == [.otherKey, .escape])
    }

    @Test func anExtraModifierWhileHeldCountsAsAnotherKey() {
        #expect(events(.shiftFn, [.modifiers(flags: shift | fn), .modifiers(flags: shift | fn | control), .modifiers(flags: 0)]) == [.down, .otherKey, .up])
    }

    @Test func theKeyPressedWithAnotherModifierIsAShortcutOfSomethingElse() {
        #expect(events(.shiftFn, [.modifiers(flags: control), .modifiers(flags: control | shift | fn), .modifiers(flags: 0)]) == [])
    }

    @Test func vWithTheKeyHeldInsertsTheLastDictation() {
        #expect(events(.shiftFn, [.modifiers(flags: shift | fn), .key(code: 9)]) == [.down, .insertLast])
        #expect(events(.rightOption, [.modifiers(flags: option | rightOption), .key(code: 9)]) == [.down, .insertLast])
    }

    @Test func vWithoutTheKeyIsJustV() {
        #expect(events(.shiftFn, [.key(code: 9), .modifiers(flags: command), .key(code: 9)]) == [.otherKey, .otherKey])
    }

    @Test func tabSwitchesTheMode() {
        #expect(events(.shiftFn, [.modifiers(flags: shift | fn), .key(code: 48)]) == [.down, .switchMode])
    }

    /// ⌘Tab changes apps and ⌥⌘Esc force-quits; both must keep working during a locked recording.
    @Test func tabAndEscInOtherShortcutsAreLeftAlone() {
        #expect(events(.shiftFn, [.modifiers(flags: command), .key(code: 48), .key(code: 53)]) == [.otherKey, .otherKey])
    }

    @Test func theDictationKeyItselfDoesNotMakeEscAnotherShortcut() {
        #expect(events(.rightCommand, [.modifiers(flags: command | rightCommand), .key(code: 53)]) == [.down, .escape])
    }

    /// With the recording locked nothing is held, so these are ⌘Tab, ⌥Tab and Shift+Tab, which changes modes in Claude Code.
    @Test(arguments: [(KeyChord.rightCommand, UInt64(0x100008)), (.rightOption, 0x80020), (.shiftFn, 0x20000)])
    func theOtherSideOfTheKeyMakesItAnotherShortcut(chord: KeyChord, flags: UInt64) {
        #expect(events(chord, [.modifiers(flags: flags), .key(code: 48), .key(code: 53)]) == [.otherKey, .otherKey])
    }
}
