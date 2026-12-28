import Testing
@testable import SaywrightCore

/// Ghostty tells the folder and the title of a terminal, but not what runs in it.
struct CodingAgentTests {
    static func shell(_ terminal: Int32, in folder: String, isForeground: Bool = false) -> TerminalProcess {
        TerminalProcess(terminal: terminal, name: "zsh", folder: folder, isForeground: isForeground)
    }
    static func program(_ name: String, _ terminal: Int32) -> TerminalProcess {
        TerminalProcess(terminal: terminal, name: name, folder: nil, isForeground: true)
    }
    let claudeInShop = [shell(1, in: "/shop"), program("claude", 1), program("caffeinate", 1)]

    @Test(arguments: ["claude", "codex"]) func anAgentInTheFolderIsFound(name: String) {
        #expect(isCodingAgent(in: "/shop", title: "shop", among: [Self.shell(1, in: "/shop"), Self.program(name, 1)]))
    }

    @Test(arguments: ["ssh", "bash", "vim", "tmux", "claude-old"]) func otherProgramsAreNot(name: String) {
        #expect(!isCodingAgent(in: "/shop", title: "✳ Fix the login", among: [Self.shell(1, in: "/shop"), Self.program(name, 1)]))
    }

    @Test func aShellAtItsPromptIsNot() {
        #expect(!isCodingAgent(in: "/shop", title: "", among: [Self.shell(1, in: "/shop", isForeground: true)]))
    }

    @Test func anAgentInAnotherFolderDoesNotCount() {
        #expect(!isCodingAgent(in: "/blog", title: "", among: claudeInShop + [Self.shell(2, in: "/blog"), Self.program("ssh", 2)]))
        #expect(!isCodingAgent(in: "/nowhere", title: "✳ Fix", among: claudeInShop))
    }

    @Test func anAgentInTheBackgroundDoesNotCount() {
        let suspended = TerminalProcess(terminal: 1, name: "claude", folder: "/shop", isForeground: false)
        #expect(!isCodingAgent(in: "/shop", title: "", among: [Self.shell(1, in: "/shop", isForeground: true), suspended]))
    }

    /// Two terminals in one folder: only the title can tell them apart.
    @Test func theTitleDecidesWhenAnotherTerminalIsInTheSameFolder() {
        let both = claudeInShop + [Self.shell(2, in: "/shop"), Self.program("ssh", 2)]
        #expect(isCodingAgent(in: "/shop", title: "✳ Fix the login", among: both))
        #expect(isCodingAgent(in: "/shop", title: "◐ Fix the login", among: both))
        #expect(isCodingAgent(in: "/shop", title: "⠂ Fix the login", among: both))
        #expect(!isCodingAgent(in: "/shop", title: "ssh server", among: both))
        #expect(!isCodingAgent(in: "/shop", title: "…/work/shop", among: both))
    }
}
