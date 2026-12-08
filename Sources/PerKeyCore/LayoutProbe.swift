import Foundation
import Carbon.HIToolbox

/// Identifies a physical keyboard's layout from one key press.
///
/// The app never reads the character produced: it only knows which physical
/// key was pressed. Comparing that key with every installed layout tells which
/// layouts would produce the requested character there, using the same tables
/// macOS uses to type.
public enum LayoutProbe {
    /// On most layouts this sits on a different physical key, e.g. Shift+/ on
    /// US and Shift+' on Italian.
    public static let firstCharacter = "?"

    /// Used only when the first probe leaves ambiguous groups: `@` is Shift+2
    /// on US but Shift+' on UK, Option+ò on Italian.
    public static let secondCharacter = "@"

    /// Layout ids where `keyCode` produces `character` with any common
    /// modifier combination (none, Shift, Option, Shift+Option).
    public static func layouts(
        for keyCode: UInt16,
        character: String,
        among candidates: Set<String>? = nil
    ) -> [String] {
        InputSources.all()
            .filter { candidates == nil || candidates!.contains($0.id) }
            .compactMap { info in
                guard let source = InputSources.source(id: info.id) else { return nil }
                for shift in [false, true] {
                    for option in [false, true] {
                        if self.character(
                            keyCode: keyCode,
                            shift: shift,
                            option: option,
                            source: source
                        ) == character {
                            return info.id
                        }
                    }
                }
                return nil
            }
    }

    /// Translates a virtual key code with a specific layout.
    public static func character(
        keyCode: UInt16,
        shift: Bool,
        option: Bool,
        source: TISInputSource
    ) -> String? {
        guard let pointer = TISGetInputSourceProperty(
            source,
            kTISPropertyUnicodeKeyLayoutData
        ) else { return nil }

        var modifiers: Int = 0
        if shift { modifiers |= shiftKey }
        if option { modifiers |= optionKey }

        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return nil
            }
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 8)

            let status = UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDown),
                UInt32(modifiers >> 8),
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }
}
