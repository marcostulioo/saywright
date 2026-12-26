import Foundation

public struct LLMConfig: Equatable, Sendable {
    /// An OpenAI-compatible API: OpenRouter or a server on this Mac.
    public var baseURL: URL
    public var model: String
    public var apiKey: String?

    public init(baseURL: URL, model: String, apiKey: String?) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
    }

    var isOpenRouter: Bool { baseURL.scheme == "https" && baseURL.host() == "openrouter.ai" }

    /// 127.0.0.0/8 only as an address: "127.example.com" is a remote host.
    var isLocal: Bool {
        guard let host = baseURL.host() else { return false }
        return host == "localhost" || host == "::1" || host.wholeMatch(of: /127(\.\d{1,3}){3}/) != nil
    }
}

/// Rewrites with an LLM behind the Chat Completions API.
@MainActor public final class ChatRewriter: Rewriter {
    private let config: () -> LLMConfig
    private let transport: HTTPTransport

    /// `config` is read for every Dictation, so a change in the settings applies at once.
    public init(config: @escaping () -> LLMConfig, transport: @escaping HTTPTransport) {
        self.config = config
        self.transport = transport
    }

    public var isSetUp: Bool {
        let config = config()
        return config.isLocal || config.apiKey?.isEmpty == false
    }

    public func timeLimit(for mode: RewriteMode) -> Duration {
        switch mode {
        case .clean: config().isLocal ? .seconds(10) : .seconds(3)
        case .structured: config().isLocal ? .seconds(30) : .seconds(8)
        }
    }

    public func rewrite(_ original: String, mode: RewriteMode, names: [String]) async throws -> String {
        let (data, response) = try await send(Self.request(for: original, mode: mode, names: names, config()))
        switch response.statusCode {
        case 200: break
        case 401: throw UserError("The API key was refused")
        case 402: throw UserError("OpenRouter is out of credits")
        case 429: throw UserError("The LLM is busy")
        case let status: throw UserError("The LLM failed (HTTP \(status))")
        }
        let answer = try? JSONDecoder().decode(Completion.self, from: data)
        let final = (answer?.choices.first?.message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard final.isEmpty || Self.isCleanup(final, of: original) else { throw UserError("The LLM changed too much") }
        return final
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport(request)
        } catch let error as URLError where error.code != .cancelled {
            throw UserError(error.code == .notConnectedToInternet ? "No network" : "The LLM could not be reached")
        }
    }

    /// Cleaning up removes words and adds almost none besides headings. Anything else is an answer or a summary.
    /// Short dictations can lose most of their words to a self-correction, so only long ones have a minimum.
    private static func isCleanup(_ final: String, of original: String) -> Bool {
        let before = original.wordCount, after = final.wordCount
        return after <= before * 13 / 10 + 8 && (before < 25 || after >= before * 3 / 10)
    }

    // MARK: Chat Completions

    private struct Message: Encodable {
        let role: String
        let content: String
    }

    private struct Completion: Decodable {
        struct Answer: Decodable { let content: String? }
        struct Choice: Decodable { let message: Answer }
        let choices: [Choice]
    }

    private struct Body: Encodable {
        /// Only endpoints that neither keep nor learn from the text. Not a setting, on purpose.
        struct Provider: Encodable {
            let zdr = true
            let data_collection = "deny"
            let sort = "throughput"
        }
        struct Reasoning: Encodable { let effort = "low" }
        let model: String
        let messages: [Message]
        let temperature = 0
        let provider: Provider?
        let reasoning: Reasoning?
    }

    private static func request(for original: String, mode: RewriteMode, names: [String], _ config: LLMConfig) throws -> URLRequest {
        guard config.isOpenRouter || config.isLocal else {
            throw UserError("Text goes only to OpenRouter or to a server on this Mac")
        }
        let examples = RewritePrompt.examples(for: mode).flatMap {
            [Message(role: "user", content: RewritePrompt.mark($0)), Message(role: "assistant", content: $1)]
        }
        let messages = [Message(role: "system", content: RewritePrompt.instructions(for: mode) + RewritePrompt.offer(names))] + examples
            + [Message(role: "user", content: RewritePrompt.mark(original))]
        var request = URLRequest(url: config.baseURL.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if config.isOpenRouter, let key = config.apiKey { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(Body(model: config.model, messages: messages,
                                                         provider: config.isOpenRouter ? .init() : nil,
                                                         reasoning: config.isOpenRouter ? .init() : nil))
        return request
    }
}

extension String {
    var wordCount: Int { split(whereSeparator: \.isWhitespace).count }
}
