/// Claude Code collapses a paste over 800 characters or three lines, and Codex one over 1,000
/// characters. This stays below both.
private let partLimit = 700

/// Splits text so that a CLI shows it instead of collapsing it into "[Pasted text]": one line per
/// part, each starting with the line breaks before it, so no part is only a line break.
/// Expects at most one blank line in a row.
func terminalParts(of text: String) -> [String] {
    var parts: [String] = []
    var breaks = ""
    for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        if index > 0 { breaks += "\n" }
        guard !line.isEmpty else { continue }
        var pieces = pieces(of: line)
        pieces[0] = breaks + pieces[0]
        parts += pieces
        breaks = ""
    }
    return parts
}

/// Cuts a long line after a space where it can, and never inside a character.
private func pieces(of line: Substring) -> [String] {
    var pieces: [String] = []
    var rest = line
    while rest.utf16.count > partLimit {
        var end = rest.startIndex
        var afterSpace: Substring.Index?
        var length = 0
        while end < rest.endIndex {
            let character = rest[end]
            length += character.utf16.count
            if length > partLimit, end > rest.startIndex { break }
            end = rest.index(after: end)
            if character == " " { afterSpace = end }
        }
        let cut = afterSpace ?? end
        pieces.append(String(rest[..<cut]))
        rest = rest[cut...]
    }
    if !rest.isEmpty { pieces.append(String(rest)) }
    return pieces
}
