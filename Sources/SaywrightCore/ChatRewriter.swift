import Foundation
import NaturalLanguage

public struct LLMConfig: Equatable, Sendable {
    public enum Server: Equatable, Sendable {
        case openRouter(key: String?)
        case groq(key: String?)
        /// An OpenAI-compatible server, at the address the User typed.
        case local(address: String)
    }
    public var server: Server
    public var model: String

    public init(server: Server, model: String) {
        self.server = server
        self.model = model
    }

    /// Open weights, and on both hosted services. Chosen by the evals: it keeps to what was said, while
    /// gpt-oss-120b wrote a text of its own and inverted corrections.
    public static let hostedModel = "qwen/qwen3.8-27b"

    private static let openRouter = URL(string: "https://openrouter.ai/api/v1")!
    private static let groq = URL(string: "https://api.groq.com/openai/v1")!
    var isGroq: Bool { if case .groq = server { true } else { false } }
    var isLocal: Bool { if case .local = server { true } else { false } }

    /// Where the API is. Nil for a local server that is not on this Mac: nothing may be sent then.
    var baseURL: URL? {
        switch server {
        case .openRouter: Self.openRouter
        case .groq: Self.groq
        case .local(let address): Self.isOnThisMac(address) ? URL(string: address) : nil
        }
    }

    /// 127.0.0.0/8 only as an address: "127.example.com" is a remote host.
    public static func isOnThisMac(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "http" || url.scheme == "https", let host = url.host() else { return false }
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
        switch config().server {
        case .openRouter(let key), .groq(let key): key?.isEmpty == false
        case .local: true
        }
    }

    public func timeLimit(for mode: RewriteMode, length: Int) -> Duration {
        let isLocal = config().isLocal
        let base: Duration = mode == .clean ? .seconds(isLocal ? 10 : 3) : .seconds(isLocal ? 30 : 8)
        // The answer is about as long as what was said. Groq writes 1,000 characters in a second, and others are slower.
        return base + .milliseconds(length * (isLocal ? 10 : 2))
    }

    public func rewrite(_ original: String, mode: RewriteMode, names: [String]) async throws -> String {
        let (data, response) = try await send(Self.request(for: original, mode: mode, names: names, config()))
        let tooLong = UserError(config().isGroq ? "Too long for Groq's free plan" : "Too long for the LLM")
        switch response.statusCode {
        case 200: break
        case 401: throw UserError("The API key was refused")
        case 402: throw UserError("OpenRouter is out of credits")
        case 413: throw tooLong
        case 429 where String(decoding: data, as: UTF8.self).contains("Request too large"): throw tooLong
        case 429: throw UserError(config().isGroq ? "Groq's free limit was reached" : "The LLM is busy")
        case let status: throw UserError("The LLM failed (HTTP \(status))")
        }
        let answer = (try? JSONDecoder().decode(Completion.self, from: data))?.choices.first
        // Some local servers give no reason.
        guard ["stop", nil].contains(answer?.finish_reason) else { throw UserError("The LLM's answer was cut off") }
        let final = (answer?.message.content ?? "").withPlainCharacters.trimmingCharacters(in: .whitespacesAndNewlines)
        guard final.isEmpty || Self.isCleanup(final, of: original, mode: mode) else { throw UserError("The LLM changed too much") }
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
    private static func isCleanup(_ final: String, of original: String, mode: RewriteMode) -> Bool {
        let before = original.wordCount, after = final.wordCount
        // Structuring adds headings and a goal that repeats part of the requirements, and has to keep every detail.
        let (added, kept) = mode == .structured ? (20, 5) : (8, 3)
        return after <= before * 13 / 10 + added && (before < 25 || after >= before * kept / 10)
    }

    // MARK: Chat Completions

    private struct Message: Encodable {
        let role: String
        let content: String
    }

    private struct Completion: Decodable {
        struct Answer: Decodable { let content: String? }
        struct Choice: Decodable {
            let message: Answer
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    private struct Body: Encodable {
        /// Only endpoints that neither keep nor learn from the text. Not a setting, on purpose.
        struct Provider: Encodable {
            let zdr = true
            let data_collection = "deny"
            let sort = "throughput"
        }
        struct Reasoning: Encodable { let effort = "none" }
        let model: String
        let messages: [Message]
        let temperature = 0
        let max_tokens: Int?
        let provider: Provider?
        let reasoning: Reasoning?
        /// The same for the other servers. Models such as Qwen think by default, which would use up the time limit.
        let reasoning_effort: String?
    }

    /// In tokens. Without a limit Groq guesses one, and refuses what may not fit in the 1,000 output tokens a minute of its
    /// free plan. That is about 4,000 characters of Portuguese, less the titles. Longer texts need a paid account, which
    /// has no such limit, and must not be cut short there.
    private static func longestAnswer(to original: String) -> Int {
        let tokens = original.count / 2 + 100
        return original.count <= 3500 ? min(tokens, 1000) : tokens
    }

    private static func request(for original: String, mode: RewriteMode, names: [String], _ config: LLMConfig) throws -> URLRequest {
        guard let baseURL = config.baseURL else { throw UserError("The local server's address is not on this Mac") }
        let isEnglish = original.isEnglish
        let examples = RewritePrompt.examples(for: mode, isEnglish: isEnglish).flatMap {
            [Message(role: "user", content: RewritePrompt.mark($0, for: mode)), Message(role: "assistant", content: $1)]
        }
        let messages = [Message(role: "system", content: RewritePrompt.instructions(for: mode, isEnglish: isEnglish) + RewritePrompt.offer(names))] + examples
            + [Message(role: "user", content: RewritePrompt.mark(original, for: mode))]
        var request = URLRequest(url: baseURL.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // OpenRouter routes to many providers and takes fields of its own; the others refuse them.
        var isOpenRouter = false
        switch config.server {
        case .openRouter(let key):
            isOpenRouter = true
            request.setValue("Bearer \(key ?? "")", forHTTPHeaderField: "Authorization")
        case .groq(let key): request.setValue("Bearer \(key ?? "")", forHTTPHeaderField: "Authorization")
        case .local: break
        }
        request.httpBody = try JSONEncoder().encode(Body(model: config.model, messages: messages, max_tokens: config.isGroq ? longestAnswer(to: original) : nil,
                                                         provider: isOpenRouter ? .init() : nil,
                                                         reasoning: isOpenRouter ? .init() : nil,
                                                         reasoning_effort: isOpenRouter ? nil : "none"))
        return request
    }
}

extension String {
    var isEnglish: Bool { NLLanguageRecognizer.dominantLanguage(for: self) == .english }

    /// LLMs like the hyphens and spaces that do not break a line. In a file name, a command or a search they do not work.
    var withPlainCharacters: String {
        replacing("\u{2010}", with: "-").replacing("\u{2011}", with: "-").replacing("\u{00A0}", with: " ").replacing("\u{202F}", with: " ")
    }

    /// The dash of a list is not a word.
    var wordCount: Int { split(whereSeparator: \.isWhitespace).count { $0.contains { $0.isLetter || $0.isNumber } } }
}
