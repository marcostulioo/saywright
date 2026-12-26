import Foundation
import SaywrightCore

/// The User's choices, in the app's defaults.
@MainActor final class Settings {
    private let defaults = UserDefaults.standard

    var chord: KeyChord {
        get { defaults.string(forKey: "dictationKey").flatMap(KeyChord.init) ?? .shiftFn }
        set { defaults.set(newValue.rawValue, forKey: "dictationKey") }
    }
}

extension KeyChord {
    var title: String {
        switch self {
        case .shiftFn: "Shift + fn"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        }
    }
}
