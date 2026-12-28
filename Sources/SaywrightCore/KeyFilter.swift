import Foundation

/// Decides which key presses reach the focused app.
@MainActor public final class KeyFilter {
    /// Returns whether the key press must be kept from the focused app.
    public var onEvent: (KeyEvent, TimeInterval) -> Bool = { _, _ in false }
    /// The key for plain speech.
    public var chord: KeyChord { didSet { reset() } }
    /// The key for prompts.
    public var promptChord: KeyChord? { didSet { reset() } }
    private var detectors: [KeyChordDetector] = []
    /// The one of `detectors` whose key is held, and since when.
    private var active: (index: Int, since: TimeInterval)?
    /// While it is set, the User is choosing another shortcut, and no key does its usual job.
    public var onRecording: ((RawKey) -> Void)? {
        didSet {
            reset()
            areModifiersDown = false
        }
    }
    /// Whether the keys are meant for the dialog that records. Behind another app it must not take them.
    public var mayRecord: () -> Bool = { true }
    /// Keys kept from the app that are still down.
    private var kept: Set<Int64> = []
    /// Only followed while recording a shortcut.
    private var areModifiersDown = false

    public init(chord: KeyChord, promptChord: KeyChord? = nil) {
        self.chord = chord
        self.promptChord = promptChord
        reset()
    }

    private func reset() {
        detectors = [chord, promptChord].compactMap(\.self).map(KeyChordDetector.init)
        active = nil
    }

    /// What `raw` means. Both keys hear everything, but only the one that is held speaks, or the first if none is.
    private func events(for raw: RawKey, at time: TimeInterval) -> [KeyEvent] {
        let heard = detectors.indices.map { detectors[$0].read(raw) }
        let held = active
        var events: [KeyEvent] = []
        if let held, let event = heard[held.index] {
            events.append(event)
            if event == .up { active = nil }
        }
        // Option may be on the way to Option + Space, which then takes over. Later it is a finger that slipped.
        let mayTakeOver = held.map { time - $0.since < DictationEngine.shortcutLimit } ?? true
        if mayTakeOver, let pressed = heard.indices.first(where: { $0 != held?.index && heard[$0] == .down }) {
            active = (pressed, time)
            events.append(pressed == 0 ? .down : .promptDown)
        } else if held == nil, let event = heard.compactMap(\.self).first, event != .up {
            events.append(event)
        }
        return events
    }

    public func read(_ raw: RawKey, at time: TimeInterval) -> Bool {
        if let onRecording { return record(raw, onRecording) }
        switch raw {
        case .key(let code, isRepeat: true):
            // Holding a key is one press. What happened to its first event happens to the rest.
            return kept.contains(code)
        case .keyUp(let code):
            for event in events(for: raw, at: time) { _ = onEvent(event, time) }
            return kept.remove(code) != nil
        case .key(let code, isRepeat: false):
            // The Dictation key itself never reaches the app, even when there is nothing to start.
            var isKept = false
            for event in events(for: raw, at: time) { isKept = onEvent(event, time) || [.down, .promptDown].contains(event) || isKept }
            if isKept { kept.insert(code) } else { kept.remove(code) }
            return isKept
        case .modifiers:
            for event in events(for: raw, at: time) { _ = onEvent(event, time) }
            return false
        }
    }

    /// The dialog that asks for the shortcut still needs Return and Esc, to save and to cancel.
    private func record(_ raw: RawKey, _ onRecording: (RawKey) -> Void) -> Bool {
        let isForUs = mayRecord()
        switch raw {
        case .modifiers(let flags): areModifiersDown = KeyChord(flags: flags).required != 0
        case .key(let code, isRepeat: true): return kept.contains(code)
        case .keyUp(let code): return kept.remove(code) != nil
        case .key(let code, isRepeat: false):
            if !isForUs || !areModifiersDown && (code == KeyCode.escape || KeyCode.enter.contains(code)) { return false }
            kept.insert(code)
        }
        if isForUs { onRecording(raw) }
        if case .modifiers = raw { return false }
        return true
    }

    /// Call after events may have been lost, with the modifiers that are down now and a way to tell whether a key is.
    public func catchUp(flags: UInt64, isKeyDown: (Int64) -> Bool = { _ in true }, at time: TimeInterval) {
        let chords = [chord, promptChord].compactMap(\.self)
        kept = kept.filter { code in chords.contains { $0.key == code } && isKeyDown(code) }
        for index in detectors.indices {
            let event = detectors[index].catchUp(flags: flags, isKeyDown: chords[index].key.map(isKeyDown) ?? true)
            guard let event, index == active?.index else { continue }
            active = nil
            _ = onEvent(event, time)
        }
    }
}
