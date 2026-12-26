import Foundation

/// Runs one Dictation at a time: from the key going down to the text being inserted.
@MainActor public final class DictationEngine {
    /// Releasing the key sooner than this is a tap, which locks recording.
    static let tapLimit: TimeInterval = 0.3

    private enum State {
        case idle
        case holding(since: TimeInterval)
        case locked
        /// The key went down again on a locked recording; it ends when the key comes up.
        case unlocking
        case processing
    }

    public var onIndicator: (Indicator) -> Void = { _ in }

    private let recorder: any Recorder
    private let transcriber: any Transcriber
    private let target: any Target
    private var state = State.idle
    private var processing: Task<Void, Never>?

    public init(recorder: any Recorder, transcriber: any Transcriber, target: any Target) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.target = target
    }

    /// Returns whether the key press must be kept from the focused app.
    @discardableResult public func handle(_ event: KeyEvent, at time: TimeInterval) -> Bool {
        switch (event, state) {
        case (.down, .idle):
            start(at: time)
        case (.down, .locked):
            state = .unlocking
        case (.up, .holding(let since)):
            if time - since < Self.tapLimit {
                state = .locked
                onIndicator(.recording(locked: true))
            } else {
                process()
            }
        case (.up, .unlocking):
            process()
        case (.otherKey, .holding):
            cancel()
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

    /// Waits for the Dictation being processed, if any.
    public func finishProcessing() async {
        await processing?.value
    }

    private func start(at time: TimeInterval) {
        transcriber.prepare()
        do {
            try recorder.start()
            state = .holding(since: time)
            onIndicator(.recording(locked: false))
        } catch {
            onIndicator(.failed(error.localizedDescription))
        }
    }

    private func cancel() {
        if case .processing = state { processing?.cancel() } else { recorder.cancel() }
        state = .idle
        onIndicator(.hidden)
    }

    private func process() {
        state = .processing
        onIndicator(.processing)
        processing = Task {
            let outcome: Indicator
            do {
                try await transcribeAndInsert(await recorder.stop())
                outcome = .inserted
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            // Canceled: the User may already be on the next Dictation.
            guard !Task.isCancelled else { return }
            state = .idle
            onIndicator(outcome)
        }
    }

    private func transcribeAndInsert(_ recording: Recording) async throws {
        let text = try await transcriber.transcribe(recording)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(/\n{3,}/, with: "\n\n")
        guard !text.isEmpty else { throw UserError("No speech heard") }
        try Task.checkCancellation()
        guard let focus = try target.focus() else { throw UserError("No app to insert into") }
        for part in focus.kind == .terminal ? terminalParts(of: text) : [text] {
            try Task.checkCancellation()
            try await target.insert(part, into: focus)
        }
    }
}
