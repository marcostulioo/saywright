import Foundation
import Testing
@testable import SaywrightCore

struct VocabularyTests {
    // MARK: Dictionary file

    @Test func eachLineIsATermAndItsMistakes() {
        let text = """
        # my terms
        Vitest: vai teste, vitas

        Ghostty
          useAuth :  use alf ,
        """
        #expect(parseDictionary(text) == [
            DictionaryTerm(term: "Vitest", mistakes: ["vai teste", "vitas"]),
            DictionaryTerm(term: "Ghostty", mistakes: []),
            DictionaryTerm(term: "useAuth", mistakes: ["use alf"]),
        ])
    }

    @Test func aTermCanHaveAColon() {
        #expect(parseDictionary("npm run test:watch: npm run test watch\nhttp://localhost:3000: my local\nnpm run build:app\nVitest:") == [
            DictionaryTerm(term: "npm run test:watch", mistakes: ["npm run test watch"]),
            DictionaryTerm(term: "http://localhost:3000", mistakes: ["my local"]),
            DictionaryTerm(term: "npm run build:app", mistakes: []),
            DictionaryTerm(term: "Vitest", mistakes: []),
        ])
    }

    // MARK: Mistakes

    let vocabulary = Vocabulary(dictionary: [
        DictionaryTerm(term: "Vitest", mistakes: ["vai teste", "vitas"]),
        DictionaryTerm(term: "hook", mistakes: ["rook"]),
        DictionaryTerm(term: "C$1", mistakes: ["cê um"]),
    ])

    @Test(arguments: [
        ("Roda o Vai Teste.", "Roda o Vitest."),
        ("cria um rook, outro rook", "cria um hook, outro hook"),
        ("rookie não muda, nem brook", "rookie não muda, nem brook"),
        ("usa ce um aqui", "usa C$1 aqui"),
        ("vai  teste", "Vitest"),
    ])
    func mistakesAreReplacedAsWholeWords(said: String, expected: String) {
        #expect(vocabulary.corrected(said) == expected)
    }

    @Test(arguments: [
        ("Atualiza o Next.js agora", "Atualiza o Next.js agora"),
        ("Atualiza o next agora", "Atualiza o Next.js agora"),
        ("Atualiza o next.js e o nextjs", "Atualiza o Next.js e o Next.js"),
        ("abre o README.md", "abre o README.md"),
        ("usa Node.js no node", "usa Node.js no Node.js"),
        ("arruma o js do Next.js", "arruma o JavaScript do Next.js"),
    ])
    func aMistakeInsideATermHeardRightIsNotOne(said: String, expected: String) {
        let vocabulary = Vocabulary(dictionary: parseDictionary("Next.js: next, nextjs, next.js\nREADME.md: readme\nNode.js: node\nJavaScript: js"))
        #expect(vocabulary.corrected(said) == expected)
    }

    @Test func aCorrectionIsNotCorrectedAgain() {
        let vocabulary = Vocabulary(dictionary: [
            DictionaryTerm(term: "código", mistakes: ["code"]),
            DictionaryTerm(term: "Claude Code", mistakes: ["cloud code"]),
        ])
        #expect(vocabulary.corrected("abre o cloud code e mostra o code") == "abre o Claude Code e mostra o código")
    }

    // MARK: Names

    let names = ["useAuthToken", "auth-middleware.ts", "PaymentGateway", "feat/checkout-pix", "user_repository.py", "README.md"]

    func found(_ text: String) -> [String] {
        Vocabulary(repositoryNames: names, mayShareRepositoryNames: true).shareableNames(for: text)
    }

    @Test(arguments: [
        ("corrige o use auth token", "useAuthToken"),
        ("mexe no auth middleware", "auth-middleware.ts"),
        ("abre o peimente gateway", "PaymentGateway"),
        ("tá na branch feat checkout pix", "feat/checkout-pix"),
        ("olha o user repositori", "user_repository.py"),
        ("atualiza o read me", "README.md"),
        ("usa o useAuthToken", "useAuthToken"),
    ])
    func namesAreFoundByHowTheySound(said: String, name: String) {
        #expect(found(said).first == name)
    }

    @Test func unrelatedNamesAreLeftOut() {
        #expect(found("muda a cor do botão de salvar").isEmpty)
    }

    @Test func onlyAFewNamesAreShared() {
        let many = (0..<500).map { "useAuthToken\($0)" }
        let shared = Vocabulary(repositoryNames: many, mayShareRepositoryNames: true).shareableNames(for: "use auth token")
        #expect(!shared.isEmpty && shared.count <= 30)
    }

    @Test func repositoryNamesStayOnTheMacUnlessAllowed() {
        let vocabulary = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: [])], repositoryNames: names)
        #expect(vocabulary.shareableNames(for: "use auth token no vitest") == ["Vitest"])
    }

    /// The dictionary may hold an email address or the names of clients.
    @Test func onlyTheDictionaryTermsThatWereSaidAreShared() {
        let vocabulary = Vocabulary(dictionary: parseDictionary("me@example.com: my email\nAcmeClient: acme\nVitest\nC++"))
        #expect(vocabulary.shareableNames(for: "roda os testes") == [])
        #expect(vocabulary.shareableNames(for: "roda o vitesti") == ["Vitest"])
        #expect(vocabulary.shareableNames(for: "compila o C++ de novo") == ["C++"])
        #expect(vocabulary.shareableNames(for: "manda para me@example.com") == ["me@example.com"])
    }

    // MARK: Hints for the speech model

    @Test func hintsPutTheDictionaryFirstAndFitThePrompt() {
        let many = (0..<500).map { "someLongName\($0)" }
        let hints = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: [])], repositoryNames: many).hints
        #expect(hints.first == "Vitest")
        #expect(hints.count > 1)
        #expect(hints.joined(separator: ", ").count <= 500)
    }

    @Test func snippetNamesAreHintsBeforeTheRepository() {
        let vocabulary = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: [])],
                                    snippets: [Snippet(names: ["revisão", "code review"], text: "Revise")], repositoryNames: ["useAuth"])
        #expect(vocabulary.hints == ["Vitest", "revisão", "code review", "useAuth"])
    }

    @Test func snippetsAreNeverOfferedToTheLLM() {
        let vocabulary = Vocabulary(snippets: [Snippet(names: ["assinatura"], text: "Marcos")])
        #expect(vocabulary.shareableNames(for: "coloca a assinatura no final").isEmpty)
    }

    @Test func aBigRepositoryIsSearchedQuickly() {
        let many = (0..<4000).map { "handle\(["Payment", "Invoice", "Customer", "Session"][$0 % 4])Event\($0)" }
        let text = String(repeating: "preciso que o serviço de pagamento valide o evento do cliente ", count: 20)
        // The time of this thread only, so that a busy Mac does not fail the test.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        _ = Vocabulary(repositoryNames: many, mayShareRepositoryNames: true).shareableNames(for: text)
        let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        #expect(seconds < 5) // a debug build; release is many times faster
    }
}

@MainActor struct ProjectVocabularyTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "saywright-\(UUID().uuidString)")
    var repository: URL { root.appending(path: "work/shop") }
    var dictionary: URL { root.appending(path: "dictionary.txt") }
    var snippets: URL { root.appending(path: "snippets.txt") }

    init() throws {
        try write("src/auth-middleware.ts", "export function validateSession(secretArgument) {}\nconst data = 'hunter2SecretValue'\nclass TokenCache {}")
        try write("src/ignored.log", "class NeverCommitted {}")
        try write(".gitignore", "*.log")
        try git("init", "-q", "-b", "feat/checkout-pix")
        try git("add", "-A")
    }

    func write(_ path: String, _ text: String) throws {
        let file = repository.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    func git(_ arguments: String...) throws {
        let process = try Process.run(URL(filePath: "/usr/bin/git"), arguments: ["-C", repository.path] + arguments)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    func source(shared: [String] = [], home: String = "elsewhere") -> ProjectVocabulary {
        ProjectVocabulary(dictionaryFile: dictionary, snippetsFile: snippets, home: root.appending(path: home), sharedFolders: { shared.map { root.appending(path: $0) } })
    }

    @Test func aRepositoryGivesItsBranchFilesAndSymbols() async {
        let names = await source().vocabulary(for: repository.appending(path: "src")).repositoryNames
        #expect(names.first == "feat/checkout-pix")
        #expect(Set(names).isSuperset(of: ["auth-middleware.ts", "validateSession", "TokenCache"]))
    }

    /// Only the first names fit in the speech model's prompt, and the User talks about what they are working on.
    @Test func whatWasEditedLastComesFirst() async throws {
        try write("src/a-old.ts", "class OldThing {}")
        try write("src/z-new.ts", "class NewThing {}")
        for (file, age) in [("src/a-old.ts", 5000.0), ("src/auth-middleware.ts", 4000), (".gitignore", 6000), ("src/z-new.ts", 0)] {
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: repository.appending(path: file).path)
        }
        let names = await source().vocabulary(for: repository).repositoryNames
        #expect(names.prefix(4) == ["feat/checkout-pix", "z-new.ts", "NewThing", "auth-middleware.ts"])
    }

    @Test func fileContentsAreNotNames() async {
        let names = await source().vocabulary(for: repository).repositoryNames
        #expect(!names.contains { $0.contains("hunter2") || $0 == "secretArgument" })
        #expect(!names.contains("NeverCommitted"))
        #expect(!names.contains("data"), "a plain word needs no help with its spelling")
    }

    @Test(arguments: [([], false), (["work"], true), (["work/shop"], true), (["wor"], false), (["work/shop/src"], false)])
    func namesAreSharedOnlyFromAllowedFolders(shared: [String], allowed: Bool) async {
        #expect(await source(shared: shared).vocabulary(for: repository).mayShareRepositoryNames == allowed)
    }

    @Test func aLinkIntoAnotherFolderIsNotAllowed() async throws {
        try FileManager.default.createDirectory(at: root.appending(path: "mine"), withIntermediateDirectories: true)
        let link = root.appending(path: "mine/shop")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repository)
        #expect(await !source(shared: ["mine"]).vocabulary(for: link).mayShareRepositoryNames)
    }

    /// Git lists links like any file, and reading one would give away names of a folder that was not allowed.
    @Test func linkedFilesAreNotRead() async throws {
        let secret = root.appending(path: "client.ts")
        try "class ClientSecretThing {}".write(to: secret, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: repository.appending(path: "src/types.ts"), withDestinationURL: secret)
        let outside = root.appending(path: "outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "class OutsideThing {}".write(to: outside.appending(path: "b.ts"), atomically: true, encoding: .utf8)
        try write("lib/b.ts", "class InsideThing {}")
        try git("add", "-A")
        try FileManager.default.removeItem(at: repository.appending(path: "lib"))
        try FileManager.default.createSymbolicLink(at: repository.appending(path: "lib"), withDestinationURL: outside)
        let names = await source(shared: ["work"]).vocabulary(for: repository).repositoryNames
        #expect(names.contains("TokenCache"))
        #expect(!names.contains("ClientSecretThing"))
        #expect(!names.contains("OutsideThing"))
    }

    @Test func outsideARepositoryOnlyTheDictionaryIsLeft() async throws {
        try "Vitest: vitas".write(to: dictionary, atomically: true, encoding: .utf8)
        for folder in [root, nil] {
            #expect(await source().vocabulary(for: folder) == Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: ["vitas"])]))
        }
    }

    /// Some keep their settings in a repository at the home folder. Its names would be those of personal files.
    @Test(arguments: ["work/shop", "work/shop/src"]) func aRepositoryAroundTheHomeFolderIsNotAProject(home: String) async {
        #expect(await source(home: home).vocabulary(for: repository.appending(path: "src")).repositoryNames.isEmpty)
    }

    @Test func changesToTheDictionaryApplyAtOnce() async throws {
        let source = source()
        #expect(await source.vocabulary(for: nil).dictionary.isEmpty)
        try "Vitest".write(to: dictionary, atomically: true, encoding: .utf8)
        #expect(await source.vocabulary(for: nil).dictionary.count == 1)
    }

    @Test func snippetsAreReadEverywhereAndChangesApplyAtOnce() async throws {
        let source = source()
        #expect(await source.vocabulary(for: nil).snippets.isEmpty)
        try "[assinatura]\nMarcos".write(to: snippets, atomically: true, encoding: .utf8)
        for folder in [repository, root, nil] {
            #expect(await source.vocabulary(for: folder).snippets == [Snippet(names: ["assinatura"], text: "Marcos")])
        }
    }
}
