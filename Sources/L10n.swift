import Foundation

/// Chosen in Settings. System: Turkish on Turkish systems, English otherwise.
enum Language: String, CaseIterable {
    case system, tr, en

    /// Language names are written in their own language.
    var title: String {
        switch self {
        case .system: L("Sistem", "System")
        case .tr: "Türkçe"
        case .en: "English"
        }
    }

    static var saved: Language { Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system }
}

var isTurkish: Bool {
    switch Language.saved {
    case .system: Bundle.main.preferredLocalizations.first?.hasPrefix("tr") ?? false
    case .tr: true
    case .en: false
    }
}

func L(_ tr: String, _ en: String) -> String { isTurkish ? tr : en }

/// "%40" in Turkish, "40%" in English.
func pct(_ value: Double) -> String { isTurkish ? "%\(Int(value.rounded()))" : "\(Int(value.rounded()))%" }

/// In app lists, running apps below 1% show as "<1%".
func appPct(_ value: Double) -> String { value < 0.5 ? "<" + pct(1) : pct(value) }

/// Built-in preset names are stored in Turkish (icons and transitions rely on them); only the display is translated.
func presetName(_ name: String) -> String {
    let english = ["Dengeli": "Balanced", "Serin": "Cool", "Tam güç": "Full power", "Serin eller": "Cool hands", "Yeni preset": "New preset"]
    return isTurkish ? name : english[name] ?? name
}
