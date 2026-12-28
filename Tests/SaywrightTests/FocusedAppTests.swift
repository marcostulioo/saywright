import Carbon
import Foundation
import SaywrightCore
import Testing
@testable import Saywright

@MainActor struct FocusedAppTests {
    final class FakeTerminal: TerminalControl {
        var failure: ScriptFailure?
        var folder = "/shop"
        var sent: [String] = []
        func focused() throws -> (id: String, folder: String, title: String) {
            if let failure { throw failure }
            return ("t1", folder, "shop")
        }
        func send(_ text: String, to id: String) throws {
            if let failure { throw failure }
            sent.append(text)
        }
    }
    final class Pasted { var all: [String] = [] }
    let terminal = FakeTerminal()
    let pasted = Pasted()

    func app(_ id: String = FocusedApp.ghostty, running program: String = "claude") -> FocusedApp {
        FocusedApp(frontmost: { (id, 1) }, terminal: terminal,
                   processes: { _ in [TerminalProcess(terminal: 1, name: program, folder: "/shop", isForeground: true)] },
                   paste: { [pasted] in pasted.all.append($0) })
    }

    @Test func anAgentInGhosttyIsTyped() async throws {
        let focus = try #require(try app().focus())
        #expect(focus == Focus(id: "t1", kind: .agent, folder: URL(filePath: "/shop")))
        try await app().insert("olá", into: focus)
        #expect(terminal.sent == ["olá"])
        #expect(pasted.all.isEmpty)
    }

    @Test func anotherProgramInGhosttyIsNotTakenForAnAgent() throws {
        #expect(try app(running: "ssh").focus()?.kind == .terminal)
    }

    @Test func otherAppsArePastedInto() async throws {
        let focus = try #require(try app("com.apple.Notes").focus())
        #expect(focus == Focus(id: "com.apple.Notes", kind: .app))
        try await app("com.apple.Notes").insert("olá", into: focus)
        #expect(pasted.all == ["olá"])
    }

    /// Before 1.3 Ghostty had no automation, and it can be turned off.
    @Test(arguments: [nil, Int(errAEEventNotHandled), Int(errAENoSuchObject)]) func withoutAutomationGhosttyIsPastedInto(code: Int?) async throws {
        terminal.failure = ScriptFailure(code: code)
        let focus = try #require(try app().focus())
        #expect(focus.kind == .terminal, "what runs in it is not known, so it gets no line breaks")
        try await app().insert("olá", into: focus)
        #expect(pasted.all == ["olá"])
    }

    @Test(arguments: [(Int(errAEEventNotPermitted), "Allow Saywright to control Ghostty in System Settings"), (Int(errAETimeout), "Ghostty is not responding")])
    func whatTheUserMustSolveIsSaid(code: Int, message: String) {
        terminal.failure = ScriptFailure(code: code)
        #expect(throws: UserError(message)) { try app().focus() }
    }
}

@MainActor struct PasteKeyTests {
    func layout(_ name: String) throws -> Data {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.\(name)"] as CFDictionary
        let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        return try #require(sources?.first.flatMap(keyboardLayout))
    }

    /// The last one is Dvorak that becomes QWERTY while ⌘ is held.
    @Test(arguments: [("US", 9), ("Brazilian-ABNT2", 9), ("Dvorak", 47), ("DVORAK-QWERTYCMD", 9)])
    func theKeyDependsOnTheLayout(name: String, code: CGKeyCode) throws {
        #expect(keyCode(typing: "v", in: try layout(name)) == code)
    }

    @Test func keysHaveTheNamesOfTheLayout() throws {
        #expect(keyName(9, in: try layout("US")) == "V")
        #expect(keyName(47, in: try layout("Dvorak")) == "V")
        #expect(keyName(49, in: try layout("US")) == "Space")
        #expect(keyName(96, in: nil) == "F5")
        #expect(keyName(127, in: try layout("US")) == "Key 127")
        #expect(KeyChord.shiftFn.title == "Shift + fn")
        #expect(KeyChord(flags: 0x80000, key: 49).title == "Option + Space")
    }

    @Test func ourOwnKeyPressesAreMarked() throws {
        let events = try ClipboardPaste.commandV()
        #expect(events.map(\.type) == [.keyDown, .keyUp])
        #expect(events.allSatisfy { $0.flags == .maskCommand && $0.getIntegerValueField(.eventSourceUserData) == KeyListener.ownEvent })
    }
}

struct TerminalProcessesTests {
    @Test func symbolicLinksAreResolved() { #expect(realPath("/tmp") == "/private/tmp") }
}
