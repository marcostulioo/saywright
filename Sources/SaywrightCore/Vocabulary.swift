import Foundation

/// A term of the Personal Dictionary and how it tends to come out wrong.
public struct DictionaryTerm: Equatable, Sendable {
    public let term: String
    public let mistakes: [String]

    public init(term: String, mistakes: [String]) {
        self.term = term
        self.mistakes = mistakes
    }
}

/// Reads the Personal Dictionary: one `term: mistake, mistake` per line, `#` for comments.
public func parseDictionary(_ text: String) -> [DictionaryTerm] {
    text.split(whereSeparator: \.isNewline).compactMap { line in
        // A colon with something right after it belongs to the term, as in "test:watch" or an address.
        let parts = line.split(separator: /:(?:\s+|$)/, maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let term = parts.first, !term.isEmpty, !term.hasPrefix("#") else { return nil }
        let mistakes = parts.count < 2 ? [] : parts[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return DictionaryTerm(term: term, mistakes: mistakes.filter { !$0.isEmpty })
    }
}

/// The words a Dictation may contain.
public struct Vocabulary: Equatable, Sendable {
    /// Whisper reads about 220 tokens of prompt and drops the beginning of a longer one.
    private static let hintLength = 500
    private static let mostNames = 30
    private static let mostTerms = 50

    public var dictionary: [DictionaryTerm]
    public var snippets: [Snippet]
    /// Branch, files and symbols of the repository the User is in.
    public var repositoryNames: [String]
    /// Whether the repository names may leave the Mac.
    public var mayShareRepositoryNames: Bool

    public init(dictionary: [DictionaryTerm] = [], snippets: [Snippet] = [], repositoryNames: [String] = [], mayShareRepositoryNames: Bool = false) {
        self.dictionary = dictionary
        self.snippets = snippets
        self.repositoryNames = repositoryNames
        self.mayShareRepositoryNames = mayShareRepositoryNames
    }

    /// For the speech model, which runs on this Mac and so may see everything.
    var hints: [String] {
        var length = 0
        return (dictionary.map(\.term) + snippets.flatMap(\.names) + repositoryNames).prefix { name in
            length += name.count + 2
            return length <= Self.hintLength
        }
    }

    /// Replaces the known mistakes, whatever their accents and capitals.
    func corrected(_ text: String) -> String {
        let text = text.precomposedStringWithCanonicalMapping
        let plain = text.folding(options: .diacriticInsensitive, locale: nil)
        // Matches are found in the plain text and replaced in the real one, so both must line up.
        guard plain.utf16.count == text.utf16.count else { return text }
        // All are looked for in what was said, the longest first, so that a correction is never corrected again.
        let mistakes = dictionary.flatMap { term in term.mistakes.map { (mistake: $0, term: term.term) } }
        // "next" is a mistake for "Next.js", but not inside a "Next.js" that was heard right.
        let right = dictionary.flatMap { Self.ranges(of: $0.term, in: plain) }
        var fixes: [(range: NSRange, term: String)] = []
        for (mistake, term) in mistakes.sorted(by: { $0.mistake.count > $1.mistake.count }) {
            for range in Self.ranges(of: mistake, in: plain) {
                let isFixed = fixes.contains { NSIntersectionRange($0.range, range).length > 0 }
                let isPartOfATerm = right.contains { $0.length > range.length && NSIntersectionRange($0, range) == range }
                if !isFixed, !isPartOfATerm { fixes.append((range, term)) }
            }
        }
        let result = NSMutableString(string: text)
        for fix in fixes.sorted(by: { $0.range.location > $1.range.location }) { result.replaceCharacters(in: fix.range, with: fix.term) }
        return result as String
    }

    private static func ranges(of mistake: String, in plain: String) -> [NSRange] {
        let words = mistake.folding(options: .diacriticInsensitive, locale: nil).split(separator: " ")
            .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
        guard !words.isEmpty,
              let pattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])\(words)(?![\\p{L}\\p{N}])", options: .caseInsensitive)
        else { return [] }
        return pattern.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)).map(\.range)
    }

    /// What the LLM may see: only what is in the text or sounds like something in it. The rest of the dictionary
    /// can be as private as the rest of the repository.
    func shareableNames(for text: String) -> [String] {
        let terms = dictionary.map(\.term)
        let said = terms.filter { !Self.ranges(of: $0, in: text.folding(options: .diacriticInsensitive, locale: nil)).isEmpty }
        let similar = Self.names(in: terms.filter { !said.contains($0) }, soundingLike: text)
        let shared = mayShareRepositoryNames ? Self.names(in: repositoryNames, soundingLike: text) : []
        return Array((said + similar).prefix(Self.mostTerms) + shared.prefix(Self.mostNames))
    }

    /// The most similar first.
    private static func names(in names: [String], soundingLike text: String) -> [String] {
        let words = text.split { !$0.isLetter && !$0.isNumber }.flatMap { spokenWords(in: String($0)) }
        // What was heard, by number of words and then by length, so each name meets only what could match it.
        var heard: [Int: [Int: [Sound]]] = [:]
        func sounds(of count: Int) -> [Int: [Sound]] {
            if let known = heard[count] { return known }
            let runs = words.count < count ? [] : (0...(words.count - count)).map { words[$0..<($0 + count)].joined() }
            let sounds = Dictionary(grouping: Set(runs).map(Sound.init), by: \.length)
            heard[count] = sounds
            return sounds
        }
        var found: [(name: String, difference: Double)] = []
        for name in names {
            let spoken = spokenWords(in: name.withoutFileExtension)
            guard !spoken.isEmpty else { continue }
            let sound = Sound(spoken.joined())
            var best: Double?
            // Speech recognition joins and splits words, so the count can be off.
            for count in max(1, spoken.count - 1)...(spoken.count + 2) {
                let sounds = sounds(of: count)
                for length in sound.comparableLengths {
                    for other in sounds[length] ?? [] {
                        if let difference = sound.difference(to: other), difference < best ?? 1 { best = difference }
                    }
                }
            }
            if let best { found.append((name, best)) }
        }
        return found.sorted { ($0.difference, $1.name.count) < ($1.difference, $0.name.count) }.map(\.name)
    }
}

private extension String {
    var withoutFileExtension: String { (self as NSString).deletingPathExtension }
}

/// How a name is said: "useAuthToken" and "use-auth-token" are both use, auth, token.
private func spokenWords(in name: String) -> [String] {
    var words: [String] = []
    var word = ""
    var previous: Character?
    for character in name {
        if !character.isLetter && !character.isNumber || character.isUppercase && previous?.isLowercase == true {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        if character.isLetter || character.isNumber { word.append(character) }
        previous = character
    }
    return word.isEmpty ? words : words + [word]
}

/// A word reduced to roughly how a Portuguese speaker says it, to compare what was heard with a name.
private struct Sound: Hashable {
    /// Below this a small difference already makes another word.
    private static let shortest = 5
    private static let tolerance = 0.25

    private let letters: [UInt8]
    /// Which letters occur, to discard most pairs without comparing them.
    private let present: UInt64

    var length: Int { letters.count }
    /// The lengths that are not too different to be the same word.
    var comparableLengths: ClosedRange<Int> { length * 3 / 4...length * 4 / 3 + 1 }

    init(_ word: String) {
        letters = Self.phonetic(Array(word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).utf8))
        present = letters.reduce(0) { $0 | 1 << UInt64($1 & 63) }
    }

    /// Spellings that sound alike get the same letter, and repeated letters count once.
    private static func phonetic(_ word: [UInt8]) -> [UInt8] {
        var letters: [UInt8] = []
        letters.reserveCapacity(word.count)
        var index = 0
        while index < word.count {
            let next = index + 1 < word.count ? word[index + 1] : 0
            var length = 1
            let sound: UInt8?
            switch (word[index], next) {
            case (UInt8(ascii: "p"), UInt8(ascii: "h")): (sound, length) = (UInt8(ascii: "f"), 2)
            case (UInt8(ascii: "t"), UInt8(ascii: "h")): (sound, length) = (UInt8(ascii: "t"), 2)
            case (UInt8(ascii: "s"), UInt8(ascii: "h")), (UInt8(ascii: "c"), UInt8(ascii: "h")): (sound, length) = (UInt8(ascii: "x"), 2)
            case (UInt8(ascii: "q"), UInt8(ascii: "u")), (UInt8(ascii: "c"), UInt8(ascii: "k")): (sound, length) = (UInt8(ascii: "k"), 2)
            case (UInt8(ascii: "c"), UInt8(ascii: "e")), (UInt8(ascii: "c"), UInt8(ascii: "i")), (UInt8(ascii: "z"), _): sound = UInt8(ascii: "s")
            case (UInt8(ascii: "c"), _), (UInt8(ascii: "q"), _): sound = UInt8(ascii: "k")
            case (UInt8(ascii: "w"), _): sound = UInt8(ascii: "u")
            case (UInt8(ascii: "y"), _): sound = UInt8(ascii: "i")
            case (UInt8(ascii: "h"), _): sound = nil
            case (let letter, _): sound = letter
            }
            if let sound, sound != letters.last { letters.append(sound) }
            index += length
        }
        return letters
    }

    /// 0 when they sound the same, nil when they are too different to be the same word.
    func difference(to other: Sound) -> Double? {
        if letters == other.letters { return letters.count < 3 ? nil : 0 }
        let longest = max(letters.count, other.letters.count)
        guard min(letters.count, other.letters.count) >= Self.shortest else { return nil }
        let most = Int(Double(longest) * Self.tolerance)
        guard abs(letters.count - other.letters.count) <= most, (present ^ other.present).nonzeroBitCount <= 2 * most else { return nil }
        return editDistance(letters, other.letters, limit: most).map { Double($0) / Double(longest) }
    }
}

/// Nil when it is over `limit`, which is known long before the end for most pairs.
private func editDistance(_ a: [UInt8], _ b: [UInt8], limit: Int) -> Int? {
    var row = Array(0...b.count)
    var i = 0
    while i < a.count {
        var diagonal = row[0]
        row[0] = i + 1
        var smallest = row[0]
        var j = 0
        while j < b.count {
            let replaced = diagonal + (a[i] == b[j] ? 0 : 1)
            diagonal = row[j + 1]
            row[j + 1] = min(replaced, diagonal + 1, row[j] + 1)
            smallest = min(smallest, row[j + 1])
            j += 1
        }
        if smallest > limit { return nil }
        i += 1
    }
    return row[b.count] <= limit ? row[b.count] : nil
}
