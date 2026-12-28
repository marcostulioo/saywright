import AppKit
import SaywrightCore

/// Asks the User to press the shortcut they want.
@MainActor final class ShortcutDialog {
    private let keys: KeyFilter
    private let taken: KeyChord
    private let alert = NSAlert()
    private let shortcut: NSTextField
    private let problem = NSTextField(labelWithString: " ")
    private var recorder = KeyChordRecorder()

    /// `taken` is the User's other shortcut.
    init(keys: KeyFilter, current: KeyChord, taken: KeyChord) {
        self.keys = keys
        self.taken = taken
        shortcut = NSTextField(labelWithString: current.title)
        shortcut.font = .systemFont(ofSize: 22, weight: .medium)
        shortcut.textColor = .tertiaryLabelColor
        problem.textColor = .systemRed
        problem.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let stack = NSStackView(views: [shortcut, problem])
        stack.orientation = .vertical
        stack.frame = NSRect(x: 0, y: 0, width: 380, height: 60)
        stack.alignment = .leading
        stack.edgeInsets.left = 4 // in line with the text above
        alert.messageText = "Press the shortcut you want"
        alert.informativeText = "Modifiers alone, such as Shift + fn, a combination, such as Option + Space, or a function key. You will hold it to dictate."
        alert.accessoryView = stack
        alert.addButton(withTitle: "Save").isEnabled = false
        alert.addButton(withTitle: "Cancel")
    }

    /// The new shortcut, or nil if the User keeps the one they have.
    func run() -> KeyChord? {
        keys.mayRecord = { NSApp.isActive }
        keys.onRecording = { [weak self] in self?.read($0) }
        defer { keys.onRecording = nil }
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, let chord = recorder.chord, problem(with: chord) == nil else { return nil }
        return chord
    }

    private func problem(with chord: KeyChord) -> String? { chord == taken ? "Your other shortcut is this one" : chord.problem }

    private func read(_ raw: RawKey) {
        recorder.read(raw)
        guard let chord = recorder.chord else { return }
        shortcut.stringValue = chord.title
        shortcut.textColor = .labelColor
        problem.stringValue = problem(with: chord) ?? " "
        alert.buttons[0].isEnabled = problem(with: chord) == nil
    }
}
