import AppKit
import AVFoundation
import SaywrightCore
import ServiceManagement

/// The menu bar item: what to do, what is missing, the history and the settings.
@MainActor final class StatusMenu: NSObject, NSMenuDelegate {
    private static let entriesShown = 25

    private let settings: Settings
    private let history: History
    private let keys: KeyListener
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(settings: Settings, history: History, keys: KeyListener) {
        self.settings = settings
        self.history = history
        self.keys = keys
    }

    func install() {
        statusItem.button?.image = Self.icon
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        installEditShortcuts()
    }

    /// The system symbol is for `swift run`, which has no app bundle.
    private static var icon: NSImage? {
        let logo = Bundle.main.url(forResource: "menubar", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        logo?.isTemplate = true // black on a light menu bar, white on a dark one
        logo?.accessibilityDescription = "Saywright"
        return logo ?? NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Saywright")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items = status + [.separator(), historyItem, .separator(), speechKeyItem, promptKeyItem, languageItem, microphoneItem, llmItem, vocabularyItem, snippetsItem, .separator(), soundsItem, loginItem, .separator()]
        menu.addItem(NSMenuItem(title: "Quit Saywright", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    // MARK: Status

    private var status: [NSMenuItem] {
        var problems: [NSMenuItem] = []
        if !keys.isRunning {
            problems.append(ActionItem("Allow Accessibility, to hear the key…") { Self.openPrivacySettings("Privacy_Accessibility") })
        }
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            problems.append(ActionItem("Allow the Microphone, to hear you…") { Self.openPrivacySettings("Privacy_Microphone") })
        }
        if !problems.isEmpty { return problems }
        var items = [info("Hold \(settings.chord.title) to type by voice"), info("Hold \(settings.promptChord.title) to dictate a prompt"),
                     info("Tap to lock, Esc to cancel"), info("Tab while recording: change the mode"),
                     info("V while holding: insert the last one again")]
        if settings.lacksAPIKey {
            items.append(ActionItem("Add an API key to organize long dictations…") { [weak self] in self?.askForAPIKey() })
        }
        return items
    }

    private static func openPrivacySettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // MARK: History

    private var historyItem: NSMenuItem {
        let entries = history.entries
        guard !entries.isEmpty else { return submenu("History", [info("Nothing in the last 7 days")]) }
        var items: [NSMenuItem] = [info("Click to copy, hold ⌥ for the original")]
        for entry in entries.prefix(Self.entriesShown) {
            let when = entry.date.formatted(.relative(presentation: .named))
            let final = ActionItem(Self.short(entry.final)) { Self.copy(entry.final) }
            final.toolTip = "\(when)\n\n\(entry.final)"
            let original = ActionItem(Self.short(entry.original)) { Self.copy(entry.original) }
            original.toolTip = "\(when), as it was heard\n\n\(entry.original)"
            original.isAlternate = true
            original.keyEquivalentModifierMask = .option
            items += [final, original]
        }
        items += [.separator(), ActionItem("Clear History") { [history] in history.clear() }]
        return submenu("History", items)
    }

    private static func short(_ text: String) -> String {
        let line = text.replacing("\n", with: " ")
        return line.count > 60 ? line.prefix(59) + "…" : line
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Settings

    private var speechKeyItem: NSMenuItem {
        keyItem("Speech Key", chosen: settings.chord, other: settings.promptChord) { [settings, keys] in
            settings.chord = $0
            keys.filter.chord = $0
        }
    }

    private var promptKeyItem: NSMenuItem {
        keyItem("Prompt Key", chosen: settings.promptChord, other: settings.chord) { [settings, keys] in
            settings.promptChord = $0
            keys.filter.promptChord = $0
        }
    }

    private func keyItem(_ title: String, chosen: KeyChord, other: KeyChord, use: @escaping (KeyChord) -> Void) -> NSMenuItem {
        let suggestions = (KeyChord.suggestions.contains(chosen) ? [] : [chosen]) + KeyChord.suggestions.filter { $0 != other }
        var items: [NSMenuItem] = suggestions.map { chord in ActionItem(chord.title, isOn: chord == chosen) { use(chord) } }
        let record = ActionItem("Record Shortcut…") { [keys] in
            if let chord = ShortcutDialog(keys: keys.filter, current: chosen, taken: other).run() { use(chord) }
        }
        record.isEnabled = keys.isRunning // it hears the keys in the same way
        items += [.separator(), record]
        return submenu(title, items)
    }

    private var languageItem: NSMenuItem {
        submenu("Language", SpokenLanguage.allCases.map { language in
            ActionItem(language.title, isOn: language == settings.language) { [settings] in settings.language = language }
        })
    }

    private var microphoneItem: NSMenuItem {
        let microphones = Microphone.available
        let chosen = microphones.contains { $0.id == settings.microphoneID } ? settings.microphoneID : nil
        return submenu("Microphone", [ActionItem("System Default", isOn: chosen == nil) { [settings] in settings.microphoneID = nil }]
            + microphones.map { microphone in
                ActionItem(microphone.name, isOn: microphone.id == chosen) { [settings] in settings.microphoneID = microphone.id }
            })
    }

    private var soundsItem: NSMenuItem {
        ActionItem("Sounds", isOn: settings.playsSounds) { [settings] in settings.playsSounds.toggle() }
    }

    private var loginItem: NSMenuItem {
        let app = SMAppService.mainApp
        return ActionItem("Launch at Login", isOn: app.status == .enabled) {
            do { try app.status == .enabled ? app.unregister() : app.register() } catch { NSAlert(error: error).runModal() }
        }
    }

    private var llmItem: NSMenuItem {
        let service = settings.service
        var items: [NSMenuItem] = LLMService.allCases.map { option in
            ActionItem(option.title, isOn: option == service) { [weak self, settings] in
                settings.service = option
                if settings.lacksAPIKey { self?.askForAPIKey() }
            }
        }
        items.append(.separator())
        if service == .local {
            items.append(ActionItem("Address and Model…") { [weak self] in self?.askForLocalServer() })
        } else {
            items.append(ActionItem(settings.lacksAPIKey ? "Add API Key…" : "Change API Key…") { [weak self] in self?.askForAPIKey() })
            let remove = ActionItem("Remove API Key") { [settings] in
                do { try settings.setAPIKey("", for: service) } catch { NSAlert(error: error).runModal() }
            }
            remove.isEnabled = !settings.lacksAPIKey
            items.append(remove)
        }
        items += [.separator(), info("Only for long dictations, or when you press Tab")]
        return submenu("Cleanup", items)
    }

    private var vocabularyItem: NSMenuItem {
        let folders = settings.sharedFolders
        var items = [ActionItem("Edit Personal Dictionary…") {
            Self.open(AppFiles.dictionary, example: "# One term per line, with how it tends to come out wrong:\n# Vitest: vai teste, vitas\n")
        }, .separator()]
        items.append(info(folders.isEmpty ? "Project names are sent only when you say them" : "Names similar to what you say are also sent from:"))
        items += folders.map { folder in
            let item = ActionItem((folder.path as NSString).abbreviatingWithTildeInPath, isOn: true) { [settings] in
                settings.sharedFolders.removeAll { $0 == folder }
            }
            item.toolTip = "Click to stop sharing"
            return item
        }
        items.append(ActionItem("Share Names from a Folder…") { [settings] in
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.message = "Names of files and symbols in this folder may be sent to the LLM. File contents never are."
            NSApp.activate()
            if panel.runModal() == .OK, let folder = panel.url, !settings.sharedFolders.contains(folder) { settings.sharedFolders.append(folder) }
        })
        return submenu("Vocabulary", items)
    }

    private var snippetsItem: NSMenuItem {
        ActionItem("Edit Snippets…") {
            Self.open(AppFiles.snippets, example: """
                Say the name of a snippet, and nothing else, to insert its text.
                A name goes in brackets on a line of its own. Other ways to say it go after a comma.
                What is above the first name is ignored.

                [my signature, signature]
                Best regards,
                Your Name

                """)
        }
    }

    /// Opens a file of the User's, creating it with an example the first time.
    private static func open(_ file: URL, example: String) {
        if !FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.createDirectory(at: AppFiles.folder, withIntermediateDirectories: true)
            try? example.write(to: file, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(file)
    }

    private func askForAPIKey() {
        let service = settings.service
        guard let page = service.keyPage else { return }
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = settings.lacksAPIKey ? "Paste the key here" : "Saved. Type a new one to replace it"
        guard ask("\(service == .groq ? "Groq" : "OpenRouter") API key", """
            Create one at \(page). It is stored in your Keychain.

            Long dictations are sent as text, with the similar terms of your dictionary and shared folders. Audio is never sent.
            """, field) else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do { try settings.setAPIKey(key, for: service) } catch { NSAlert(error: error).runModal() }
    }

    private func askForLocalServer() {
        let address = NSTextField(string: settings.localAddress)
        let model = NSTextField(string: settings.localModel)
        let grid = NSGridView(views: [[NSTextField(labelWithString: "Address"), address], [NSTextField(labelWithString: "Model"), model]])
        address.widthAnchor.constraint(equalToConstant: 240).isActive = true
        grid.frame.size = grid.fittingSize
        guard ask("Local server", "Any OpenAI-compatible server on this Mac, such as Ollama or llama.cpp.", grid) else { return }
        let typed = address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LLMConfig.isOnThisMac(typed) else {
            NSAlert(error: UserError("The address must be on this Mac, such as http://localhost:11434/v1")).runModal()
            return
        }
        settings.localAddress = typed
        let name = model.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.localModel = name.isEmpty ? Settings.defaultLocalModel : name
    }

    private func ask(_ title: String, _ explanation: String, _ view: NSView) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = explanation
        alert.accessoryView = view
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = view
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A menu bar app has no main menu, and without one ⌘V does nothing in the dialogs.
    private func installEditShortcuts() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(submenu("Edit", edit))
        NSApp.mainMenu = main
    }

    // MARK: Items

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        menu.items = items
        return submenu(title, menu)
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, isOn: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(perform as () -> Void), keyEquivalent: "")
        target = self
        state = isOn ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func perform() { run() }
}
