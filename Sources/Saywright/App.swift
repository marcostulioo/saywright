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

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let microphone = Microphone()
    private let server = WhisperServerProcess()
    private let indicator = VoiceIndicator()
    private lazy var keys = KeyListener(chord: settings.chord)
    private lazy var engine = DictationEngine(recorder: microphone,
                                              transcriber: WhisperTranscriber(server: server, transport: urlSessionTransport),
                                              target: FocusedApp())
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Saywright")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        microphone.onLevel = { [indicator] in indicator.push(level: $0) }
        engine.onIndicator = { [indicator] in indicator.show($0) }
        keys.onEvent = { [engine] in engine.handle($0, at: $1) }

        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        startListening()
    }

    func applicationWillTerminate(_ notification: Notification) { server.stop() }

    /// The Accessibility permission can be granted at any time, and nothing announces it.
    private func startListening() {
        if keys.start() { return }
        let prompt = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt, which Swift 6 refuses as a global variable
        AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        Task {
            while !keys.start() { try? await Task.sleep(for: .seconds(1)) }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let problems = missingPermissions
        if problems.isEmpty {
            menu.addItem(info("Hold \(settings.chord.title) to dictate"))
            menu.addItem(info("Tap it to lock, Esc to cancel"))
        }
        for (title, pane) in problems {
            let item = NSMenuItem(title: title, action: #selector(openPrivacySettings), keyEquivalent: "")
            item.target = self
            item.representedObject = pane
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let keyItem = NSMenuItem(title: "Dictation Key", action: nil, keyEquivalent: "")
        keyItem.submenu = NSMenu()
        for chord in KeyChord.allCases {
            let item = NSMenuItem(title: chord.title, action: #selector(chooseKey), keyEquivalent: "")
            item.target = self
            item.representedObject = chord.rawValue
            item.state = chord == settings.chord ? .on : .off
            keyItem.submenu?.addItem(item)
        }
        menu.addItem(keyItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Saywright", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    private var missingPermissions: [(title: String, pane: String)] {
        var missing: [(String, String)] = []
        if !keys.isRunning { missing.append(("Allow Accessibility, to hear the key…", "Privacy_Accessibility")) }
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            missing.append(("Allow the Microphone, to hear you…", "Privacy_Microphone"))
        }
        return missing
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func openPrivacySettings(_ sender: NSMenuItem) {
        guard let pane = sender.representedObject as? String,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func chooseKey(_ sender: NSMenuItem) {
        guard let chord = (sender.representedObject as? String).flatMap(KeyChord.init) else { return }
        settings.chord = chord
        keys.chord = chord
    }
}
