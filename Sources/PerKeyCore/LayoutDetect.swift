import Foundation

/// Guesses the layout of a keyboard from what the hardware exposes.
///
/// Most keyboards do not report their language, so this is only a starting
/// proposal: the setup wizard always asks for confirmation.
public enum LayoutDetect {
    /// USB HID country codes -> macOS layout ids, best candidate first.
    private static let countryCandidates: [Int: [String]] = [
        1: ["com.apple.keylayout.Arabic"],
        2: ["com.apple.keylayout.Belgian"],
        3: ["com.apple.keylayout.Canadian"],
        4: ["com.apple.keylayout.Canadian-CSA"],
        5: ["com.apple.keylayout.Czech"],
        6: ["com.apple.keylayout.Danish"],
        7: ["com.apple.keylayout.Finnish"],
        8: ["com.apple.keylayout.French"],
        9: ["com.apple.keylayout.German"],
        10: ["com.apple.keylayout.Greek"],
        11: ["com.apple.keylayout.Hebrew"],
        12: ["com.apple.keylayout.Hungarian"],
        13: ["com.apple.keylayout.US"],
        14: ["com.apple.keylayout.Italian-Pro", "com.apple.keylayout.Italian"],
        15: ["com.apple.keylayout.Japanese"],
        16: ["com.apple.keylayout.Korean"],
        17: ["com.apple.keylayout.LatinAmerican"],
        18: ["com.apple.keylayout.Dutch"],
        19: ["com.apple.keylayout.Norwegian"],
        20: ["com.apple.keylayout.Persian"],
        21: ["com.apple.keylayout.Polish"],
        22: ["com.apple.keylayout.Portuguese"],
        23: ["com.apple.keylayout.Russian"],
        24: ["com.apple.keylayout.Slovak"],
        25: ["com.apple.keylayout.Spanish-ISO", "com.apple.keylayout.Spanish"],
        26: ["com.apple.keylayout.Swedish-Pro", "com.apple.keylayout.Swedish"],
        27: ["com.apple.keylayout.SwissFrench"],
        28: ["com.apple.keylayout.SwissGerman"],
        29: ["com.apple.keylayout.Taiwanese"],
        30: ["com.apple.keylayout.Turkish-QWERTY-PC"],
        31: ["com.apple.keylayout.British"],
        32: ["com.apple.keylayout.US"],
        33: ["com.apple.keylayout.Yugoslavian"],
        34: ["com.apple.keylayout.Turkish"],
    ]

    private static let nameCandidates: [(String, [String])] = [
        ("italian", ["com.apple.keylayout.Italian-Pro", "com.apple.keylayout.Italian"]),
        ("british", ["com.apple.keylayout.British"]),
        ("uk layout", ["com.apple.keylayout.British"]),
        ("german", ["com.apple.keylayout.German"]),
        ("french", ["com.apple.keylayout.French"]),
        ("spanish", ["com.apple.keylayout.Spanish-ISO", "com.apple.keylayout.Spanish"]),
        ("swedish", ["com.apple.keylayout.Swedish-Pro"]),
        ("portuguese", ["com.apple.keylayout.Portuguese"]),
        ("russian", ["com.apple.keylayout.Russian"]),
        ("us layout", ["com.apple.keylayout.US"]),
        ("american", ["com.apple.keylayout.US"]),
        ("ansi", ["com.apple.keylayout.US"]),
    ]

    public static func countryName(_ code: Int) -> String? {
        guard code > 0, let first = countryCandidates[code]?.first else { return nil }
        let known: [Int: String] = [
            1: "Arabic", 2: "Belgian", 3: "Canadian", 4: "Canadian French",
            5: "Czech", 6: "Danish", 7: "Finnish", 8: "French", 9: "German",
            10: "Greek", 11: "Hebrew", 12: "Hungarian", 13: "ISO", 14: "Italian",
            15: "Japanese", 16: "Korean", 17: "Latin American", 18: "Dutch",
            19: "Norwegian", 20: "Persian", 21: "Polish", 22: "Portuguese",
            23: "Russian", 24: "Slovak", 25: "Spanish", 26: "Swedish",
            27: "Swiss French", 28: "Swiss German", 29: "Taiwanese",
            30: "Turkish Q", 31: "UK", 32: "US", 33: "Yugoslavian", 34: "Turkish F",
        ]
        _ = first
        return known[code]
    }

    /// Layouts that ship with macOS as generic hardware defaults. An Italian
    /// user whose Mac is still on one of these is almost certainly typing on an
    /// Italian keyboard, so the system language is a better proposal.
    private static let genericLayoutIDs: Set<String> = [
        "com.apple.keylayout.US",
        "com.apple.keylayout.USExtended",
        "com.apple.keylayout.ABC",
        "com.apple.keylayout.ABC-AZERTY",
        "com.apple.keylayout.ABC-QWERTZ",
        "com.apple.keylayout.ISO",
    ]

    private static func preferredLayout(for language: String?) -> [String] {
        guard let language = language?.lowercased() else { return [] }
        if language.hasPrefix("it") {
            return ["com.apple.keylayout.Italian-Pro", "com.apple.keylayout.Italian"]
        }
        return []
    }

    public static func guess(
        for device: DeviceInfo,
        available: [InputSourceInfo],
        current: String?,
        language: String? = nil
    ) -> String? {
        let ids = Set(available.map(\.id))

        // The built-in keyboard is already using the layout chosen in macOS,
        // unless it is still on a generic one and the system language points to
        // a specific layout (e.g. Italian on an Italian Mac).
        if device.builtIn {
            let preferred = preferredLayout(for: language).first { ids.contains($0) }
            if let current, ids.contains(current), !current.isEmpty {
                if preferred != nil, genericLayoutIDs.contains(current) {
                    return preferred
                }
                return current
            }
            if let preferred { return preferred }
        }

        for candidate in countryCandidates[device.countryCode] ?? [] where ids.contains(candidate) {
            return candidate
        }

        let name = device.name.lowercased()
        for (needle, candidates) in nameCandidates where name.contains(needle) {
            for candidate in candidates where ids.contains(candidate) {
                return candidate
            }
        }

        // Nothing declared by the hardware: propose the layout currently in
        // use, so the user has a sensible default to confirm.
        if let current, ids.contains(current), !current.isEmpty {
            return current
        }

        // An ANSI keyboard sold without a country code is almost always US.
        if device.countryCode == 0, device.name.isEmpty {
            return nil
        }
        return nil
    }

    /// Short description shown next to the proposal, e.g. "US (country code)".
    public static func evidence(for device: DeviceInfo) -> String? {
        if device.builtIn { return "current macOS layout" }
        if let country = countryName(device.countryCode) {
            return "hardware reports \(country)"
        }
        return nil
    }
}
