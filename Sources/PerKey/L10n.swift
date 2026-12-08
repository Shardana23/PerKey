import Foundation

/// English is the base language of the app. Italian is used only when macOS
/// reports Italian as the language for this app.
///
/// macOS resolves this from the system language and from the per-app override
/// in System Settings (Language & Region → Applications), so a user on an
/// English system always sees English, and an Italian system sees Italian.
enum L10n {
    /// First language preferred by macOS for this app, e.g. "it-IT" or "en-US".
    static var systemLanguage: String {
        Locale.preferredLanguages.first?.lowercased() ?? "en"
    }

    static var isItalian: Bool {
        systemLanguage.hasPrefix("it")
    }

    /// Name of the interface language currently in use, for diagnostics.
    static var uiLanguage: String {
        isItalian ? "Italiano" : "English"
    }

    static func t(_ italian: String, _ english: String) -> String {
        isItalian ? italian : english
    }
}
