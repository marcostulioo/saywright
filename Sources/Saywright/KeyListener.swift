import ApplicationServices
import SaywrightCore

/// Watches the keyboard through an event tap. It must be an active one, because Esc has to be
/// kept from the terminal during a Dictation; that needs the Accessibility permission.
@MainActor final class KeyListener {
    /// Marks the key presses that Saywright makes itself.
    nonisolated static let ownEvent: Int64 = 0x5341_5957
    let filter: KeyFilter
    /// It no longer hears the keyboard, so nothing the User presses can end a recording.
    var onLost: () -> Void = {}
    private var tap: CFMachPort?

    init(chord: KeyChord, promptChord: KeyChord) { filter = KeyFilter(chord: chord, promptChord: promptChord) }

    /// The permission can be taken away at any time, which leaves a tap that hears nothing.
    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } == true && AXIsProcessTrusted() }

    /// Starts listening unless it already is. Returns false while the Accessibility permission is missing.
    @discardableResult func start() -> Bool {
        if isRunning { return true }
        guard let tap else { return listen() }
        CFMachPortInvalidate(tap)
        self.tap = nil
        catchUp()
        let isListening = listen()
        if !isListening { onLost() }
        return isListening
    }

    private func listen() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        // The tap runs on the main run loop, so the callback is always on the main actor.
        let callback: CGEventTapCallBack = { _, type, event, context in
            // Our own ⌘V is not the User's V, which may still be held down.
            if event.getIntegerValueField(.eventSourceUserData) == KeyListener.ownEvent { return Unmanaged.passUnretained(event) }
            let listener = Unmanaged<KeyListener>.fromOpaque(context!).takeUnretainedValue()
            let raw: RawKey? = switch type {
            case .flagsChanged: .modifiers(flags: event.flags.rawValue)
            case .keyDown: .key(code: event.getIntegerValueField(.keyboardEventKeycode),
                                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
            case .keyUp: .keyUp(code: event.getIntegerValueField(.keyboardEventKeycode))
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
            catchUp()
            return false
        }
        return filter.read(raw, at: time)
    }

    /// Without this, a release lost while the tap was off would leave the microphone on.
    private func catchUp() {
        // The hardware's state, since the session never gets the key that is kept from the apps.
        filter.catchUp(flags: CGEventSource.flagsState(.combinedSessionState).rawValue,
                       isKeyDown: { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }, at: ProcessInfo.processInfo.systemUptime)
    }
}
