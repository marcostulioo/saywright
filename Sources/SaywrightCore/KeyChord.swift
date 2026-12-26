import Foundation

/// The keys a Dictation can be started with. All are modifiers, so holding one types nothing.
public enum KeyChord: String, CaseIterable, Sendable {
    case shiftFn, rightOption, rightCommand

    /// The event flags that must all be set. Left and right are only told apart by the low bits.
    var required: UInt64 {
        switch self {
        case .shiftFn: ModifierFlag.shift | ModifierFlag.fn
        case .rightOption: ModifierFlag.option | 0x40
        case .rightCommand: ModifierFlag.command | 0x10
        }
    }
}

private enum ModifierFlag {
    static let shift: UInt64 = 0x20000
    static let control: UInt64 = 0x40000
    static let option: UInt64 = 0x80000
    static let command: UInt64 = 0x100000
    static let fn: UInt64 = 0x800000
    static let all = shift | control | option | command | fn
}

/// A keyboard event as macOS reports it (the raw `CGEventFlags` or the key code).
public enum RawKey: Equatable, Sendable {
    case modifiers(flags: UInt64)
    case key(code: Int64, isRepeat: Bool = false)
    case keyUp(code: Int64)
}

/// Turns keyboard events into what they mean for a Dictation.
public struct KeyChordDetector: Sendable {
    private static let escapeKeyCode: Int64 = 53
    private static let tabKeyCode: Int64 = 48
    private static let vKeyCode: Int64 = 9

    private let chord: KeyChord
    private var isDown = false
    /// The modifiers that are down.
    private var held: UInt64 = 0

    public init(chord: KeyChord) { self.chord = chord }

    public mutating func read(_ raw: RawKey) -> KeyEvent? {
        switch raw {
        case .keyUp: return nil
        case .key(let code, _):
            // With any modifier besides the held Dictation key they are other shortcuts, such as ⌘Tab and Shift+Tab.
            let isAlone = held & (isDown ? ~chord.required : ~0) == 0
            switch code {
            case Self.escapeKeyCode where isAlone: return .escape
            case Self.tabKeyCode where isAlone: return .switchMode
            case Self.vKeyCode where isDown && isAlone: return .insertLast
            default: return .otherKey
            }
        case .modifiers(let flags):
            let pressed = flags & chord.required == chord.required
            let hadExtra = held & ~chord.required != 0
            held = flags & ModifierFlag.all
            let hasExtra = held & ~chord.required != 0
            if isDown {
                if !pressed {
                    isDown = false
                    return .up
                }
                return hasExtra && !hadExtra ? .otherKey : nil
            }
            guard pressed, !hasExtra, !hadExtra else { return nil }
            isDown = true
            return .down
        }
    }

    /// The modifiers that are down now, after events may have been lost. Only a missed release is reported:
    /// a Dictation must not start late. Which side a key is on is not looked at, because `flags` may not tell.
    mutating func catchUp(flags: UInt64) -> KeyEvent? {
        held = flags & ModifierFlag.all
        let needed = chord.required & ModifierFlag.all
        guard isDown, held & needed != needed else { return nil }
        isDown = false
        return .up
    }
}
