import Foundation
import Testing
@testable import SaywrightCore

@MainActor final class FakeRecorder: Recorder {
    var isRecording = false
    var canceled = 0
    var startError: Error?
    func start() throws {
        if let startError { throw startError }
        isRecording = true
    }
    func stop() async -> Recording {
        isRecording = false
        return Recording(wav: Data([1]), duration: 2)
    }
    func cancel() {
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
    func transcribe(_ recording: Recording, hints: [String]) async throws -> String {
        self.hints = hints
        await gate.pass()
        return try result.get()
    }
}

@MainActor final class FakeVocabulary: VocabularySource {
    var result = Vocabulary()
    var folders: [URL?] = []
    func vocabulary(for folder: URL?) async -> Vocabulary {
        folders.append(folder)
        return result
    }
}

@MainActor final class FakeRewriter: Rewriter {
    let clock: TestClock
    var isSetUp = true
    func timeLimit(for mode: RewriteMode) -> Duration { mode == .clean ? .seconds(3) : .seconds(8) }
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
    var current: Focus? = Focus(id: "t1", kind: .terminal)
    var parts: [(text: String, focus: String)] = []
    var error: Error?
    var text: String { parts.map(\.text).joined() }
    var focusError: Error?
    func focus() throws -> Focus? {
        if let focusError { throw focusError }
        return current
    }
    func insert(_ part: String, into focus: Focus) async throws {
        if let error { throw error }
        parts.append((part, focus.id))
    }
}
