import AppKit
import Carbon.OpenScripting
import SaywrightCore

/// Inserts into whatever is focused: Ghostty through its automation API, anything else by pasting.
@MainActor final class FocusedApp: Target {
    private static let ghostty = "com.mitchellh.ghostty"
    private let terminal = GhosttyScript()
    private let clipboard = ClipboardPaste()

    func focus() throws -> Focus? {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return nil }
        guard id == Self.ghostty else { return Focus(id: id, kind: .app) }
        let (terminalID, folder) = try terminal.focused()
        return Focus(id: terminalID, kind: .terminal, folder: folder.isEmpty ? nil : URL(filePath: folder))
    }

    func insert(_ part: String, into focus: Focus) async throws {
        switch focus.kind {
        case .terminal: try terminal.send(part, to: focus.id)
        case .app: try await clipboard.paste(part)
        }
    }
}

/// Ghostty's AppleScript API, called in-process: starting `osascript` per line took over 100 ms each.
@MainActor private final class GhosttyScript {
    private let script = NSAppleScript(source: """
        on focusedterminal()
            tell application id "com.mitchellh.ghostty"
                set t to focused terminal of selected tab of front window
                return {id of t, working directory of t}
            end tell
        end focusedterminal
        on sendtext(theid, thetext)
            tell application id "com.mitchellh.ghostty" to input text thetext to (first terminal whose id is theid)
        end sendtext
        """)

    func focused() throws -> (id: String, folder: String) {
        let result = try call("focusedterminal", [])
        guard let id = result.atIndex(1)?.stringValue else { throw UserError("No Ghostty terminal is focused") }
        return (id, result.atIndex(2)?.stringValue ?? "")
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
            let notPermitted = failure?[NSAppleScript.errorNumber] as? Int == Int(errAEEventNotPermitted)
            throw UserError(notPermitted ? "Allow Saywright to control Ghostty in System Settings" : "Ghostty did not take the text")
        }
        return result
    }
}

/// Pastes with ⌘V and puts back what the User had copied.
@MainActor final class ClipboardPaste {
    private static let vKeyCode: CGKeyCode = 9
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
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: vKeyCode, keyDown: isDown) else {
                throw UserError("Could not paste")
            }
            event.flags = .maskCommand
            event.post(tap: .cghidEventTap)
        }
    }
}
