import Foundation

/// Decides which key presses reach the focused app.
@MainActor public final class KeyFilter {
    /// Returns whether the key press must be kept from the focused app.
    public var onEvent: (KeyEvent, TimeInterval) -> Bool = { _, _ in false }
    public var chord: KeyChord { didSet { detector = KeyChordDetector(chord: chord) } }
    private var detector: KeyChordDetector
    /// Keys kept from the app that are still down.
    private var kept: Set<Int64> = []

    public init(chord: KeyChord) {
        self.chord = chord
        detector = KeyChordDetector(chord: chord)
    }

    public func read(_ raw: RawKey, at time: TimeInterval) -> Bool {
        switch raw {
        case .key(let code, isRepeat: true):
            // Holding a key is one press. What happened to its first event happens to the rest.
            return kept.contains(code)
        case .keyUp(let code):
            return kept.remove(code) != nil
        case .key(let code, isRepeat: false):
            let isKept = detector.read(raw).map { onEvent($0, time) } ?? false
            if isKept { kept.insert(code) } else { kept.remove(code) }
            return isKept
        case .modifiers:
            return detector.read(raw).map { onEvent($0, time) } ?? false
        }
    }

    /// Call after events may have been lost, with the modifiers that are down now.
    public func catchUp(flags: UInt64, at time: TimeInterval) {
        kept = []
        if let event = detector.catchUp(flags: flags) { _ = onEvent(event, time) }
    }
}
