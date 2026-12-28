import Foundation
import Synchronization
import Testing
@testable import SaywrightCore

@MainActor final class FakeServer: SpeechServer {
    var url: URL?
    var starts = 0, stops = 0
    var error: Error?
    func start() async throws -> URL {
        starts += 1
        if let error { throw error }
        url = URL(string: "http://127.0.0.1:9")!
        return url!
    }
    func stop() { stops += 1; url = nil }
}

/// Time that moves only when a test says so.
final class TestClock: Clock, Sendable {
    typealias Duration = Swift.Duration
    struct Instant: InstantProtocol {
        var offset: Swift.Duration
        func advanced(by duration: Swift.Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Swift.Duration { other.offset - offset }
        static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
    }
    private struct Sleeper { let id: UUID; let deadline: Instant; let wake: CheckedContinuation<Void, Error> }
    private let state = Mutex((now: Instant(offset: .zero), sleepers: [Sleeper]()))
    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Swift.Duration { .zero }
    var sleeping: Int { state.withLock { $0.sleepers.count } }

    func sleep(until deadline: Instant, tolerance: Swift.Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, Error>) in
                let done = state.withLock { s -> Bool in
                    if Task.isCancelled || deadline <= s.now { return true }
                    s.sleepers.append(Sleeper(id: id, deadline: deadline, wake: wake))
                    return false
                }
                if done { Task.isCancelled ? wake.resume(throwing: CancellationError()) : wake.resume() }
            }
        } onCancel: {
            let sleeper = state.withLock { s -> Sleeper? in
                guard let i = s.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return s.sleepers.remove(at: i)
            }
            sleeper?.wake.resume(throwing: CancellationError())
        }
    }

    /// Waits for `sleepers` to be sleeping, moves time, and lets what woke up run.
    @MainActor func advance(by duration: Swift.Duration, sleepers: Int = 1, yields: Int = 50) async {
        for _ in 0..<1000 where sleeping < sleepers { await Task.yield() }
        let due = state.withLock { s -> [Sleeper] in
            s.now = s.now.advanced(by: duration)
            let now = s.now
            let due = s.sleepers.filter { $0.deadline <= now }
            s.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        due.forEach { $0.wake.resume() }
        for _ in 0..<yields { await Task.yield() }
    }
}

/// An HTTP server's answers, and the requests it got.
final class FakeHTTP: Sendable {
    private let state: Mutex<(answers: [Result<(Int, String), URLError>], requests: [URLRequest])>
    init(_ answers: Result<(Int, String), URLError>...) { state = Mutex((answers, [])) }
    var requests: [URLRequest] { state.withLock { $0.requests } }
    var transport: HTTPTransport {
        { [self] request in
            let answer = state.withLock { s in
                s.requests.append(request)
                return s.answers.count > 1 ? s.answers.removeFirst() : s.answers[0]
            }
            let (status, body) = try answer.get()
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}

@MainActor struct WhisperTranscriberTests {
    let server = FakeServer()
    let clock = TestClock()
    let recording = Recording(wav: Data("WAVDATA".utf8), duration: 1)

    func transcriber(_ http: FakeHTTP) -> WhisperTranscriber {
        WhisperTranscriber(server: server, idleTimeout: .seconds(600), clock: clock, transport: http.transport)
    }

    @Test func theAudioGoesToTheLocalServerAsAFile() async throws {
        let http = FakeHTTP(.success((200, #"{"text": " Cria um hook.\n"}"#)))
        let text = try await transcriber(http).transcribe(recording, hints: [])
        #expect(text == "Cria um hook.")
        let request = try #require(http.requests.first)
        #expect(request.url?.absoluteString == "http://127.0.0.1:9/inference")
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("filename=\"dictation.wav\""))
        #expect(body.contains("WAVDATA"))
    }

    @Test func hintsGoAlongAsThePrompt() async throws {
        let http = FakeHTTP(.success((200, #"{"text": "oi"}"#)))
        _ = try await transcriber(http).transcribe(recording, hints: ["Vitest", "useAuth"])
        let body = String(decoding: http.requests.first?.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("name=\"prompt\"\r\n\r\nVitest, useAuth\r\n"))
    }

    @Test(arguments: [(SpokenLanguage.portuguese, "pt"), (.english, "en"), (.automatic, "auto")])
    func theSpokenLanguageIsAlwaysSent(language: SpokenLanguage, code: String) async throws {
        let http = FakeHTTP(.success((200, #"{"text": "oi"}"#)))
        let whisper = WhisperTranscriber(server: server, clock: clock, language: { language }, transport: http.transport)
        _ = try await whisper.transcribe(recording, hints: [])
        let body = String(decoding: http.requests.first?.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("name=\"language\"\r\n\r\n\(code)\r\n"))
    }

    @Test func withoutHintsThereIsNoPrompt() async throws {
        let http = FakeHTTP(.success((200, #"{"text": "oi"}"#)))
        _ = try await transcriber(http).transcribe(recording, hints: [])
        let body = String(decoding: http.requests.first?.httpBody ?? Data(), as: UTF8.self)
        #expect(!body.contains("prompt"))
    }

    /// whisper-server puts each segment on its own line.
    @Test func segmentsBecomeOneParagraph() async throws {
        let http = FakeHTTP(.success((200, #"{"text": " Cria um hook\n que faz debounce.\n"}"#)))
        #expect(try await transcriber(http).transcribe(recording, hints: []) == "Cria um hook que faz debounce.")
    }

    /// It also breaks segments in the middle of a word; only a new word starts with a space.
    @Test func aWordSplitBetweenSegmentsIsJoined() async throws {
        let http = FakeHTTP(.success((200, #"{"text": " Preciso refa\ntorar isso.\n"}"#)))
        #expect(try await transcriber(http).transcribe(recording, hints: []) == "Preciso refatorar isso.")
    }

    @Test(arguments: ["[BLANK_AUDIO]", "[Música]", "(risos)", "*suspiro*", "..."])
    func soundsThatAreNotSpeechAreDropped(noise: String) async throws {
        let http = FakeHTTP(.success((200, "{\"text\": \" \(noise)\\n\"}")))
        #expect(try await transcriber(http).transcribe(recording, hints: []) == "")
    }

    @Test func parenthesesInsideSpeechStay() async throws {
        let http = FakeHTTP(.success((200, #"{"text": "chama useEffect (o hook) aqui"}"#)))
        #expect(try await transcriber(http).transcribe(recording, hints: []) == "chama useEffect (o hook) aqui")
    }

    @Test func aServerErrorIsReported() async {
        await #expect(throws: UserError("Transcription failed (HTTP 500)")) {
            try await transcriber(FakeHTTP(.success((500, "boom")))).transcribe(recording, hints: [])
        }
    }

    @Test func preparingLoadsTheModelOnce() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        whisper.prepare()
        _ = try await whisper.transcribe(recording, hints: [])
        _ = try await whisper.transcribe(recording, hints: [])
        #expect(server.starts == 1)
    }

    @Test func aServerThatDiedIsStartedAgain() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        _ = try await whisper.transcribe(recording, hints: [])
        server.url = nil
        _ = try await whisper.transcribe(recording, hints: [])
        #expect(server.starts == 2)
    }

    @Test func aFailedStartIsTriedAgainNextTime() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        server.error = UserError("no model")
        await #expect(throws: UserError("no model")) { try await whisper.transcribe(recording, hints: []) }
        server.error = nil
        #expect(try await whisper.transcribe(recording, hints: []) == "oi")
    }

    @Test func theModelLeavesMemoryAfterTenIdleMinutes() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        _ = try await whisper.transcribe(recording, hints: [])
        await clock.advance(by: .seconds(599))
        #expect(server.stops == 0)
        await clock.advance(by: .seconds(1))
        #expect(server.stops == 1)
    }

    @Test func usingItAgainRestartsTheIdleTime() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        _ = try await whisper.transcribe(recording, hints: [])
        await clock.advance(by: .seconds(599))
        _ = try await whisper.transcribe(recording, hints: [])
        await clock.advance(by: .seconds(599))
        #expect(server.stops == 0)
    }

    @Test func aDictationInTheMomentTheIdleTimeEndsIsTranscribed() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, #"{"text": "oi"}"#))))
        _ = try await whisper.transcribe(recording, hints: [])
        await clock.advance(by: .seconds(600), yields: 0) // it wakes up, but its turn has not come yet
        _ = try await whisper.transcribe(recording, hints: [])
        #expect(server.stops == 0)
    }

    @Test func aModelPreparedForACanceledDictationAlsoLeaves() async throws {
        let whisper = transcriber(FakeHTTP(.success((200, "{}"))))
        whisper.prepare()
        await clock.advance(by: .seconds(600))
        #expect(server.stops == 1)
    }

    /// The server says nothing until it has finished, and URLRequest gives up after 60 seconds of silence.
    @Test func aLongRecordingGetsLongerToTranscribe() async throws {
        let http = FakeHTTP(.success((200, #"{"text": "oi"}"#)))
        _ = try await transcriber(http).transcribe(Recording(wav: Data(), duration: 1200), hints: [])
        #expect(try #require(http.requests.first).timeoutInterval >= 1200)
    }
}
