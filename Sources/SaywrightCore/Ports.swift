import Foundation

/// What the User did with the keyboard, as far as a Dictation is concerned.
public enum KeyEvent: Equatable, Sendable {
    /// The key for plain speech went down, or the one for prompts. `up` is for either.
    case down, promptDown, up, escape
    /// Tab: the User wants another way of rewriting, even for a short text.
    case switchMode
    /// V while the key is held: insert the last Dictation again.
    case insertLast
    /// Any other key, pressed while the Dictation key is held.
    case otherKey
}

/// One finished recording, kept in memory only: audio is never written to disk.
public struct Recording: Equatable, Sendable {
    public let wav: Data
    public let duration: TimeInterval
    public init(wav: Data, duration: TimeInterval) {
        self.wav = wav
        self.duration = duration
    }
}

@MainActor public protocol Recorder: AnyObject {
    /// Returns at once, since a microphone can take over a second to open. `opened` is called when it records,
    /// or with the reason why it cannot; never after `stop` or `cancel`.
    func start(opened: @escaping @MainActor (Error?) -> Void)
    /// Finishes the recording; may take a moment to open the microphone and to keep the last syllable.
    func stop() async throws -> Recording
    func cancel()
}

@MainActor public protocol Transcriber: AnyObject {
    /// Called when a Dictation starts, so a model that was unloaded comes back while the User speaks.
    func prepare()
    /// The Original Text; empty when there was no speech. `hints` are words that may come up.
    func transcribe(_ recording: Recording, hints: [String]) async throws -> String
}

/// How the Original Text is rewritten.
public enum RewriteMode: String, Sendable {
    /// Without fillers and mistakes, otherwise as it was said.
    case clean
    /// Clean, and organized by what it is: a task, a problem, a question, several requests or plain text.
    case structured
}

/// Turns the Original Text into the Final Text with an LLM.
@MainActor public protocol Rewriter: AnyObject {
    /// False until the User sets up an LLM; the Original Text is then what is wanted, not a failure.
    var isSetUp: Bool { get }
    /// How long the User should wait before getting the Original Text instead.
    func timeLimit(for mode: RewriteMode, length: Int) -> Duration
    /// `names` are the ones the speaker may have meant, spelled as they should be.
    func rewrite(_ original: String, mode: RewriteMode, names: [String]) async throws -> String
}

/// Finds the words a Dictation may contain.
@MainActor public protocol VocabularySource: AnyObject {
    /// `folder` is where the User is working; nil when it is not known.
    /// When its task is canceled it returns soon, with what it has found.
    func vocabulary(for folder: URL?) async -> Vocabulary
}

/// Where the text goes: whatever was focused when the Dictation started.
public struct Focus: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Claude Code or Codex in a terminal. They keep line breaks, but collapse long pastes.
        case agent
        /// A terminal with anything else in it, which may take a line break for Enter.
        case terminal
        case app
    }
    public let id: String
    public let kind: Kind
    /// The working directory, for terminals that report it.
    public let folder: URL?
    public init(id: String, kind: Kind, folder: URL? = nil) {
        self.id = id
        self.kind = kind
        self.folder = folder
    }
}

@MainActor public protocol Target: AnyObject {
    /// What has the focus now; nil when nothing can receive text.
    func focus() throws -> Focus?
    /// The same place as it is now, whatever is in front; nil when it was closed.
    func refreshed(_ focus: Focus) throws -> Focus?
    func insert(_ part: String, into focus: Focus) async throws
    /// Leaves a text that could not be inserted where the User can paste it.
    func copy(_ text: String)
}

/// What the voice indicator shows.
public enum Indicator: Equatable, Sendable {
    case hidden
    /// `mode` is nil for plain speech, which is only cleaned up when it is long.
    case recording(locked: Bool, mode: RewriteMode? = nil)
    case processing
    case inserted
    /// The LLM failed for this reason, so what was said went in as it was heard.
    case insertedOriginal(String)
    /// The Dictation ended without inserting its text, for this reason.
    case failed(String)
}

/// An error whose message is written for the User.
public struct UserError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
