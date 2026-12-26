import Darwin
import Foundation

/// The files Saywright keeps on this Mac.
public enum AppFiles {
    public static let folder = URL.applicationSupportDirectory.appending(path: "Saywright")
    public static let history = folder.appending(path: "history.json")
    public static let dictionary = folder.appending(path: "dictionary.txt")
    public static let speechModel = folder.appending(path: "models/ggml-large-v3-turbo-q5_0.bin")
    public static let voiceActivityModel = folder.appending(path: "models/ggml-silero-v6.2.0.bin")
}

/// whisper-server as a child process on a free local port.
@MainActor public final class WhisperServerProcess: SpeechServer {
    private static let programs = ["/opt/homebrew/bin/whisper-server", "/usr/local/bin/whisper-server"]
    /// The first start on a Mac compiles Metal shaders for several seconds.
    private static let startupTimeout: Duration = .seconds(60)

    private let model: URL
    private let voiceActivityModel: URL
    private let language: String
    private var process: Process?
    /// Closing it ends the server.
    private var lifeline: Pipe?
    private var address: URL?

    public init(model: URL = AppFiles.speechModel, voiceActivityModel: URL = AppFiles.voiceActivityModel, language: String = "pt") {
        self.model = model
        self.voiceActivityModel = voiceActivityModel
        self.language = language
    }

    public var url: URL? { process?.isRunning == true ? address : nil }

    public func start() async throws -> URL {
        stop()
        guard let program = Self.programs.first(where: FileManager.default.isExecutableFile) else {
            throw UserError("whisper-server not found. Run: brew install whisper.cpp")
        }
        for file in [model, voiceActivityModel] where !FileManager.default.fileExists(atPath: file.path) {
            throw UserError("Speech model not found. Run scripts/setup-models.sh")
        }
        let port = try Self.freePort()
        let address = URL(string: "http://127.0.0.1:\(port)")!
        // The language is always set: without it this model tends to translate mixed speech into English.
        let arguments = [
            "--model", model.path, "--language", language, "--host", "127.0.0.1", "--port", String(port),
            "--vad", "--vad-model", voiceActivityModel.path, "--suppress-nst",
        ]
        let (process, lifeline) = try Self.tied(URL(filePath: program), arguments)
        self.process = process
        self.lifeline = lifeline
        do {
            try await waitUntilReady(address, process)
        } catch {
            stop()
            throw error
        }
        self.address = address
        return address
    }

    public func stop() {
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil
        process = nil
        address = nil
    }

    private func waitUntilReady(_ address: URL, _ process: Process) async throws {
        let deadline = ContinuousClock.now + Self.startupTimeout
        while ContinuousClock.now < deadline {
            guard process.isRunning else { throw UserError("whisper-server stopped while starting") }
            if let (_, response) = try? await URLSession.shared.data(from: address.appending(path: "health")),
               (response as? HTTPURLResponse)?.statusCode == 200 { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw UserError("whisper-server took too long to start")
    }

    /// Runs a program that ends when `lifeline` closes. The kernel closes it when Saywright ends, even in a crash,
    /// so the model is never left in memory.
    nonisolated static func tied(_ program: URL, _ arguments: [String]) throws -> (process: Process, lifeline: Pipe) {
        let script = """
            exec 3<&0
            "$@" 3<&- </dev/null &
            program=$!
            { read -r _ <&3; kill $program; } &
            watcher=$!
            exec 3<&-
            wait $program
            kill $watcher
            """
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script, "sh", program.path] + arguments
        let lifeline = Pipe()
        process.standardInput = lifeline
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return (process, lifeline)
    }

    private static func freePort() throws -> UInt16 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let found = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        guard found else { throw UserError("No free local port for whisper-server") }
        return UInt16(bigEndian: address.sin_port)
    }
}

/// Real requests, for everything outside the tests.
public let urlSessionTransport: HTTPTransport = { request in
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (data, response)
}
