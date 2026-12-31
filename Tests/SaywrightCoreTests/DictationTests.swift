import Foundation
import Testing
@testable import SaywrightCore

@MainActor @Suite(.timeLimit(.minutes(1))) struct DictationTests {
    let recorder = FakeRecorder()
    let transcriber = FakeTranscriber()
    let target = FakeTarget()
    let clock = TestClock()
    let rewriter: FakeRewriter
    let vocabulary: FakeVocabulary
    let history = History(file: nil)
    let engine: DictationEngine
    let shown = Shown()

    final class Shown { var all: [Indicator] = []; var last: Indicator? { all.last } }

    init() {
        rewriter = FakeRewriter(clock: clock)
        vocabulary = FakeVocabulary(clock: clock)
        rewriter.isSetUp = false // most tests are about what was heard; "Rewriting" turns it on
        engine = DictationEngine(recorder: recorder, transcriber: transcriber, rewriter: rewriter, target: target,
                                 vocabulary: vocabulary, history: history, clock: clock)
        engine.onIndicator = { [shown] in shown.all.append($0) }
    }

    /// Enough for the LLM.
    static let long = String(repeating: "cria um hook e testa ", count: 15) + "fim"

    func sayALot() {
        rewriter.isSetUp = true
        transcriber.result = .success(Self.long)
    }

    /// Holds the key for a second and lets go.
    func hold(_ key: KeyEvent = .down) {
        engine.handle(key, at: 0)
        engine.handle(.up, at: 1)
    }

    // MARK: Key

    @Test func holdingTheKeyInsertsWhatWasSaid() async {
        hold()
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
        #expect(shown.all == [.recording(locked: false), .processing, .inserted])
    }

    @Test func aTapLocksRecordingUntilTheNextTap() async {
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        #expect(recorder.isRecording)
        #expect(shown.last == .recording(locked: true))

        engine.handle(.down, at: 30)
        engine.handle(.up, at: 30.1)
        await engine.finishProcessing()
        #expect(!recorder.isRecording)
        #expect(target.text == "cria um hook")
    }

    @Test func theSpeechModelIsPreparedWhenTheKeyGoesDown() {
        engine.handle(.down, at: 0)
        #expect(transcriber.prepared == 1)
    }

    @Test func theKeyIsIgnoredWhileTheLastDictationIsProcessed() async {
        transcriber.gate.close()
        hold()
        await transcriber.gate.waitForArrival()
        engine.handle(.down, at: 2)
        engine.handle(.up, at: 3)
        #expect(!recorder.isRecording)
        transcriber.gate.open()
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
    }

    @Test func anotherDictationCanFollow() async {
        hold()
        await engine.finishProcessing()
        hold()
        await engine.finishProcessing()
        #expect(target.inserted == "cria um hook cria um hook ", "or the two would be glued together")
        #expect(history.entries.map(\.final) == ["cria um hook", "cria um hook"])
    }

    // MARK: Canceling

    @Test func escCancelsAHeldRecordingAndIsConsumed() async {
        engine.handle(.down, at: 0)
        #expect(engine.handle(.escape, at: 0.5))
        engine.handle(.up, at: 1)
        await engine.finishProcessing()
        #expect(recorder.canceled == 1)
        #expect(target.parts.isEmpty)
        #expect(shown.last == .hidden)
    }

    @Test func escCancelsALockedRecordingAndIsConsumed() {
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        #expect(engine.handle(.escape, at: 5))
        #expect(recorder.canceled == 1)
        #expect(shown.last == .hidden)
    }

    @Test func escWhileProcessingInsertsNothing() async {
        transcriber.gate.close()
        hold()
        await transcriber.gate.waitForArrival()
        #expect(engine.handle(.escape, at: 2))
        transcriber.gate.open()
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(shown.last == .hidden)
    }

    @Test func aDictationStartedAfterACancelIsNotDisturbedByTheOldOne() async {
        transcriber.gate.close()
        hold()
        await transcriber.gate.waitForArrival()
        engine.handle(.escape, at: 2)
        engine.handle(.down, at: 3)
        transcriber.gate.open()
        for _ in 0..<20 { await Task.yield() }
        #expect(recorder.isRecording)
        #expect(shown.last == .recording(locked: false))
        engine.handle(.up, at: 5)
        await engine.finishProcessing()
        #expect(target.parts.count == 1)
    }

    @Test func escReachesTheAppWhenThereIsNoDictation() async {
        #expect(!engine.handle(.escape, at: 0))
        hold()
        await engine.finishProcessing()
        #expect(!engine.handle(.escape, at: 5))
    }

    @Test func anotherKeyCancelsAHeldRecordingAndIsPassedOn() {
        engine.handle(.down, at: 0)
        #expect(!engine.handle(.otherKey, at: 0.2))
        #expect(recorder.canceled == 1)
        #expect(shown.last == .hidden)
    }

    /// A shortcut is pressed at once. Later it is a finger that slipped, and a minute of speech must not be lost to it.
    @Test(arguments: [(KeyEvent.otherKey, false), (.insertLast, true)]) func aKeyTouchedWhileSpeakingLosesNothing(key: KeyEvent, isKept: Bool) async {
        engine.handle(.down, at: 0)
        #expect(engine.handle(key, at: 5) == isKept)
        #expect(recorder.isRecording)
        engine.handle(.up, at: 10)
        await engine.finishProcessing()
        #expect(recorder.canceled == 0)
        #expect(target.text == "cria um hook")
    }

    @Test func typingWhileLockedKeepsRecording() {
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        #expect(!engine.handle(.otherKey, at: 1))
        #expect(recorder.isRecording)
    }

    /// Such as ⌘C, when the key is ⌘, or Shift+fn+↑.
    @Test(arguments: [KeyEvent.otherKey, .insertLast]) func aShortcutWithTheKeyWhileLockedKeepsRecording(key: KeyEvent) async {
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        engine.handle(.down, at: 5)
        #expect(!engine.handle(key, at: 5.1), "the app must get its shortcut")
        engine.handle(.up, at: 5.2)
        #expect(recorder.isRecording)
        #expect(shown.last == .recording(locked: true))

        engine.handle(.down, at: 9)
        engine.handle(.up, at: 9.1)
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
    }

    // MARK: A slow microphone

    @Test func nothingIsShownUntilTheMicrophoneRecords() {
        recorder.isSlow = true
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        engine.handle(.switchMode, at: 0.5)
        #expect(shown.all.isEmpty, "or the User would speak too soon")
        recorder.open()
        #expect(shown.all == [.recording(locked: true, mode: .structured)])
    }

    @Test func aMicrophoneThatFailsLateEndsTheDictation() async {
        recorder.isSlow = true
        recorder.startError = UserError("The microphone could not start")
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        recorder.open()
        #expect(shown.all == [.failed("The microphone could not start")])

        recorder.startError = nil
        recorder.isSlow = false
        hold()
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
    }

    @Test func aMicrophoneThatFailsAfterTheReleaseSaysWhy() async {
        recorder.isSlow = true
        recorder.startError = UserError("The microphone could not start")
        hold()
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(shown.last == .failed("The microphone could not start"))
    }

    // MARK: Inserting

    /// Starts a Dictation and lets another app come to the front while the User speaks.
    func speakWhileAnotherAppAppears(_ other: Focus? = Focus(id: "popup", kind: .app)) async {
        engine.handle(.down, at: 0)
        for _ in 0..<1000 where vocabulary.folders.isEmpty { await Task.yield() }
        target.current = other
        engine.handle(.up, at: 10)
        await engine.finishProcessing()
    }

    @Test(arguments: [Focus(id: "popup", kind: .app), Focus(id: "t2", kind: .agent), nil])
    func theTextGoesToWhereTheDictationStarted(other: Focus?) async {
        await speakWhileAnotherAppAppears(other)
        #expect(target.parts.map(\.focus) == ["t1"])
        #expect(shown.last == .inserted)
        #expect(target.copied.isEmpty)
    }

    /// Claude Code may have been closed meanwhile, and in a shell a line break is an Enter.
    @Test func whatRunsInTheTerminalIsLookedAtAgain() async {
        target.changed["t1"] = Focus(id: "t1", kind: .terminal)
        transcriber.result = .success("um\ndois")
        await speakWhileAnotherAppAppears()
        #expect(target.text == "um dois")
    }

    @Test func aTerminalThatWasClosedLeavesTheTextOnTheClipboard() async {
        target.changed["t1"] = .some(nil)
        await speakWhileAnotherAppAppears()
        #expect(target.parts.isEmpty, "not into whatever is in front")
        #expect(target.copied == ["cria um hook"])
        #expect(shown.last == .failed("The terminal was closed. Copied, paste with ⌘V"))
    }

    @Test func whenNothingWasFocusedAtTheStartItGoesToWhatIsFocusedAtTheEnd() async {
        target.current = nil
        await speakWhileAnotherAppAppears(Focus(id: "t2", kind: .agent))
        #expect(target.parts.map(\.focus) == ["t2"])
    }

    /// Ghostty was busy when the key went down. What is in front later may be anything.
    @Test func whenTheStartCouldNotBeReadTheTextIsCopied() async {
        target.focusError = UserError("Ghostty is not responding")
        engine.handle(.down, at: 0)
        for _ in 0..<1000 where vocabulary.folders.isEmpty { await Task.yield() }
        target.focusError = nil
        target.current = Focus(id: "popup", kind: .app)
        engine.handle(.up, at: 10)
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(target.copied == ["cria um hook"])
        #expect(shown.last == .failed("Ghostty is not responding. Copied, paste with ⌘V"))
    }

    @Test func escWhileInsertingDoesNotTouchTheClipboard() async {
        transcriber.gate.close()
        hold()
        await transcriber.gate.waitForArrival()
        target.error = UserError("no")
        engine.handle(.escape, at: 2)
        transcriber.gate.open()
        await engine.finishProcessing()
        #expect(target.copied.isEmpty)
    }

    /// Without bracketed paste, as in an old bash over ssh, every line break is an Enter.
    @Test(arguments: ["Objetivo: um\n\nRequisitos:\n- dois\n- três", "Objetivo: um\r\n\r\nRequisitos:\r\n- dois\r- três"])
    func anUnknownProgramInATerminalNeverGetsALineBreak(text: String) async {
        target.current = Focus(id: "t1", kind: .terminal)
        transcriber.result = .success(text)
        hold()
        await engine.finishProcessing()
        #expect(target.text == "Objetivo: um Requisitos: - dois - três")
    }

    @Test func aCodingAgentGetsLongTextInSmallParts() async {
        let text = "Objetivo: um\n\nRequisitos:\n- dois\n- três"
        transcriber.result = .success(text)
        hold()
        await engine.finishProcessing()
        #expect(target.text == text)
        #expect(target.parts.count > 1)
    }

    @Test func extraBlankLinesAreRemoved() async {
        transcriber.result = .success("um\n\n\n\ndois")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "um\n\ndois")
    }

    @Test func windowsLineBreaksBecomeUsualOnes() async {
        transcriber.result = .success("um\r\n\r\n\r\ndois\rtrês")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "um\n\ndois\ntrês")
    }

    @Test func extraBlankLinesFromTheLLMAreRemovedToo() async {
        sayALot()
        rewriter.result = .success("um\n\n\n\ndois")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "um\n\ndois")
    }

    @Test func otherAppsGetTheTextAtOnce() async {
        target.current = Focus(id: "notes", kind: .app)
        transcriber.result = .success("um\ndois\ntrês")
        hold()
        await engine.finishProcessing()
        #expect(target.parts.map(\.text) == ["um\ndois\ntrês "])
    }

    // MARK: Failing

    @Test func silenceInsertsNothing() async {
        transcriber.result = .success("  \n")
        hold()
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(shown.last == .failed("No speech heard"))
    }

    @Test func aFailedTranscriptionSaysWhy() async {
        transcriber.result = .failure(UserError("Whisper model not found"))
        hold()
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(shown.last == .failed("Whisper model not found"))
    }

    @Test func aMicrophoneThatCannotStartSaysWhy() {
        recorder.startError = UserError("Microphone permission is missing")
        engine.handle(.down, at: 0)
        #expect(shown.last == .failed("Microphone permission is missing"))
        #expect(!engine.handle(.escape, at: 1))
    }

    @Test func nothingToInsertIntoSaysSo() async {
        target.current = nil
        hold()
        await engine.finishProcessing()
        #expect(shown.last == .failed("No app to insert into. Copied, paste with ⌘V"))
        #expect(target.copied == ["cria um hook"])
    }

    @Test func aMissingPermissionToReadTheFocusSaysWhy() async {
        target.focusError = UserError("Allow Saywright to control Ghostty")
        hold()
        await engine.finishProcessing()
        #expect(shown.last == .failed("Allow Saywright to control Ghostty. Copied, paste with ⌘V"))
    }

    @Test func aFailedInsertionSaysWhy() async {
        target.error = UserError("Ghostty refused the text")
        hold()
        await engine.finishProcessing()
        #expect(shown.last == .failed("Ghostty refused the text. Copied, paste with ⌘V"))
        #expect(target.copied == ["cria um hook"])
    }

    // MARK: Rewriting

    @Test func theRewrittenTextIsInserted() async {
        sayALot()
        hold()
        await engine.finishProcessing()
        #expect(rewriter.received == [Self.long])
        #expect(target.text == "Crie um hook.")
        #expect(shown.last == .inserted)
    }

    @Test func withoutAnLLMTheOriginalTextIsInsertedAsUsual() async {
        hold()
        await engine.finishProcessing()
        #expect(rewriter.received.isEmpty)
        #expect(shown.last == .inserted)
    }

    @Test func aFailedLLMInsertsTheOriginalTextAndSaysWhy() async {
        sayALot()
        rewriter.result = .failure(UserError("No network"))
        hold()
        await engine.finishProcessing()
        #expect(target.text == Self.long)
        #expect(shown.last == .insertedOriginal("No network"))
    }

    @Test func anEmptyAnswerInsertsTheOriginalText() async {
        sayALot()
        rewriter.result = .success(" \n")
        hold()
        await engine.finishProcessing()
        #expect(target.text == Self.long)
        #expect(shown.last == .insertedOriginal("The LLM gave no text"))
    }

    @Test func aSlowLLMIsGivenUpAfterItsTimeLimit() async {
        sayALot()
        target.current = Focus(id: "notes", kind: .app)
        rewriter.delay = .seconds(10)
        hold()
        await clock.advance(by: .milliseconds(2900), sleepers: 2)
        #expect(target.parts.isEmpty)
        await clock.advance(by: .milliseconds(100), sleepers: 2)
        await engine.finishProcessing()
        #expect(target.text == Self.long)
        #expect(shown.last == .insertedOriginal("The LLM took too long"))
    }

    @Test func escWhileRewritingInsertsNothing() async {
        sayALot()
        rewriter.delay = .seconds(1)
        hold()
        await clock.advance(by: .milliseconds(500), sleepers: 2)
        #expect(engine.handle(.escape, at: 2))
        await engine.finishProcessing()
        #expect(target.parts.isEmpty)
        #expect(history.entries.isEmpty)
        #expect(shown.last == .hidden)
    }

    // MARK: History

    @Test func bothTextsAreKept() async {
        sayALot()
        hold()
        await engine.finishProcessing()
        #expect(history.entries.map(\.original) == [Self.long])
        #expect(history.entries.map(\.final) == ["Crie um hook."])
    }

    @Test func textThatCouldNotBeInsertedIsKept() async {
        target.current = nil
        hold()
        await engine.finishProcessing()
        #expect(history.entries.map(\.final) == ["cria um hook"])
    }

    @Test func silenceIsNotKept() async {
        transcriber.result = .success("")
        hold()
        await engine.finishProcessing()
        #expect(history.entries.isEmpty)
    }

    // MARK: Vocabulary

    @Test func theVocabularyComesFromTheFolderWhereTheDictationStarted() async {
        let folder = URL(filePath: "/projects/shop")
        target.current = Focus(id: "t1", kind: .agent, folder: folder)
        vocabulary.result = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: [])])
        hold()
        await engine.finishProcessing()
        #expect(vocabulary.folders == [folder])
        #expect(transcriber.hints == ["Vitest"])
    }

    @Test func knownMistakesAreFixedEvenWithoutAnLLM() async {
        vocabulary.result = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: ["vai teste"])])
        transcriber.result = .success("Roda o vai teste agora")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "Roda o Vitest agora")
    }

    @Test func theLLMGetsTheNamesTheUserMayHaveSaid() async {
        rewriter.isSetUp = true
        vocabulary.result = Vocabulary(repositoryNames: ["useAuthToken", "PaymentGateway"], mayShareRepositoryNames: true)
        transcriber.result = .success("corrige o use auth token " + Self.long)
        hold()
        await engine.finishProcessing()
        #expect(rewriter.names == ["useAuthToken"])
    }

    @Test func aFocusThatCannotBeReadDoesNotStopTheRecording() async {
        target.focusError = UserError("no")
        hold()
        await engine.finishProcessing()
        #expect(vocabulary.folders == [nil])
    }

    // MARK: Snippets

    @Test(arguments: [KeyEvent.down, .promptDown]) func theNameOfASnippetInsertsItsText(key: KeyEvent) async {
        vocabulary.result = Vocabulary(snippets: [Snippet(names: ["assinatura"], text: "Abraços,\nMarcos")])
        transcriber.result = .success("Assinatura.")
        hold(key)
        await engine.finishProcessing()
        #expect(target.text == "Abraços,\nMarcos")
        #expect(shown.last == .inserted)
        #expect(history.entries.map(\.original) == ["Assinatura."])
        #expect(history.entries.map(\.final) == ["Abraços,\nMarcos"])
    }

    @Test func aSnippetNeverGoesToTheLLM() async {
        rewriter.isSetUp = true
        let text = String(repeating: "Revise o código. ", count: 30) + "Fim"
        vocabulary.result = Vocabulary(snippets: [Snippet(names: ["revisão"], text: text)])
        transcriber.result = .success("Revisão")
        engine.handle(.down, at: 0)
        engine.handle(.switchMode, at: 0.5)
        engine.handle(.up, at: 1)
        await engine.finishProcessing()
        #expect(target.text == text)
        #expect(rewriter.received.isEmpty)
    }

    /// The dictionary may change the name of a snippet, or be what makes it right.
    @Test(arguments: ["next deploy", "Next.js deploy"]) func aSnippetIsFoundBeforeAndAfterTheDictionary(name: String) async {
        vocabulary.result = Vocabulary(dictionary: [DictionaryTerm(term: "Next.js", mistakes: ["next"])], snippets: [Snippet(names: [name], text: "vercel deploy")])
        transcriber.result = .success("Next deploy.")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "vercel deploy")
    }

    /// A line break can run a command there.
    @Test func aSnippetIsOneLineInATerminal() async {
        target.current = Focus(id: "t1", kind: .terminal)
        vocabulary.result = Vocabulary(snippets: [Snippet(names: ["limpar"], text: "git fetch\n\ngit status")])
        transcriber.result = .success("limpar")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "git fetch git status")
    }

    @Test func aSentenceWithTheNameOfASnippetGoesInAsItWasSaid() async {
        vocabulary.result = Vocabulary(snippets: [Snippet(names: ["assinatura"], text: "Marcos")])
        transcriber.result = .success("falta a assinatura do contrato")
        hold()
        await engine.finishProcessing()
        #expect(target.text == "falta a assinatura do contrato")
    }

    // MARK: Modes

    func dictate(words: Int, with key: KeyEvent = .down, pressing tabs: Int = 0) async {
        rewriter.isSetUp = true
        transcriber.result = .success(Array(repeating: "palavra", count: words).joined(separator: " "))
        engine.handle(key, at: 0)
        for _ in 0..<tabs { #expect(engine.handle(.switchMode, at: 0.5)) }
        engine.handle(.up, at: 1)
        await engine.finishProcessing()
    }

    @Test(arguments: [(KeyEvent.down, RewriteMode.clean), (.promptDown, .structured)])
    func shortSpeechGoesInAsItWasHeardAndLongSpeechIsRewritten(key: KeyEvent, mode: RewriteMode) async {
        rewriter.isSetUp = true
        rewriter.result = .success("Objetivo: um")
        for length in [250, 251] {
            transcriber.result = .success(String(repeating: "a", count: length))
            hold(key)
            await engine.finishProcessing()
        }
        #expect(rewriter.received.map(\.count) == [251])
        #expect(rewriter.modes == [mode])
        #expect(history.entries.map(\.final) == ["Objetivo: um", String(repeating: "a", count: 250)])
        #expect(shown.all.filter { $0 == .inserted }.count == 2)
    }

    /// The User says what it is with the key, so the app in front does not matter: a prompt may go to a web page.
    @Test(arguments: [Focus.Kind.app, .terminal, .agent]) func theKeyDecidesAndNotTheApp(kind: Focus.Kind) async {
        target.current = Focus(id: "x", kind: kind)
        await dictate(words: 100)
        await dictate(words: 100, with: .promptDown)
        #expect(rewriter.modes == [.clean, .structured])
    }

    @Test func thePromptKeyIsShown() async {
        await dictate(words: 5, with: .promptDown)
        #expect(shown.all.first == .recording(locked: false, mode: .structured))
        await dictate(words: 5)
        #expect(shown.all.suffix(3).first == .recording(locked: false), "it lasts one Dictation")
    }

    @Test(arguments: [KeyEvent.down, .promptDown]) func eitherKeyEndsALockedRecording(key: KeyEvent) async {
        sayALot()
        engine.handle(.promptDown, at: 0)
        engine.handle(.up, at: 0.1)
        #expect(shown.last == .recording(locked: true, mode: .structured))
        engine.handle(key, at: 30)
        engine.handle(.up, at: 30.1)
        await engine.finishProcessing()
        #expect(rewriter.modes == [.structured], "it is still the prompt that was started")
    }

    /// The names of the project come into play only then, and a short text never leaves the Mac.
    @Test func tabSendsShortSpeechToTheLLMToo() async {
        await dictate(words: 5)
        #expect(rewriter.received.isEmpty)
        await dictate(words: 5, pressing: 1)
        #expect(rewriter.modes == [.structured])
    }

    /// The first press asks for what the key would not do.
    @Test(arguments: [(KeyEvent.down, [RewriteMode.structured, .clean, .clean]), (.promptDown, [.clean, .structured, .structured])])
    func tabAsksForTheOtherModeThenForItsOwnThenForNone(key: KeyEvent, modes: [RewriteMode]) async {
        await dictate(words: 5, with: key, pressing: 1)
        await dictate(words: 5, with: key, pressing: 2)
        await dictate(words: 5, with: key, pressing: 3)
        await dictate(words: 100, with: key, pressing: 3)
        #expect(rewriter.modes == modes)
    }

    @Test func theChosenModeIsShownAndLastsOneDictation() async {
        await dictate(words: 5, pressing: 1)
        #expect(shown.all.contains(.recording(locked: false, mode: .structured)))
        await dictate(words: 5)
        #expect(rewriter.modes == [.structured])
    }

    @Test func theChosenModeSurvivesLocking() {
        engine.handle(.down, at: 0)
        engine.handle(.switchMode, at: 0.1)
        engine.handle(.up, at: 0.2)
        #expect(shown.last == .recording(locked: true, mode: .structured))
        engine.handle(.switchMode, at: 1)
        #expect(shown.last == .recording(locked: true, mode: .clean))
    }

    @Test func tabReachesTheAppWhenNothingIsRecorded() async {
        #expect(!engine.handle(.switchMode, at: 0))
        transcriber.gate.close()
        hold()
        #expect(!engine.handle(.switchMode, at: 2))
        transcriber.gate.open()
        await engine.finishProcessing()
    }

    @Test func structuringMayTakeLonger() async {
        rewriter.isSetUp = true
        rewriter.delay = .seconds(5)
        transcriber.result = .success(Array(repeating: "palavra", count: 100).joined(separator: " "))
        hold()
        await clock.advance(by: .seconds(5), sleepers: 2)
        await engine.finishProcessing()
        #expect(shown.last == .inserted)
    }

    // MARK: Inserting again

    @Test func theLastDictationCanBeInsertedAgain() async {
        hold()
        await engine.finishProcessing()
        target.parts = []
        engine.handle(.down, at: 10)
        #expect(engine.handle(.insertLast, at: 10.5), "or V would be typed")
        engine.handle(.up, at: 11)
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
        #expect(recorder.canceled == 1)
        #expect(history.entries.count == 1)
        #expect(shown.last == .inserted)
    }

    @Test func withNothingToInsertAgainItSaysSo() async {
        engine.handle(.down, at: 0)
        #expect(engine.handle(.insertLast, at: 0.5))
        await engine.finishProcessing()
        #expect(shown.last == .failed("Nothing dictated yet"))
    }

    @Test func vIsTypedWhenTheKeyIsNotHeld() {
        #expect(!engine.handle(.insertLast, at: 0))
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        #expect(!engine.handle(.insertLast, at: 1))
        #expect(recorder.isRecording)
    }

    // MARK: When something goes wrong

    @Test func aSlowProjectDoesNotHoldTheDictationBack() async {
        vocabulary.delay = .seconds(60)
        vocabulary.result = Vocabulary(dictionary: [DictionaryTerm(term: "Vitest", mistakes: ["vitas"])])
        transcriber.result = .success("roda o vitas")
        hold()
        await clock.advance(by: .milliseconds(300), sleepers: 2)
        for _ in 0..<1000 where target.parts.isEmpty { await Task.yield() }
        #expect(target.text == "roda o Vitest")
    }

    @Test func cancelingAlsoStopsReadingTheProject() async {
        vocabulary.delay = .seconds(60)
        engine.handle(.down, at: 0)
        for _ in 0..<1000 where clock.sleeping == 0 { await Task.yield() }
        engine.handle(.escape, at: 1)
        for _ in 0..<1000 where clock.sleeping > 0 { await Task.yield() }
        #expect(clock.sleeping == 0)
    }

    @Test func aRecordingThatCouldNotBeTranscribedCanBeTriedAgain() async {
        transcriber.result = .failure(UserError("Transcription failed"))
        hold()
        await engine.finishProcessing()
        transcriber.result = .success("cria um hook")
        engine.handle(.down, at: 10)
        engine.handle(.insertLast, at: 10.5)
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
        #expect(transcriber.recordings == Array(repeating: FakeRecorder.recording, count: 2))
    }

    @Test func aTranscribedRecordingIsNotTranscribedAgain() async {
        hold()
        await engine.finishProcessing()
        engine.handle(.down, at: 10)
        engine.handle(.insertLast, at: 10.5)
        await engine.finishProcessing()
        #expect(transcriber.recordings.count == 1)
    }

    @Test func aRecordingThatStopsByItselfIsInsertedAsFarAsItWent() async {
        engine.handle(.down, at: 0)
        engine.handle(.up, at: 0.1)
        engine.recordingStopped()
        await engine.finishProcessing()
        #expect(target.text == "cria um hook")
        #expect(shown.last == .inserted)
    }

    @Test func aRecorderThatStopsWithoutADictationChangesNothing() {
        engine.recordingStopped()
        #expect(shown.all.isEmpty)
    }
}
