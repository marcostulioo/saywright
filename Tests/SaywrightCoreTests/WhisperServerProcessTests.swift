import Foundation
import Testing
@testable import SaywrightCore

/// Runs the real whisper-server with a voice from macOS. Needs the models: scripts/setup-models.sh
@MainActor @Suite(.enabled(if: FileManager.default.fileExists(atPath: AppFiles.speechModel.path)
    && FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/whisper-server")), .serialized)
struct WhisperServerProcessTests {
    func speak(_ text: String) throws -> Recording {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = try Process.run(URL(filePath: "/usr/bin/say"), arguments: ["-v", "Luciana", "--data-format=LEI16@16000", "-o", file.path, text])
        say.waitUntilExit()
        return Recording(wav: try Data(contentsOf: file), duration: 1)
    }

    @Test func realSpeechBecomesTextAndSilenceDoesNot() async throws {
        let server = WhisperServerProcess()
        defer { server.stop() }
        let whisper = WhisperTranscriber(server: server, transport: urlSessionTransport)
        let text = try await whisper.transcribe(speak("Adiciona um teste para a rota de login."), hints: [])
        #expect(text.lowercased().contains("rota de login"), "heard: \(text)")
        let english = WhisperTranscriber(server: server, language: { .english }, transport: urlSessionTransport)
        let translated = try await english.transcribe(speak("Adiciona um teste para a rota de login."), hints: [])
        #expect(!translated.lowercased().contains("teste para a rota"), "the server must follow the language of each request: \(translated)")
        let silence = Recording(wav: wavFile(samples: Array(repeating: 0, count: 32_000), sampleRate: 16_000), duration: 2)
        #expect(try await whisper.transcribe(silence, hints: []) == "")
        server.stop()
        #expect(server.url == nil)
    }

    @Test func aMissingModelSaysHowToGetIt() async {
        let server = WhisperServerProcess(model: URL(filePath: "/nowhere.bin"))
        await #expect(throws: UserError("Speech model not found. Run scripts/setup-models.sh")) { try await server.start() }
    }
}
