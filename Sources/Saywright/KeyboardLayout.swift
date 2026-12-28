import Carbon

/// The layout in use, or the one behind an input method such as the Japanese one.
@MainActor func currentKeyboardLayout() -> Data? {
    TISCopyCurrentKeyboardLayoutInputSource().flatMap { keyboardLayout(of: $0.takeRetainedValue()) }
}

@MainActor func keyboardLayout(of source: TISInputSource) -> Data? {
    TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map {
        Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data
    }
}

/// The key that types `character` while ⌘ is held. ⌘V is another key on Dvorak, and there are layouts that
/// change only while ⌘ is held.
func keyCode(typing character: Character, in layout: Data?) -> CGKeyCode? {
    (0..<128).first { typed(by: $0, with: cmdKey, in: layout) == String(character) }
}

/// What is written on a key, for the User.
func keyName(_ code: Int64, in layout: Data?) -> String {
    if let name = namedKeys[Int(code)] { return name }
    let text = typed(by: CGKeyCode(truncatingIfNeeded: code), with: 0, in: layout)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) ?? ""
    return text.isEmpty ? "Key \(code)" : text.uppercased()
}

private let namedKeys: [Int: String] = [
    kVK_Space: "Space", kVK_Return: "Return", kVK_ANSI_KeypadEnter: "Enter", kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete",
    kVK_Escape: "Esc", kVK_Tab: "Tab", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
    kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
    kVK_F19: "F19", kVK_F20: "F20",
]

private func typed(by code: CGKeyCode, with modifiers: Int, in layout: Data?) -> String? {
    layout?.withUnsafeBytes { bytes in
        guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
        var deadKeys: UInt32 = 0
        var length = 0
        var typed = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(keys, UInt16(code), UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, typed.count, &length, &typed)
        return status == noErr ? String(utf16CodeUnits: typed, count: length) : nil
    }
}
