import Foundation

/// A text the User keeps, inserted when one of its names is all they say.
public struct Snippet: Equatable, Sendable {
    public let names: [String]
    public let text: String

    public init(names: [String], text: String) {
        self.names = names
        self.text = text
    }
}

/// Reads the snippets file: a line with `[name, another name]`, then the text until the next one.
/// What is above the first name explains the file and is ignored.
public func parseSnippets(_ text: String) -> [Snippet] {
    var found: [(names: [String], lines: [Substring])] = []
    for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
        if let name = line.wholeMatch(of: /\s*\[([^\[\]]*)\]\s*/)?.1 {
            let names = name.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            found.append((names.filter { !spoken($0).isEmpty }, []))
        } else if !found.isEmpty {
            found[found.count - 1].lines.append(line)
        }
    }
    return found.compactMap { names, lines in
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return names.isEmpty || text.isEmpty ? nil : Snippet(names: names, text: text)
    }
}

extension Vocabulary {
    /// The snippet with this name, whatever its accents, capitals and punctuation; nil when anything else was said too.
    func snippet(named said: String) -> Snippet? {
        let said = spoken(said)
        guard !said.isEmpty else { return nil }
        return snippets.first { $0.names.contains { spoken($0) == said } }
    }
}

/// Only the letters and digits: speech recognition decides where the spaces and hyphens go, as in "e-mail".
private func spoken(_ name: String) -> String {
    name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
}
