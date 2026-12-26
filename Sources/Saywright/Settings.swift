import Foundation
import SaywrightCore
import Security

/// The User's choices: in the app's defaults, except the API key, which is in the Keychain.
@MainActor final class Settings {
    static let openRouter = URL(string: "https://openrouter.ai/api/v1")!
    /// Open weights, and served without data retention by fast providers. Provisional until the evals pick one.
    static let openRouterModel = "openai/gpt-oss-120b"

    private let defaults = UserDefaults.standard
    /// Read once: every read of the Keychain can ask the User.
    private lazy var savedKey = Keychain.read()

    var chord: KeyChord {
        get { defaults.string(forKey: "dictationKey").flatMap(KeyChord.init) ?? .shiftFn }
        set { defaults.set(newValue.rawValue, forKey: "dictationKey") }
    }

    var language: SpokenLanguage {
        get { defaults.string(forKey: "language").flatMap(SpokenLanguage.init) ?? .portuguese }
        set { defaults.set(newValue.rawValue, forKey: "language") }
    }

    /// The Core Audio identifier of the chosen microphone; nil for the system's.
    var microphoneID: String? {
        get { defaults.string(forKey: "microphoneID") }
        set { defaults.set(newValue, forKey: "microphoneID") }
    }

    var playsSounds: Bool {
        get { defaults.object(forKey: "playsSounds") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "playsSounds") }
    }

    var usesLocalLLM: Bool {
        get { defaults.bool(forKey: "usesLocalLLM") }
        set { defaults.set(newValue, forKey: "usesLocalLLM") }
    }

    var localAddress: String {
        get { defaults.string(forKey: "localAddress") ?? "http://localhost:11434/v1" }
        set { defaults.set(newValue, forKey: "localAddress") }
    }

    var localModel: String {
        get { defaults.string(forKey: "localModel") ?? "qwen3.5:4b" }
        set { defaults.set(newValue, forKey: "localModel") }
    }

    /// Repositories inside these folders may send names of files and symbols to the LLM. None by default.
    var sharedFolders: [URL] {
        get { (defaults.stringArray(forKey: "sharedFolders") ?? []).map { URL(filePath: $0) } }
        set { defaults.set(newValue.map(\.path), forKey: "sharedFolders") }
    }

    var hasAPIKey: Bool { savedKey?.isEmpty == false }

    func setAPIKey(_ key: String) throws {
        try Keychain.write(key)
        savedKey = key
    }

    var llm: LLMConfig {
        if usesLocalLLM, let url = URL(string: localAddress) { return LLMConfig(baseURL: url, model: localModel, apiKey: nil) }
        return LLMConfig(baseURL: Self.openRouter, model: Self.openRouterModel, apiKey: savedKey)
    }
}

private enum Keychain {
    private static var item: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "io.github.marcostulioo.saywright",
            kSecAttrAccount: "openrouter-api-key",
        ]
    }

    static func read() -> String? {
        var result: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty key removes it.
    static func write(_ key: String) throws {
        SecItemDelete(item as CFDictionary)
        guard !key.isEmpty else { return }
        let status = SecItemAdd(item.merging([kSecValueData: Data(key.utf8)]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw UserError("The Keychain refused the key (\(status))") }
    }
}

extension SpokenLanguage {
    var title: String {
        switch self {
        case .portuguese: "Portuguese, with English terms"
        case .english: "English"
        case .automatic: "Automatic"
        }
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
