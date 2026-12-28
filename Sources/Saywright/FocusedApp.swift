import AppKit
import Carbon
import SaywrightCore

/// Inserts into Ghostty through its automation API, which works behind other apps too, and into anything else by pasting.
@MainActor final class FocusedApp: Target {
    nonisolated static let ghostty = "com.mitchellh.ghostty"
    private let frontmost: () -> (id: String, process: pid_t)?
    private let processOf: (String) -> pid_t?
    private let bringToFront: (String) -> Void
    private let terminal: any TerminalControl
    private let processes: (pid_t) -> [TerminalProcess]
    private let paste: (String) async throws -> Void

    init(frontmost: @escaping () -> (id: String, process: pid_t)?, processOf: @escaping (String) -> pid_t?,
         bringToFront: @escaping (String) -> Void, terminal: any TerminalControl,
         processes: @escaping (pid_t) -> [TerminalProcess], paste: @escaping (String) async throws -> Void) {
        self.frontmost = frontmost
        self.processOf = processOf
        self.bringToFront = bringToFront
        self.terminal = terminal
        self.processes = processes
        self.paste = paste
    }

    convenience init() {
        let clipboard = ClipboardPaste()
        self.init(frontmost: {
            NSWorkspace.shared.frontmostApplication.map { ($0.targetID, $0.processIdentifier) }
        }, processOf: { id in
            NSWorkspace.shared.runningApplications.first { $0.targetID == id }?.processIdentifier
        }, bringToFront: { id in
            guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.targetID == id }) else { return }
            // macOS may ignore `activate` from an app that is not active itself; the Accessibility permission allows this.
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            app.activate()
        }, terminal: GhosttyScript(), processes: terminalProcesses, paste: clipboard.paste)
    }

    func focus() throws -> Focus? {
        guard let app = frontmost() else { return nil }
        guard app.id == Self.ghostty else { return Focus(id: app.id, kind: .app) }
        do {
            let focused = try terminal.focused()
            return describe(focused.id, folder: focused.folder, title: focused.title, in: app.process)
        } catch let failure as ScriptFailure {
            if let error = failure.userError { throw error }
            // An old Ghostty, or one with its automation turned off, can still be pasted into.
            return Focus(id: app.id, kind: .terminal)
        }
    }

    private func describe(_ id: String, folder: String, title: String, in process: pid_t) -> Focus {
        let isAgent = isCodingAgent(in: realPath(folder), title: title, among: processes(process))
        return Focus(id: id, kind: isAgent ? .agent : .terminal, folder: folder.isEmpty ? nil : URL(filePath: folder))
    }

    func refreshed(_ focus: Focus) throws -> Focus? {
        guard focus.kind != .app, focus.id != Self.ghostty else { return processOf(focus.id) == nil ? nil : focus }
        guard let process = processOf(Self.ghostty) else { return nil }
        do {
            let now = try terminal.terminal(focus.id)
            return describe(focus.id, folder: now.folder, title: now.title, in: process)
        } catch let failure as ScriptFailure {
            if failure.isMissing { return nil }
            throw failure.userError ?? UserError("Ghostty did not answer")
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Pastes only into the app the text is for: in another one it would be lost, or worse, sent.
    private func paste(_ text: String, into id: String) async throws {
        if frontmost()?.id != id {
            bringToFront(id)
            for _ in 0..<50 where frontmost()?.id != id { try await Task.sleep(for: .milliseconds(20)) }
            guard frontmost()?.id == id else { throw UserError("Another app is in front") }
        }
        try await paste(text)
    }

    func insert(_ part: String, into focus: Focus) async throws {
        guard focus.kind != .app, focus.id != Self.ghostty else { return try await paste(part, into: focus.id) }
        do {
            try terminal.send(part, to: focus.id)
        } catch let failure as ScriptFailure {
            throw failure.userError ?? UserError("Ghostty did not take the text")
        }
    }
}

@MainActor protocol TerminalControl {
    func focused() throws -> (id: String, folder: String, title: String)
    func terminal(_ id: String) throws -> (folder: String, title: String)
    func send(_ text: String, to id: String) throws
}

private extension NSRunningApplication {
    /// A program started from a plain file has no bundle identifier.
    var targetID: String { bundleIdentifier ?? "process \(processIdentifier)" }
}

struct ScriptFailure: Error {
    let code: Int?

    /// The terminal was closed.
    var isMissing: Bool { code == Int(errAENoSuchObject) || code == Int(errAEIllegalIndex) }

    /// What only the User can solve. Nil when pasting may still work.
    var userError: UserError? {
        switch code {
        case Int(errAEEventNotPermitted): UserError("Allow Saywright to control Ghostty in System Settings")
        case Int(errAETimeout): UserError("Ghostty is not responding")
        default: nil
        }
    }
}

/// Ghostty's AppleScript API, called in-process: starting `osascript` per line took over 100 ms each.
/// It answers in milliseconds. The limit is for when it hangs, because the keyboard waits meanwhile.
@MainActor private final class GhosttyScript: TerminalControl {
    private let script = NSAppleScript(source: """
        on focusedterminal()
            with timeout of 1 second
                tell application id "\(FocusedApp.ghostty)"
                    set t to focused terminal of selected tab of front window
                    return {id of t, working directory of t, name of t}
                end tell
            end timeout
        end focusedterminal
        on terminalwith(theid)
            with timeout of 1 second
                tell application id "\(FocusedApp.ghostty)"
                    set t to first terminal whose id is theid
                    return {working directory of t, name of t}
                end tell
            end timeout
        end terminalwith
        on sendtext(theid, thetext)
            with timeout of 1 second
                tell application id "\(FocusedApp.ghostty)" to input text thetext to (first terminal whose id is theid)
            end timeout
        end sendtext
        """)

    func focused() throws -> (id: String, folder: String, title: String) {
        let result = try call("focusedterminal", [])
        guard let id = result.atIndex(1)?.stringValue else { throw ScriptFailure(code: nil) }
        return (id, result.atIndex(2)?.stringValue ?? "", result.atIndex(3)?.stringValue ?? "")
    }

    func terminal(_ id: String) throws -> (folder: String, title: String) {
        let result = try call("terminalwith", [id])
        return (result.atIndex(1)?.stringValue ?? "", result.atIndex(2)?.stringValue ?? "")
    }

    func send(_ text: String, to id: String) throws {
        _ = try call("sendtext", [id, text])
    }

    private func call(_ handler: String, _ arguments: [String]) throws -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for (index, argument) in arguments.enumerated() { list.insert(NSAppleEventDescriptor(string: argument), at: index + 1) }
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
                                           targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setDescriptor(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        event.setDescriptor(list, forKeyword: keyDirectObject)
        var failure: NSDictionary?
        guard let result = script?.executeAppleEvent(event, error: &failure), failure == nil else {
            throw ScriptFailure(code: failure?[NSAppleScript.errorNumber] as? Int)
        }
        return result
    }
}

/// Asks for the permission to control Ghostty before it is needed. The dialog waits for an answer, and during
/// a Dictation the keyboard would wait with it.
nonisolated func askToControlGhostty() async {
    guard var ghostty = NSAppleEventDescriptor(bundleIdentifier: FocusedApp.ghostty).aeDesc?.pointee else { return }
    _ = AEDeterminePermissionToAutomateTarget(&ghostty, typeWildCard, typeWildCard, true)
}

/// Pastes with ⌘V and puts back what the User had copied.
@MainActor final class ClipboardPaste {
    /// Clipboard managers such as Maccy skip what is marked with this.
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let board: NSPasteboard
    private var restoring: Task<Void, Never>?
    private let pressPaste: @MainActor () throws -> Void

    init(board: NSPasteboard = .general, pressPaste: @escaping @MainActor () throws -> Void = ClipboardPaste.pressCommandV) {
        self.board = board
        self.pressPaste = pressPaste
    }

    func paste(_ text: String) async throws {
        await restoring?.value // or our own text would be taken for what the User had copied
        let saved = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.clearContents()
        board.setString(text, forType: .string)
        board.setData(Data(), forType: Self.transient)
        let ours = board.changeCount
        let result = Result { try pressPaste() }
        // The app reads the clipboard some time after the key press, and nothing says when. The wait is a task of
        // its own, so that canceling the Dictation does not cut it short and paste what the User had copied.
        let restoring = Task { [board] in
            try? await Task.sleep(for: .milliseconds(300))
            // Something else was copied meanwhile: that one stays.
            guard board.changeCount == ours else { return }
            board.clearContents()
            board.writeObjects(saved)
        }
        self.restoring = restoring
        await restoring.value
        try result.get()
    }

    private static func pressCommandV() throws {
        for event in try commandV() { event.post(tap: .cghidEventTap) }
    }

    static func commandV() throws -> [CGEvent] {
        let code = keyCode(typing: "v", in: currentKeyboardLayout()) ?? CGKeyCode(kVK_ANSI_V)
        return try [true, false].map { isDown in
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { throw UserError("Could not paste") }
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: KeyListener.ownEvent)
            return event
        }
    }
}
