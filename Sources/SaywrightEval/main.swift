import Foundation
import SaywrightCore

/// Runs the rewriter on the fixed dictations of a file and checks what must and must not be in the answers.
struct Case: Decodable {
    let name: String
    let said: String
    let names: [String]?
    let must: [String]
    let mustNot: [String]
}

func matches(_ pattern: String, _ text: String) throws -> Bool {
    try text.firstMatch(of: Regex(pattern).ignoresCase()) != nil
}

let environment = ProcessInfo.processInfo.environment
let arguments = CommandLine.arguments.dropFirst()
guard let file = arguments.first, let mode = RewriteMode(rawValue: URL(filePath: file).deletingPathExtension().lastPathComponent) else { fatalError("usage: SaywrightEval <clean.json or structured.json> [model]") }
let server = environment["LLM_BASE_URL"].map(LLMConfig.Server.local) 
    ?? environment["GROQ_API_KEY"].flatMap { $0.isEmpty ? nil : .groq(key: $0) } ?? .openRouter(key: environment["OPENROUTER_API_KEY"])
let config = LLMConfig(server: server, model: arguments.dropFirst().first ?? "openai/gpt-oss-120b")
let rewriter = ChatRewriter(config: { config }, transport: urlSessionTransport)
guard rewriter.isSetUp else { fatalError("Set GROQ_API_KEY, OPENROUTER_API_KEY, or LLM_BASE_URL to a server on this Mac") }

let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(filePath: file)))
var passed = 0
var times: [Double] = []
print("# \(config.model) on \(file)\n\n| Case | Result | Time | Text |\n|---|---|---|---|")
for test in cases {
    // The free plan of Groq allows about three of these a minute.
    if case .groq = server, !times.isEmpty { try await Task.sleep(for: .seconds(20)) }
    let start = ContinuousClock.now
    var problems: [String] = []
    var text = ""
    do {
        text = try await rewriter.rewrite(test.said, mode: mode, names: test.names ?? [])
        problems += try test.must.filter { try !matches($0, text) }.map { "missing \($0)" }
        problems += try test.mustNot.filter { try matches($0, text) }.map { "has \($0)" }
    } catch {
        problems = [error.localizedDescription]
    }
    let seconds = (ContinuousClock.now - start) / .seconds(1)
    times.append(seconds)
    // The app would have given up and inserted what it heard.
    let limit = rewriter.timeLimit(for: mode) / .seconds(1)
    if seconds > limit { problems.append("over the limit of \(Int(limit)) s") }
    if problems.isEmpty { passed += 1 }
    let result = problems.isEmpty ? "pass" : problems.joined(separator: ", ")
    print("| \(test.name) | \(result) | \(String(format: "%.2f s", seconds)) | \(text.replacing("\n", with: "<br>")) |")
}
times.sort()
print("\n\(passed) of \(cases.count) passed. Median time \(String(format: "%.2f s", times[times.count / 2])).")
exit(passed == cases.count ? 0 : 1)
