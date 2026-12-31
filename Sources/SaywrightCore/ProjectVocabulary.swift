import Foundation

/// The Personal Dictionary and the snippets, plus the names of the repository the User is in.
@MainActor public final class ProjectVocabulary: VocabularySource {
    private let dictionaryFile: URL
    private let snippetsFile: URL
    private let home: URL
    private let sharedFolders: () -> [URL]

    /// A repository at `home` or around it keeps settings, and is not a project: listing it would read every
    /// personal file. Only repositories inside `sharedFolders` may have their names sent to the LLM.
    public init(dictionaryFile: URL, snippetsFile: URL, home: URL = .homeDirectory, sharedFolders: @escaping () -> [URL]) {
        self.dictionaryFile = dictionaryFile
        self.snippetsFile = snippetsFile
        self.home = home
        self.sharedFolders = sharedFolders
    }

    public func vocabulary(for folder: URL?) async -> Vocabulary {
        var vocabulary = Vocabulary(dictionary: parseDictionary(Self.text(of: dictionaryFile)), snippets: parseSnippets(Self.text(of: snippetsFile)))
        guard let folder, let repository = await Repository.containing(folder), !home.isInside(repository.root) else { return vocabulary }
        vocabulary.mayShareRepositoryNames = sharedFolders().contains { repository.root.isInside($0) }
        vocabulary.repositoryNames = await repository.names()
        return vocabulary
    }

    /// Empty until the User creates the file.
    private static func text(of file: URL) -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
}

private extension URL {
    /// Links are followed, so a link in a shared folder does not share what it points to.
    func isInside(_ folder: URL) -> Bool {
        func real(_ url: URL) -> [String] { url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.filter { $0 != "/" } }
        return real(self).starts(with: real(folder))
    }
}

/// Reads names from a Git repository. The contents of its files are searched here and never returned.
private struct Repository: Sendable {
    private static let mostFiles = 1500
    private static let largestFile = 200_000
    private static let sourceExtensions: Set<String> = [
        "c", "cpp", "cs", "dart", "go", "h", "java", "js", "jsx", "kt", "mjs", "mts", "php", "prisma", "py", "rb", "rs", "scala",
        "svelte", "swift", "ts", "tsx", "vue",
    ]
    private static let definition = try! NSRegularExpression(pattern:
        #"\b(?:function|class|const|let|var|def|func|fun|fn|struct|enum|interface|type|protocol|trait|object|model)\s+([A-Za-z_$][\w$]{3,79})"#)

    let root: URL

    @concurrent static func containing(_ folder: URL) async -> Repository? {
        guard let path = await git(["rev-parse", "--show-toplevel"], in: folder)?.trimmingCharacters(in: .newlines), !path.isEmpty else { return nil }
        return Repository(root: URL(filePath: path))
    }

    /// The branch, then each file with its symbols, from the one edited last, without repeating any.
    @concurrent func names() async -> [String] {
        let branch = await Self.git(["branch", "--show-current"], in: root)?.trimmingCharacters(in: .newlines) ?? ""
        let paths = (await Self.git(["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: root) ?? "").split(separator: "\0")
        let files = paths.compactMap { path -> (url: URL, size: Int, edited: Date)? in
            let url = root.appending(path: String(path))
            guard !Task.isCancelled, let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let edited = values.contentModificationDate else { return nil }
            return (url, size, edited)
        }.sorted { $0.edited > $1.edited }

        var names = [branch]
        var searched = 0
        for file in files {
            names.append(file.url.lastPathComponent)
            guard searched < Self.mostFiles, file.size <= Self.largestFile, Self.sourceExtensions.contains(file.url.pathExtension) else { continue }
            // Git also lists links, which may lead to a folder that was not allowed.
            guard !Task.isCancelled, file.url.isInside(root) else { continue }
            searched += 1
            names += Self.symbols(in: file.url)
        }
        var seen: Set<String> = []
        return names.filter { Self.needsSpelling($0) && seen.insert($0).inserted }
    }

    private static func symbols(in file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let source = text as NSString
        return definition.matches(in: text, range: NSRange(location: 0, length: source.length)).map { source.substring(with: $0.range(at: 1)) }
    }

    /// A plain lowercase word is written as it is said; "useAuth" and "auth.ts" are not.
    private static func needsSpelling(_ name: String) -> Bool {
        name.count <= 80 && name.wholeMatch(of: /[\w.\/$@-]+/) != nil && name.contains { !($0.isLetter && $0.isLowercase) }
    }

    /// Canceling stops Git, which can take long on a network volume.
    private static func git(_ arguments: [String], in folder: URL) async -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/git")
        // A repository can name a program to run as its file monitor; reading names must not run it.
        process.arguments = ["-C", folder.path, "-c", "core.fsmonitor=false"] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = await withTaskCancellationHandler { try? output.fileHandleForReading.readToEnd() } onCancel: { process.terminate() }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data ?? Data(), as: UTF8.self) : nil
    }
}
