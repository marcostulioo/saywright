import ApplicationServices
import SaywrightCore

/// Watches the keyboard through an event tap. It must be an active one, because Esc has to be
/// kept from the terminal during a Dictation; that needs the Accessibility permission.
@MainActor final class KeyListener {
    /// Returns whether the key press must be kept from the focused app.
    var onEvent: (KeyEvent, TimeInterval) -> Bool = { _, _ in false }
    var chord: KeyChord { didSet { detector = KeyChordDetector(chord: chord) } }
    private var detector: KeyChordDetector
    private var tap: CFMachPort?

    init(chord: KeyChord) {
        self.chord = chord
        detector = KeyChordDetector(chord: chord)
    }

    var isRunning: Bool { tap != nil }

    /// Returns false while the Accessibility permission is missing.
    func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        // The tap runs on the main run loop, so the callback is always on the main actor.
        let callback: CGEventTapCallBack = { _, type, event, context in
            let listener = Unmanaged<KeyListener>.fromOpaque(context!).takeUnretainedValue()
            let raw: RawKey? = switch type {
            case .flagsChanged: .modifiers(flags: event.flags.rawValue)
            case .keyDown: .key(code: event.getIntegerValueField(.keyboardEventKeycode))
            default: nil
            }
            let time = TimeInterval(event.timestamp) / 1_000_000_000
            let consumed = MainActor.assumeIsolated { listener.read(raw, at: time) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        tap = port
        return true
    }

    /// `raw` is nil when macOS turned the tap off, which it does when a callback was slow.
    private func read(_ raw: RawKey?, at time: TimeInterval) -> Bool {
        guard let raw else {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let event = detector.read(raw) else { return false }
        return onEvent(event, time)
    }
}
