import Testing
@testable import SaywrightCore

struct TerminalPartsTests {
    static let texts = [
        "curto",
        "Objetivo: um\n\nContexto:\n- dois\n- três\n\nRestrições: quatro",
        String(repeating: "palavra ", count: 300) + "fim",
        String(repeating: "x", count: 2000),
        "é 👩‍💻 ação\n" + String(repeating: "👩‍💻", count: 900),
    ]

    @Test(arguments: texts) func thePartsAddUpToTheText(text: String) {
        #expect(terminalParts(of: text).joined() == text)
    }

    /// Claude Code collapses a paste over 800 characters or three lines.
    @Test(arguments: texts) func noPartIsLongEnoughToCollapse(text: String) {
        for part in terminalParts(of: text) {
            #expect(part.utf16.count <= 800)
            #expect(part.split(separator: "\n", omittingEmptySubsequences: false).count <= 3)
        }
    }

    /// A paste of nothing but a line break could be taken for Enter.
    @Test(arguments: texts) func noPartIsOnlyLineBreaks(text: String) {
        #expect(terminalParts(of: text).allSatisfy { $0.contains { !$0.isNewline } })
    }

    @Test func aLongLineBreaksBetweenWords() {
        let parts = terminalParts(of: String(repeating: "palavra ", count: 300) + "fim")
        #expect(parts.dropLast().allSatisfy { $0.hasSuffix(" ") })
    }
}
