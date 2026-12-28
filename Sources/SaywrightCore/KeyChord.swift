import Foundation

/// What the User holds to dictate: modifiers alone, which type nothing, or modifiers with a key.
public struct KeyChord: Hashable, Sendable {
    /// The event flags that must be set. A single modifier also has the bit that tells left from right.
    public let required: UInt64
    /// The key code of the key held with them, if any.
    public let key: Int64?

    public init(flags: UInt64, key: Int64? = nil) {
        let modifiers = flags & ModifierFlag.all
        self.key = key
        required = key == nil && modifiers.nonzeroBitCount == 1 ? modifiers | flags & ModifierFlag.sides : modifiers
    }

    public static let shiftFn = KeyChord(flags: ModifierFlag.shift | ModifierFlag.fn)
    public static let controlFn = KeyChord(flags: ModifierFlag.control | ModifierFlag.fn)
    public static let rightOption = KeyChord(flags: ModifierFlag.option | ModifierFlag.rightOption)
    public static let rightCommand = KeyChord(flags: ModifierFlag.command | ModifierFlag.rightCommand)
    public static let suggestions = [shiftFn, controlFn, rightOption, rightCommand]

    /// Why it cannot be used, in words for the User. Nil when it can.
    public var problem: String? {
        let modifiers = required & ModifierFlag.all
        guard let key else {
            let isOnTheLeft = required & (ModifierFlag.leftCommand | ModifierFlag.leftControl) != 0
            if modifiers == 0 { return "Press a key" }
            if modifiers == ModifierFlag.shift { return "Shift alone is needed for typing" }
            return isOnTheLeft ? "This one is in too many shortcuts. Add another key" : nil
        }
        if key == KeyCode.escape || key == KeyCode.tab { return "Esc and Tab already do something while you dictate" }
        if KeyCode.functionKeys.contains(key) { return nil }
        // ⌘C, ⌃C and the like, and what typing needs.
        return [0, ModifierFlag.shift, ModifierFlag.command, ModifierFlag.control].contains(modifiers)
            ? "Apps already use this one. Add another modifier, such as Option" : nil
    }

    /// The names of its modifiers, in the order macOS writes them.
    public var modifierNames: [String] {
        let isRight = required & (ModifierFlag.rightOption | ModifierFlag.rightCommand | ModifierFlag.rightControl | ModifierFlag.rightShift) != 0
        let isLeft = required & ModifierFlag.sides != 0 && !isRight
        let side = isRight ? "Right " : isLeft ? "Left " : ""
        return [(ModifierFlag.control, "Control"), (ModifierFlag.option, "Option"), (ModifierFlag.shift, "Shift"),
                (ModifierFlag.command, "Command"), (ModifierFlag.fn, "fn")]
            .filter { required & $0.0 != 0 }.map { side + $0.1 }
    }
}

/// How it is kept in the settings.
extension KeyChord: RawRepresentable {
    public var rawValue: String { String(required, radix: 16) + (key.map { "+\($0)" } ?? "") }

    public init?(rawValue: String) {
        let parts = rawValue.split(separator: "+", omittingEmptySubsequences: false)
        guard let flags = UInt64(parts[0], radix: 16), parts.count <= 2 else { return nil }
        let key = parts.count == 2 ? Int64(parts[1]) : nil
        guard parts.count == 1 || key != nil else { return nil }
        self.init(flags: flags, key: key)
        guard problem == nil else { return nil }
    }
}

/// Finds the shortcut that the User is pressing, for the settings.
public struct KeyChordRecorder: Sendable {
    /// The last one pressed. It stays after the keys are released.
    public private(set) var chord: KeyChord?
    /// The modifiers that are down.
    private var held: UInt64 = 0
    /// What has been pressed since no key was down.
    private var hasKey = false
    private var most = 0

    public init() {}

    public mutating func read(_ raw: RawKey) {
        switch raw {
        case .key(_, isRepeat: true), .keyUp: break
        case .key(let code, isRepeat: false):
            chord = KeyChord(flags: held, key: code)
            hasKey = true
        case .modifiers(let flags):
            held = flags & ModifierFlag.all
            // Fingers do not come up together, so what is left on the way up is not another shortcut.
            if held == 0 { (hasKey, most) = (false, 0) }
            guard !hasKey, held.nonzeroBitCount > most else { return }
            most = held.nonzeroBitCount
            chord = KeyChord(flags: flags)
        }
    }
}

enum KeyCode {
    static let escape: Int64 = 53
    static let tab: Int64 = 48
    static let v: Int64 = 9
    static let enter: Set<Int64> = [36, 76]
    /// F1 to F20. Nothing is typed with them.
    static let functionKeys: Set<Int64> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
}

private enum ModifierFlag {
    static let shift: UInt64 = 0x20000
    static let control: UInt64 = 0x40000
    static let option: UInt64 = 0x80000
    static let command: UInt64 = 0x100000
    static let fn: UInt64 = 0x800000
    static let all = shift | control | option | command | fn

    // Left and right are only told apart by the low bits.
    static let leftControl: UInt64 = 0x1
    static let leftShift: UInt64 = 0x2
    static let rightShift: UInt64 = 0x4
    static let leftCommand: UInt64 = 0x8
    static let rightCommand: UInt64 = 0x10
    static let leftOption: UInt64 = 0x20
    static let rightOption: UInt64 = 0x40
    static let rightControl: UInt64 = 0x2000
    static let sides = leftControl | leftShift | rightShift | leftCommand | rightCommand | leftOption | rightOption | rightControl
}

/// A keyboard event as macOS reports it (the raw `CGEventFlags` or the key code).
public enum RawKey: Equatable, Sendable {
    case modifiers(flags: UInt64)
    case key(code: Int64, isRepeat: Bool = false)
    case keyUp(code: Int64)
}

/// Turns keyboard events into what they mean for a Dictation.
public struct KeyChordDetector: Sendable {
    private let chord: KeyChord
    private var isDown = false
    /// The modifiers that are down.
    private var held: UInt64 = 0

    public init(chord: KeyChord) { self.chord = chord }

    public mutating func read(_ raw: RawKey) -> KeyEvent? {
        switch raw {
        case .keyUp(let code):
            guard isDown, code == chord.key else { return nil }
            isDown = false
            return .up
        case .key(let code, _):
            if code == chord.key, held == chord.required {
                isDown = true
                return .down
            }
            // With any modifier besides the held Dictation key they are other shortcuts, such as ⌘Tab and Shift+Tab.
            let isAlone = held & (isDown ? ~chord.required : ~0) == 0
            switch code {
            case KeyCode.escape where isAlone: return .escape
            case KeyCode.tab where isAlone: return .switchMode
            case KeyCode.v where isDown && isAlone: return .insertLast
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
            guard chord.key == nil, pressed, !hasExtra, !hadExtra else { return nil }
            isDown = true
            return .down
        }
    }

    /// The modifiers that are down now, after events may have been lost. Only a missed release is reported:
    /// a Dictation must not start late. Which side a key is on is not looked at, because `flags` may not tell.
    mutating func catchUp(flags: UInt64, isKeyDown: Bool) -> KeyEvent? {
        held = flags & ModifierFlag.all
        let needed = chord.required & ModifierFlag.all
        guard isDown, held & needed != needed || !isKeyDown else { return nil }
        isDown = false
        return .up
    }
}
