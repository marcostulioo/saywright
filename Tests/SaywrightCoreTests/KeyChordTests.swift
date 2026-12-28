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

    // MARK: With a key

    let space: Int64 = 49
    var optionSpace: KeyChord { KeyChord(flags: option, key: space) }

    @Test func aKeyWithModifiersIsHeldLikeAnyOther() {
        #expect(events(optionSpace, [.modifiers(flags: option | leftOption), .key(code: space), .keyUp(code: space), .modifiers(flags: 0)]) == [.down, .up])
        #expect(events(optionSpace, [.modifiers(flags: option | rightOption), .key(code: space), .modifiers(flags: 0), .keyUp(code: space)]) == [.down, .up])
    }

    @Test func itsModifiersOrItsKeyAloneAreNotIt() {
        #expect(events(optionSpace, [.modifiers(flags: option), .modifiers(flags: 0), .key(code: space), .keyUp(code: space)]) == [.otherKey])
        #expect(events(optionSpace, [.modifiers(flags: option | command), .key(code: space)]) == [.otherKey])
    }

    @Test func theOtherKeysKeepTheirJobsWhileItIsHeld() {
        #expect(events(optionSpace, [.modifiers(flags: option), .key(code: space), .key(code: 48), .key(code: 9), .key(code: 53), .key(code: 0)])
            == [.down, .switchMode, .insertLast, .escape, .otherKey])
    }

    @Test func aFunctionKeyNeedsNoModifier() {
        #expect(events(KeyChord(flags: 0, key: 96), [.key(code: 96), .keyUp(code: 96)]) == [.down, .up])
    }

    // MARK: Which can be used

    @Test func theOnesThatWouldBreakOtherThingsAreRefused() {
        let c: Int64 = 8
        for refused in [KeyChord(flags: 0), KeyChord(flags: shift | 0x2), KeyChord(flags: command | 0x8), KeyChord(flags: control | 0x1),
                        KeyChord(flags: 0, key: c), KeyChord(flags: shift, key: c), KeyChord(flags: command, key: c), KeyChord(flags: control, key: c),
                        KeyChord(flags: option, key: 53), KeyChord(flags: command, key: 48)] {
            #expect(refused.problem != nil, "\(refused)")
            #expect(KeyChord(rawValue: refused.rawValue) == nil, "not from the settings either")
        }
    }

    @Test func theOthersCanBeUsedAndAreRemembered() {
        for chord in KeyChord.suggestions + [KeyChord(flags: fn), KeyChord(flags: option | leftOption), KeyChord(flags: control | option),
                                             optionSpace, KeyChord(flags: command | shift, key: 2), KeyChord(flags: 0, key: 96)] {
            #expect(chord.problem == nil, "\(chord)")
            #expect(KeyChord(rawValue: chord.rawValue) == chord)
        }
        #expect(Set(KeyChord.suggestions).count == 3)
    }

    @Test(arguments: ["", "zz", "80000+", "80000+x", "80000+49+1", "shiftFn"]) func brokenSettingsAreRefused(value: String) {
        #expect(KeyChord(rawValue: value) == nil)
    }

    @Test func modifiersAreNamed() {
        #expect(KeyChord.shiftFn.modifierNames == ["Shift", "fn"])
        #expect(KeyChord.rightOption.modifierNames == ["Right Option"])
        #expect(KeyChord(flags: option | leftOption).modifierNames == ["Left Option"])
        #expect(KeyChord(flags: command | control | leftOption, key: space).modifierNames == ["Control", "Command"])
    }

    // MARK: Recording one

    func recorded(_ raw: [RawKey]) -> KeyChord? {
        var recorder = KeyChordRecorder()
        raw.forEach { recorder.read($0) }
        return recorder.chord
    }

    @Test func modifiersAreRecordedAtTheirMost() {
        #expect(recorded([.modifiers(flags: shift | 0x2), .modifiers(flags: shift | fn | 0x2), .modifiers(flags: fn), .modifiers(flags: 0)]) == .shiftFn)
        #expect(recorded([.modifiers(flags: option | rightOption), .modifiers(flags: 0)]) == .rightOption)
    }

    @Test func aKeyIsRecordedWithItsModifiers() {
        #expect(recorded([.modifiers(flags: option | leftOption), .key(code: space), .key(code: space, isRepeat: true), .keyUp(code: space), .modifiers(flags: 0)]) == optionSpace)
        #expect(recorded([.key(code: 96), .keyUp(code: 96)]) == KeyChord(flags: 0, key: 96))
    }

    @Test func pressingAnotherReplacesIt() {
        #expect(recorded([.modifiers(flags: shift | fn), .modifiers(flags: 0), .modifiers(flags: command | rightCommand), .modifiers(flags: 0)]) == .rightCommand)
        #expect(recorded([.modifiers(flags: option), .key(code: space), .keyUp(code: space), .modifiers(flags: 0), .modifiers(flags: command | rightCommand)]) == .rightCommand)
    }
}
