import Foundation
import SaywrightCore
import Security

/// Where long dictations are cleaned up and organized.
enum LLMService: String, CaseIterable {
    case groq, openRouter, local

    var title: String {
        switch self {
        case .groq: "Groq, free with a daily limit"
        case .openRouter: "OpenRouter, paid per use"
        case .local: "Local server, fully offline"
        }
    }

    /// Nil when it needs no key.
    var keyPage: String? {
        switch self {
        case .groq: "console.groq.com/keys"
        case .openRouter: "openrouter.ai/keys"
        case .local: nil
        }
    }
}

/// The User's choices: in the app's defaults, except the API keys, which are in the Keychain.
@MainActor final class Settings {
    /// Open weights, and fast on both services. Provisional until the evals pick one.
    static let hostedModel = "openai/gpt-oss-120b"
    static let defaultLocalModel = "qwen3.5:4b"

    private let defaults = UserDefaults.standard
    /// Read once: every read of the Keychain can ask the User.
    private var savedKeys: [LLMService: String] = [:]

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

    var service: LLMService {
        get { defaults.string(forKey: "llmService").flatMap(LLMService.init) ?? .groq }
        set { defaults.set(newValue.rawValue, forKey: "llmService") }
    }

    var localAddress: String {
        get { defaults.string(forKey: "localAddress") ?? "http://localhost:11434/v1" }
        set { defaults.set(newValue, forKey: "localAddress") }
    }

    var localModel: String {
        get { defaults.string(forKey: "localModel") ?? Self.defaultLocalModel }
        set { defaults.set(newValue, forKey: "localModel") }
    }

    /// Repositories inside these folders may send names of files and symbols to the LLM. None by default.
    var sharedFolders: [URL] {
        get { (defaults.stringArray(forKey: "sharedFolders") ?? []).map { URL(filePath: $0) } }
        set { defaults.set(newValue.map(\.path), forKey: "sharedFolders") }
    }

    /// Empty when there is none.
    func apiKey(for service: LLMService) -> String {
        if let key = savedKeys[service] { return key }
        let key = Keychain.read(service) ?? ""
        savedKeys[service] = key
        return key
    }

    func setAPIKey(_ key: String, for service: LLMService) throws {
        try Keychain.write(key, service)
        savedKeys[service] = key
    }

    /// Whether the chosen service still needs a key.
    var lacksAPIKey: Bool { service.keyPage != nil && apiKey(for: service).isEmpty }

    var llm: LLMConfig {
        switch service {
        case .groq: LLMConfig(server: .groq(key: apiKey(for: .groq)), model: Self.hostedModel)
        case .openRouter: LLMConfig(server: .openRouter(key: apiKey(for: .openRouter)), model: Self.hostedModel)
        case .local: LLMConfig(server: .local(address: localAddress), model: localModel)
        }
    }
}

private enum Keychain {
    private static func item(_ service: LLMService) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "io.github.marcostulioo.saywright",
            kSecAttrAccount: "\(service.rawValue.lowercased())-api-key",
        ]
    }

    static func read(_ service: LLMService) -> String? {
        var result: CFTypeRef?
        let query = item(service).merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty key removes it.
    static func write(_ key: String, _ service: LLMService) throws {
        let item = item(service)
        let value = [kSecValueData: Data(key.utf8)]
        // Changed in place, so that the old key is not lost if the new one is refused.
        var status = key.isEmpty ? SecItemDelete(item as CFDictionary) : SecItemUpdate(item as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = key.isEmpty ? errSecSuccess : SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw UserError("The Keychain refused the change (\(status))") }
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
