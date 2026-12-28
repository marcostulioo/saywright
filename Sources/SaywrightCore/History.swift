import Foundation

public struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let original: String
    public let final: String
}

/// The texts of the last 7 days, in a file only the User can read.
@MainActor public final class History {
    private static let kept: TimeInterval = 7 * 86_400

    private let file: URL?
    private let now: () -> Date
    private var saved: [HistoryEntry] = []

    /// Newest first.
    public var entries: [HistoryEntry] { saved.filter { now().timeIntervalSince($0.date) < Self.kept } }

    /// Without a file, it lives only in memory.
    public init(file: URL?, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.now = now
        guard let file, let data = try? Data(contentsOf: file) else { return }
        saved = (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
        removeExpired()
    }

    public func add(original: String, final: String) {
        replace(with: [HistoryEntry(id: UUID(), date: now(), original: original, final: final)] + entries)
    }

    /// Expired entries are never shown, but they stay in the file until something changes it.
    public func removeExpired() {
        if entries.count != saved.count { replace(with: entries) }
    }

    public func clear() { replace(with: []) }

    /// A history that cannot be written still works until the app quits.
    private func replace(with entries: [HistoryEntry]) {
        saved = entries
        guard let file, let data = try? JSONEncoder().encode(entries) else { return }
        let files = FileManager.default
        try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
