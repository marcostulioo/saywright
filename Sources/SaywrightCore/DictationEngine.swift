import Foundation

/// Runs one Dictation at a time: from the key going down to the text being inserted.
@MainActor public final class DictationEngine {
    /// Releasing the key sooner than this is a tap, which locks recording.
    static let tapLimit: TimeInterval = 0.3
    /// A shortcut with the Dictation key in it is pressed at once. After this long it is a finger that slipped.
    static let shortcutLimit: TimeInterval = 2
    /// Text up to this long, about 45 words, goes in as it was heard unless the User presses Tab: there is little
    /// to organize in it, and it gets there sooner and without leaving the Mac.
    nonisolated static let longestWithoutLLM = 250
    /// How long to wait for the project's names after the User has stopped speaking.
    static let vocabularyLimit: Duration = .milliseconds(300)

    private enum State {
        case idle
        case holding(since: TimeInterval)
        case locked
        /// The key went down again on a locked recording, which ends when it comes up with no other key in between.
        case unlocking
        case processing
    }

    private struct Request {
        /// What the key is for. Only long text needs it.
        let ifLong: RewriteMode
        /// What the User asked for with Tab, whatever the length.
        var chosen: RewriteMode?

        /// Tab asks for the other mode first, then for the key's own, then for none again.
        mutating func switchMode() {
            chosen = switch chosen {
            case nil: ifLong == .clean ? .structured : .clean
            case ifLong: nil
            default: ifLong
            }
        }

        /// Nil when the text goes in as it was heard.
        func mode(for text: String) -> RewriteMode? { chosen ?? (text.count > longestWithoutLLM ? ifLong : nil) }

        var shown: RewriteMode? { chosen ?? (ifLong == .structured ? .structured : nil) }
    }

    public var onIndicator: (Indicator) -> Void = { _ in }

    private let recorder: any Recorder
    private let transcriber: any Transcriber
    private let rewriter: any Rewriter
    private let target: any Target
    private let vocabularySource: any VocabularySource
    private let history: History
    private let clock: any Clock<Duration>
    private var state = State.idle
    /// Until then the User is not told to speak.
    private var isMicrophoneOpen = false
    /// How this Dictation is rewritten.
    private var request = Request(ifLong: .clean)
    private var processing: Task<Void, Never>?
    /// The last recording if it could not be transcribed, so that what was said is not lost.
    private var unheard: (recording: Recording, request: Request)?
    /// Where the User was when the key went down. Another app may come to the front while they speak.
    private var origin: Task<Focus?, Error>?
    /// Read while the User speaks, so it adds no wait.
    private var vocabulary: Task<Vocabulary, Never>?

    public init(recorder: any Recorder, transcriber: any Transcriber, rewriter: any Rewriter, target: any Target,
                vocabulary: any VocabularySource, history: History, clock: any Clock<Duration> = ContinuousClock()) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.rewriter = rewriter
        self.target = target
        self.vocabularySource = vocabulary
        self.history = history
        self.clock = clock
    }

    /// Returns whether the key press must be kept from the focused app.
    @discardableResult public func handle(_ event: KeyEvent, at time: TimeInterval) -> Bool {
        switch (event, state) {
        case (.down, .idle):
            start(Request(ifLong: .clean), at: time)
        case (.promptDown, .idle):
            start(Request(ifLong: .structured), at: time)
        case (.down, .locked), (.promptDown, .locked):
            state = .unlocking
        case (.up, .holding(let since)):
            if time - since < Self.tapLimit {
                state = .locked
                showRecording()
            } else {
                process()
            }
        case (.up, .unlocking):
            process()
        case (.otherKey, .holding(let since)) where time - since < Self.shortcutLimit:
            cancel()
        case (.otherKey, .unlocking), (.insertLast, .unlocking):
            // A shortcut with the key in it, such as ⌘C, and not the tap that ends the recording.
            state = .locked
        case (.insertLast, .holding(let since)):
            if time - since < Self.shortcutLimit {
                recorder.cancel()
                insertLast()
            }
            return true
        case (.switchMode, .holding), (.switchMode, .locked), (.switchMode, .unlocking):
            request.switchMode()
            showRecording()
            return true
        case (.escape, .idle):
            return false
        case (.escape, _):
            // Esc interrupts the agent in Claude Code, so canceling must not reach the terminal.
            cancel()
            return true
        default:
            break
        }
        return false
    }

    /// The microphone is gone. What was said until now goes on as if the User had stopped there.
    public func recordingStopped() {
        switch state {
        case .holding, .locked, .unlocking: process()
        case .idle, .processing: break
        }
    }

    /// Waits for the Dictation being processed, if any.
    public func finishProcessing() async {
        await processing?.value
    }

    private func start(_ request: Request, at time: TimeInterval) {
        self.request = request
        transcriber.prepare()
        state = .holding(since: time)
        let origin = Task { try target.focus() }
        self.origin = origin
        vocabulary = Task { await vocabularySource.vocabulary(for: (try? origin.value)?.folder) }
        isMicrophoneOpen = false
        recorder.start { [weak self] error in
            guard let self else { return }
            if let error {
                vocabulary?.cancel()
                state = .idle
                return onIndicator(.failed(error.localizedDescription))
            }
            isMicrophoneOpen = true
            showRecording()
        }
    }

    private func showRecording() {
        guard isMicrophoneOpen else { return }
        let isHeld = if case .holding = state { true } else { false }
        onIndicator(.recording(locked: !isHeld, mode: request.shown))
    }

    private func cancel() {
        if case .processing = state { processing?.cancel() } else { recorder.cancel() }
        vocabulary?.cancel()
        state = .idle
        onIndicator(.hidden)
    }

    private func insertLast() {
        run { [history, unheard] in
            if let unheard { return try await self.insertText(of: unheard.recording, request: unheard.request) }
            guard let last = history.entries.first else { throw UserError("Nothing dictated yet") }
            try await self.deliver(last.final)
            return .inserted
        }
    }

    private func process() {
        run { [request, recorder] in try await self.insertText(of: try await recorder.stop(), request: request) }
    }

    /// Does the work of a Dictation after the recording, and shows how it ended.
    private func run(_ work: @escaping () async throws -> Indicator) {
        state = .processing
        onIndicator(.processing)
        processing = Task {
            let outcome: Indicator
            do {
                outcome = try await work()
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            // Canceled: the User may already be on the next Dictation.
            guard !Task.isCancelled else { return }
            state = .idle
            onIndicator(outcome)
        }
    }

    private func insertText(of recording: Recording, request: Request) async throws -> Indicator {
        let vocabulary = await vocabularyInTime()
        unheard = nil
        let heard: String
        do {
            heard = try await transcriber.transcribe(recording, hints: vocabulary.hints)
        } catch {
            if !Task.isCancelled { unheard = (recording, request) }
            throw error
        }
        let original = vocabulary.corrected(heard).tidied
        guard !original.isEmpty else { throw UserError("No speech heard") }
        try Task.checkCancellation()

        var text = original
        var outcome = Indicator.inserted
        if let snippet = vocabulary.snippet(named: original) ?? vocabulary.snippet(named: heard) {
            text = snippet.text.tidied
        } else if rewriter.isSetUp, let mode = request.mode(for: original) {
            do { text = try await rewrite(original, mode: mode, names: vocabulary.shareableNames(for: original)) } catch { outcome = .insertedOriginal(error.localizedDescription) }
            try Task.checkCancellation()
        }
        // Kept before inserting, so it is not lost if that fails.
        history.add(original: original, final: text)
        try await deliver(text)
        return outcome
    }

    private func vocabularyInTime() async -> Vocabulary {
        guard let vocabulary else { return Vocabulary() }
        let timer = Task { [clock] in
            try await clock.sleep(for: Self.vocabularyLimit)
            vocabulary.cancel()
        }
        defer { timer.cancel() }
        return await vocabulary.value
    }

    private func rewrite(_ original: String, mode: RewriteMode, names: [String]) async throws -> String {
        var isLate = false
        let answer = Task { try await rewriter.rewrite(original, mode: mode, names: names) }
        let timer = Task { [clock, limit = rewriter.timeLimit(for: mode, length: original.count)] in
            try await clock.sleep(for: limit)
            isLate = true
            answer.cancel()
        }
        defer { timer.cancel() }
        let final: String
        do {
            final = try await withTaskCancellationHandler { try await answer.value } onCancel: { answer.cancel() }.tidied
        } catch {
            throw isLate ? UserError("The LLM took too long") : error
        }
        guard !final.isEmpty else { throw UserError("The LLM gave no text") }
        return final
    }

    /// Inserts, or leaves the text on the clipboard and says so.
    private func deliver(_ text: String) async throws {
        do {
            try await insert(text)
        } catch {
            guard !Task.isCancelled else { throw error }
            target.copy(text)
            throw UserError("\(error.localizedDescription). Copied, paste with ⌘V")
        }
    }

    /// Where the Dictation started, as it is now. What has the focus only counts if nothing had it then; not if that
    /// could not be read, because the text would go into whatever is in front.
    private func destination() async throws -> Focus {
        if let origin = try await origin?.value {
            guard let now = try target.refreshed(origin) else { throw UserError(origin.kind == .app ? "The app was closed" : "The terminal was closed") }
            return now
        }
        guard let focus = try target.focus() else { throw UserError("No app to insert into") }
        return focus
    }

    private func insert(_ text: String) async throws {
        let focus = try await destination()
        // The space separates it from the next Dictation.
        let parts = switch focus.kind {
        case .agent: terminalParts(of: text + " ")
        case .terminal: terminalParts(of: text.onOneLine + " ")
        case .app: [text + " "]
        }
        for part in parts {
            try Task.checkCancellation()
            try await target.insert(part, into: focus)
        }
    }
}

private extension String {
    /// No space around it and at most one blank line in a row.
    var tidied: String {
        // "\r\n" is one character in Swift.
        String(trimmingCharacters(in: .whitespacesAndNewlines).map { $0.isNewline ? "\n" : $0 }).replacing(/\n{3,}/, with: "\n\n")
    }

    var onOneLine: String { split(whereSeparator: \.isNewline).joined(separator: " ") }
}
