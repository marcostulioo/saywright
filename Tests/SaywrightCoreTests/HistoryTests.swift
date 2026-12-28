import Foundation
import Testing
@testable import SaywrightCore

@MainActor struct HistoryTests {
    final class Now { var date = Date(timeIntervalSince1970: 1_000_000) }
    let now = Now()
    let file = FileManager.default.temporaryDirectory.appending(path: "saywright-\(UUID().uuidString)/history.json")

    func open() -> History { History(file: file, now: { [now] in now.date }) }

    @Test func theNewestComesFirst() {
        let history = open()
        history.add(original: "um", final: "Um.")
        history.add(original: "dois", final: "Dois.")
        #expect(history.entries.map(\.final) == ["Dois.", "Um."])
    }

    @Test func itSurvivesARestart() {
        open().add(original: "um", final: "Um.")
        #expect(open().entries.map(\.original) == ["um"])
    }

    @Test func entriesLeaveAfterSevenDays() {
        open().add(original: "velho", final: "velho")
        now.date += 6 * 86_400
        let history = open()
        history.add(original: "novo", final: "novo")
        #expect(history.entries.count == 2)
        now.date += 86_400
        #expect(open().entries.map(\.final) == ["novo"])
    }

    @Test func oldEntriesAlsoLeaveTheFile() throws {
        open().add(original: "segredo", final: "segredo")
        now.date += 8 * 86_400
        _ = open()
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("segredo"))
    }

    /// The app can stay open for weeks without a Dictation.
    @Test func oldEntriesLeaveTheFileWhileTheAppKeepsRunning() throws {
        let history = open()
        history.add(original: "segredo", final: "segredo")
        now.date += 8 * 86_400
        history.removeExpired()
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("segredo"))
    }

    @Test func entriesLeaveWhileTheAppKeepsRunning() {
        let history = open()
        history.add(original: "velho", final: "velho")
        now.date += 8 * 86_400
        #expect(history.entries.isEmpty)
    }

    @Test func onlyTheUserCanReadTheFile() throws {
        open().add(original: "um", final: "um")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func clearingRemovesEverything() {
        let history = open()
        history.add(original: "um", final: "um")
        history.clear()
        #expect(history.entries.isEmpty)
        #expect(open().entries.isEmpty)
    }

    @Test func aBrokenFileStartsAnEmptyHistory() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        #expect(open().entries.isEmpty)
    }
}
