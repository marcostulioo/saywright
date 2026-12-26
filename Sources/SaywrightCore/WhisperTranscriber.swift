import Foundation

/// The speech server process, as far as the transcriber needs to know it.
@MainActor public protocol SpeechServer: AnyObject {
    /// Where it listens; nil when it is not running.
    var url: URL? { get }
    /// Starts it and waits until it answers.
    func start() async throws -> URL
    func stop()
}

/// What the User speaks.
public enum SpokenLanguage: String, CaseIterable, Sendable {
    case portuguese = "pt"
    case english = "en"
    case automatic = "auto"
}

/// Sends a request and returns the answer; `URLSession` outside the tests.
public typealias HTTPTransport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

/// Transcribes with whisper-server on this Mac. The server starts on demand and leaves memory when idle.
@MainActor public final class WhisperTranscriber: Transcriber {
    private let server: any SpeechServer
    private let idleTimeout: Duration
    private let clock: any Clock<Duration>
    private let language: () -> SpokenLanguage
    private let transport: HTTPTransport
    private var starting: Task<URL, Error>?
    private var idle: Task<Void, Never>?
    private var transcribing = 0

    public init(server: any SpeechServer, idleTimeout: Duration = .seconds(600), clock: any Clock<Duration> = ContinuousClock(),
                language: @escaping () -> SpokenLanguage = { .portuguese }, transport: @escaping HTTPTransport) {
        self.server = server
        self.idleTimeout = idleTimeout
        self.clock = clock
        self.language = language
        self.transport = transport
    }

    public func prepare() {
        Task {
            _ = try? await runningServer() // a failure is reported when there is something to transcribe
            stopWhenIdle()
        }
    }

    public func transcribe(_ recording: Recording, hints: [String]) async throws -> String {
        transcribing += 1
        idle?.cancel()
        defer {
            transcribing -= 1
            stopWhenIdle()
        }
        let url = try await runningServer()
        let (data, response) = try await transport(Self.request(for: recording, in: language(), hints: hints, to: url))
        guard response.statusCode == 200 else { throw UserError("Transcription failed (HTTP \(response.statusCode))") }
        return Self.speech(in: try JSONDecoder().decode(Answer.self, from: data).text ?? "")
    }

    private func runningServer() async throws -> URL {
        if let starting { return try await starting.value }
        if let url = server.url { return url }
        let start = Task { try await server.start() }
        starting = start
        defer { starting = nil }
        return try await start.value
    }

    private func stopWhenIdle() {
        idle?.cancel()
        guard transcribing == 0 else { return }
        idle = Task { [clock, idleTimeout] in
            do { try await clock.sleep(for: idleTimeout) } catch { return }
            server.stop()
        }
    }

    private struct Answer: Decodable { let text: String? }

    private static func request(for recording: Recording, in language: SpokenLanguage, hints: [String], to url: URL) -> URLRequest {
        let boundary = "saywright-\(UUID().uuidString)"
        var body = Data()
        func append(field: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"\r\n\r\n\(value)\r\n".utf8))
        }
        append(field: "response_format", "json")
        append(field: "language", language.rawValue)
        if !hints.isEmpty { append(field: "prompt", hints.joined(separator: ", ")) }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(recording.wav)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: url.appending(path: "inference"))
        request.httpMethod = "POST"
        // Nothing arrives until the server has finished. Even a slow Mac is faster than the speech itself.
        request.timeoutInterval = 60 + recording.duration
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }

    /// Joins the segments and drops the ones that only describe a sound, like "[Música]".
    /// A segment can end in the middle of a word; only a new word starts with a space.
    private static func speech(in answer: String) -> String {
        answer.split(separator: "\n")
            .filter { segment in
                let text = segment.trimmingCharacters(in: .whitespaces)
                let isSound = text.wholeMatch(of: /\[[^\]]*\]|\([^)]*\)|\*[^*]*\*/) != nil
                return !isSound && text.contains { $0.isLetter || $0.isNumber }
            }
            .joined()
            .trimmingCharacters(in: .whitespaces)
    }
}
