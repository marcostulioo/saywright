import Foundation
import Testing
@testable import SaywrightCore

@MainActor final class FakeRecorder: Recorder {
    static let recording = Recording(wav: Data([1]), duration: 2)
    var isRecording = false
    var canceled = 0
    var startError: Error?
    /// A microphone that opens when the test says so.
    var isSlow = false
    private var opened: ((Error?) -> Void)?
    func start(opened: @escaping @MainActor (Error?) -> Void) {
        self.opened = opened
        if !isSlow { open() }
    }
    func open() {
        isRecording = startError == nil && opened != nil
        opened?(startError)
        opened = nil
    }
    func stop() async throws -> Recording {
        opened = nil
        isRecording = false
        if let startError { throw startError }
        return Self.recording
    }
    func cancel() {
        opened = nil
        isRecording = false
        canceled += 1
    }
}

/// A result that can be held back, so a test can act while the engine is waiting for it.
@MainActor final class Gate {
    private var isOpen = true
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var arrivals = 0
    func close() { isOpen = false }
    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
    func pass() async {
        arrivals += 1
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }
    func waitForArrival() async {
        for _ in 0..<1000 where arrivals == 0 { await Task.yield() }
        #expect(arrivals > 0, "nothing arrived at the gate")
    }
}

@MainActor final class FakeTranscriber: Transcriber {
    var result: Result<String, Error> = .success("cria um hook")
    var prepared = 0
    let gate = Gate()
    func prepare() { prepared += 1 }
    var hints: [String] = []
    var recordings: [Recording] = []
    func transcribe(_ recording: Recording, hints: [String]) async throws -> String {
        self.hints = hints
        recordings.append(recording)
        await gate.pass()
        return try result.get()
    }
}

@MainActor final class FakeVocabulary: VocabularySource {
    var result = Vocabulary()
    var folders: [URL?] = []
    let clock: TestClock
    /// How long reading takes, on the test's clock.
    var delay = Duration.zero
    init(clock: TestClock) { self.clock = clock }
    func vocabulary(for folder: URL?) async -> Vocabulary {
        folders.append(folder)
        if delay > .zero { try? await clock.sleep(for: delay) }
        return result
    }
}

@MainActor final class FakeRewriter: Rewriter {
    let clock: TestClock
    var isSetUp = true
    func timeLimit(for mode: RewriteMode, length: Int) -> Duration { mode == .clean ? .seconds(3) : .seconds(8) }
    var modes: [RewriteMode] = []
    var result: Result<String, Error> = .success("Crie um hook.")
    /// How long the LLM takes, on the test's clock.
    var delay = Duration.zero
    var received: [String] = []
    init(clock: TestClock) { self.clock = clock }
    var names: [String] = []
    func rewrite(_ original: String, mode: RewriteMode, names: [String]) async throws -> String {
        modes.append(mode)
        self.names = names
        received.append(original)
        if delay > .zero { try await clock.sleep(for: delay) }
        return try result.get()
    }
}

@MainActor final class FakeTarget: Target {
    var current: Focus? = Focus(id: "t1", kind: .agent)
    var parts: [(text: String, focus: String)] = []
    var error: Error?
    var inserted: String { parts.map(\.text).joined() }
    /// Without the space that separates it from the next Dictation.
    var text: String { inserted.hasSuffix(" ") ? String(inserted.dropLast()) : inserted }
    var focusError: Error?
    func focus() throws -> Focus? {
        if let focusError { throw focusError }
        return current
    }
    /// What became of a focus since it was read; itself when nothing is said here.
    var changed: [String: Focus?] = [:]
    var copied: [String] = []
    func refreshed(_ focus: Focus) throws -> Focus? { changed[focus.id] ?? focus }
    func copy(_ text: String) { copied.append(text) }
    func insert(_ part: String, into focus: Focus) async throws {
        if let error { throw error }
        parts.append((part, focus.id))
    }
}
