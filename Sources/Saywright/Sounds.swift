import AppKit
import SaywrightCore

/// Short sounds for the start and the end of a recording, for when the User looks elsewhere.
@MainActor final class Sounds {
    private let start = NSSound(named: "Tink")
    private let end = NSSound(named: "Pop")
    private let failure = NSSound(named: "Basso")
    private var wasRecording = false

    init() { [start, end, failure].forEach { $0?.volume = 0.3 } }

    func play(for state: Indicator, isOn: Bool) {
        let isRecording = if case .recording = state { true } else { false }
        defer { wasRecording = isRecording }
        guard isOn else { return }
        if isRecording, !wasRecording { start?.play() }
        if case .processing = state, wasRecording { end?.play() }
        if case .failed = state { failure?.play() }
    }
}
