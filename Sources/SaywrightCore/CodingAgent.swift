/// A process that belongs to a terminal.
public struct TerminalProcess: Equatable, Sendable {
    /// The device of its terminal, which tells terminals apart.
    public let terminal: Int32
    public let name: String
    /// Its working directory, if it may be read.
    public let folder: String?
    /// Whether it is what the User sees and types into.
    public let isForeground: Bool

    public init(terminal: Int32, name: String, folder: String?, isForeground: Bool) {
        self.terminal = terminal
        self.name = name
        self.folder = folder
        self.isForeground = isForeground
    }
}

private let agents: Set = ["claude", "codex"]

/// Whether the focused terminal shows Claude Code or Codex. The terminal is only known by its folder and title,
/// so the answer is no when in doubt: a line break sent to another program can run a command.
public func isCodingAgent(in folder: String, title: String, among processes: [TerminalProcess]) -> Bool {
    let terminals = Dictionary(grouping: processes, by: \.terminal).values.filter { $0.contains { $0.folder == folder } }
    let withAgent = terminals.filter { $0.contains { $0.isForeground && agents.contains($0.name) } }
    if withAgent.isEmpty { return false }
    return withAgent.count == terminals.count || title.hasStatusMark
}

/// Whether every one of the terminals shows Claude Code or Codex, for when it is not known which is focused.
public func areAllCodingAgents(_ processes: [TerminalProcess]) -> Bool {
    let terminals = Dictionary(grouping: processes, by: \.terminal).values
    return !terminals.isEmpty && terminals.allSatisfy { $0.contains { $0.isForeground && agents.contains($0.name) } }
}

private extension String {
    /// Claude Code starts its title with a star, or with something that spins while it works.
    var hasStatusMark: Bool {
        guard let mark = unicodeScalars.first else { return false }
        return "✳✶✻✽✢◐◓◑◒".unicodeScalars.contains(mark) || (0x2800...0x28FF).contains(mark.value)
    }
}
