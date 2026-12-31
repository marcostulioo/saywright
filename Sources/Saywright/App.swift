import AppKit
import AVFoundation
import SaywrightCore

@main struct Saywright {
    @MainActor static func main() throws {
        if let flag = CommandLine.arguments.firstIndex(of: "--render-indicator"), flag + 1 < CommandLine.arguments.count {
            return try renderIndicator(to: URL(filePath: CommandLine.arguments[flag + 1]))
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private let history = History(file: AppFiles.history)
    private let microphone = Microphone()
    private let server = WhisperServerProcess()
    private let indicator = VoiceIndicator()
    private let sounds = Sounds()
    private lazy var keys = KeyListener(chord: settings.chord, promptChord: settings.promptChord)
    private lazy var engine = DictationEngine(
        recorder: microphone,
        transcriber: WhisperTranscriber(server: server, language: { [settings] in settings.language }, transport: urlSessionTransport),
        rewriter: ChatRewriter(config: { [settings] in settings.llm }, transport: urlSessionTransport),
        target: FocusedApp(),
        vocabulary: ProjectVocabulary(dictionaryFile: AppFiles.dictionary, snippetsFile: AppFiles.snippets, sharedFolders: { [settings] in settings.sharedFolders }),
        history: history)
    private lazy var menu = StatusMenu(settings: settings, history: history, keys: keys)

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.install()
        microphone.onLevel = { [indicator] in indicator.push(level: $0) }
        microphone.deviceID = { [settings] in settings.microphoneID }
        engine.onIndicator = { [indicator, sounds, settings] in
            indicator.show($0)
            sounds.play(for: $0, isOn: settings.playsSounds)
        }
        microphone.onStopped = { [engine] in engine.recordingStopped() }
        keys.onLost = { [engine] in engine.recordingStopped() }
        keys.filter.onEvent = { [engine] in engine.handle($0, at: $1) }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        Task.detached { await askToControlGhostty() }
        startListening()
    }

    func applicationWillTerminate(_ notification: Notification) { server.stop() }

    /// The Accessibility permission can be granted or taken away at any time, and nothing announces it.
    private func startListening() {
        if !keys.start() {
            let prompt = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt, which Swift 6 refuses as a global variable
            AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
        Task {
            while true {
                try await Task.sleep(for: .seconds(1), tolerance: .seconds(1))
                keys.start()
                history.removeExpired()
            }
        }
    }
}
