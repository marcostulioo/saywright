import Foundation

/// Decides which key presses reach the focused app.
@MainActor public final class KeyFilter {
    /// Returns whether the key press must be kept from the focused app.
    public var onEvent: (KeyEvent, TimeInterval) -> Bool = { _, _ in false }
    public var chord: KeyChord { didSet { detector = KeyChordDetector(chord: chord) } }
    private var detector: KeyChordDetector
    /// While it is set, the User is choosing another shortcut, and no key does its usual job.
    public var onRecording: ((RawKey) -> Void)? {
        didSet {
            detector = KeyChordDetector(chord: chord)
            areModifiersDown = false
        }
    }
    /// Keys kept from the app that are still down.
    private var kept: Set<Int64> = []
    /// Only followed while recording a shortcut.
    private var areModifiersDown = false

    public init(chord: KeyChord) {
        self.chord = chord
        detector = KeyChordDetector(chord: chord)
    }

    public func read(_ raw: RawKey, at time: TimeInterval) -> Bool {
        if let onRecording { return record(raw, onRecording) }
        switch raw {
        case .key(let code, isRepeat: true):
            // Holding a key is one press. What happened to its first event happens to the rest.
            return kept.contains(code)
        case .keyUp(let code):
            if let event = detector.read(raw) { _ = onEvent(event, time) }
            return kept.remove(code) != nil
        case .key(let code, isRepeat: false):
            let event = detector.read(raw)
            // The Dictation key itself never reaches the app, even when there is nothing to start.
            let isKept = event.map { onEvent($0, time) || $0 == .down } ?? false
            if isKept { kept.insert(code) } else { kept.remove(code) }
            return isKept
        case .modifiers:
            return detector.read(raw).map { onEvent($0, time) } ?? false
        }
    }

    /// The dialog that asks for the shortcut still needs Return and Esc, to save and to cancel.
    private func record(_ raw: RawKey, _ onRecording: (RawKey) -> Void) -> Bool {
        switch raw {
        case .modifiers(let flags): areModifiersDown = KeyChord(flags: flags).required != 0
        case .key(let code, isRepeat: true): return kept.contains(code)
        case .keyUp(let code): return kept.remove(code) != nil
        case .key(let code, isRepeat: false):
            if !areModifiersDown, code == KeyCode.escape || KeyCode.enter.contains(code) { return false }
            kept.insert(code)
        }
        onRecording(raw)
        if case .modifiers = raw { return false }
        return true
    }

    /// Call after events may have been lost, with the modifiers that are down now and whether the chord's key is.
    public func catchUp(flags: UInt64, isKeyDown: Bool = true, at time: TimeInterval) {
        kept = isKeyDown ? kept.filter { $0 == chord.key } : []
        if let event = detector.catchUp(flags: flags, isKeyDown: chord.key == nil || isKeyDown) { _ = onEvent(event, time) }
    }
}
