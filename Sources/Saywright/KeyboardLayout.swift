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
    guard let layout else { return nil }
    return layout.withUnsafeBytes { bytes in
        guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
        return (0..<128).first { code in
            var deadKeys: UInt32 = 0
            var length = 0
            var typed = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(keys, UInt16(code), UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, typed.count, &length, &typed)
            return status == noErr && String(utf16CodeUnits: typed, count: length) == String(character)
        }
    }
}
