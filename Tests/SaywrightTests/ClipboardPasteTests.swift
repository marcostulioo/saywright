import AppKit
import Testing
@testable import Saywright

/// On a pasteboard of its own, so the User's clipboard is never touched.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ClipboardPasteTests {
    let board = NSPasteboard.withUniqueName()

    init() {
        board.clearContents()
        board.setString("password", forType: .string)
    }

    @Test func whatWasCopiedComesBack() async throws {
        var pasted: String?
        try await ClipboardPaste(board: board) { [board] in pasted = board.string(forType: .string) }.paste("olá")
        #expect(pasted == "olá")
        #expect(board.string(forType: .string) == "password")
    }

    /// The app reads the clipboard some time after ⌘V. Restoring sooner would paste what the User had copied.
    @Test func cancelingDoesNotPutTheOldClipboardBackTooSoon() async {
        let paste = ClipboardPaste(board: board) {}
        let pasting = Task { try await paste.paste("olá") }
        while board.string(forType: .string) != "olá" { await Task.yield() }
        pasting.cancel()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(board.string(forType: .string) == "olá")
        _ = await pasting.result
        #expect(board.string(forType: .string) == "password")
    }

    @Test func aSecondPasteDoesNotLoseWhatWasCopied() async throws {
        let paste = ClipboardPaste(board: board) {}
        async let first: Void = paste.paste("um")
        while board.string(forType: .string) != "um" { await Task.yield() }
        try await paste.paste("dois")
        try await first
        #expect(board.string(forType: .string) == "password")
    }
}
