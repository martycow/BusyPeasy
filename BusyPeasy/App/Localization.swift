import Foundation

/// The text in the app's language.
///
/// The interface is written in Russian, and the Russian text is the key of the translation table
/// (`en.lproj/Localizable.strings`, made by `tools/l10n/make.py`). SwiftUI looks up the literals it takes
/// (`Text("…")`, `Button("…")`) by itself; every other Russian string goes through this function.
/// A text without a translation is returned as it is.
nonisolated func L(_ key: String) -> String {
    Loc.isRussian ? key : Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// The language the app runs in. It is fixed at launch: macOS picks it from the system languages, or from the
/// user's choice in the settings (stored in `AppleLanguages` for this app only).
nonisolated enum Loc {
    /// "ru" or "en".
    static let language: String = {
        let picked = Bundle.main.preferredLocalizations.first ?? "ru"
        return picked.hasPrefix("ru") ? "ru" : "en"
    }()

    static let isRussian = language == "ru"

    /// The user's choice: "" = as in the system, "ru", "en".
    static var choice: String {
        guard let list = UserDefaults.standard.array(forKey: "AppleLanguages") as? [String],
              UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] != nil,
              let first = list.first else { return "" }
        return first.hasPrefix("ru") ? "ru" : "en"
    }

    /// The choice this launch started with.
    static let launchChoice: String = choice

    /// Saves the choice. It takes effect the next time the app starts.
    static func choose(_ code: String) {
        if code.isEmpty {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        }
    }

    /// A text of a built-in widget (a name, a label, a static text layer): translated when it has Russian letters
    /// and the app is not in Russian. Templates are translated whole, so `{{…}}` parts keep their place.
    static func preset(_ text: String) -> String {
        guard !isRussian, text.unicodeScalars.contains(where: { $0.value >= 0x400 && $0.value <= 0x4FF }) else { return text }
        return L(text)
    }
}
