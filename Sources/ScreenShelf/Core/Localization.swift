import Foundation
import os

/// Interface language. The choice itself is stored in AppState.language (@Observable),
/// so everything that reads `tr` or `Phrase.text` redraws right after a switch.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case russian = "ru"
    case english = "en"

    var id: String { rawValue }

    /// The name in the language itself, the same in any interface.
    var title: String {
        switch self {
        case .russian: "Русский"
        case .english: "English"
        }
    }

    var other: AppLanguage { self == .russian ? .english : .russian }

    /// Language at launch: saved → Russian for upgrades from the Russian-only version → system language.
    static func initial(saved: String?, isUpgrade: Bool, systemLanguage: String?) -> AppLanguage {
        if let saved = saved.flatMap(AppLanguage.init(rawValue:)) { return saved }
        if isUpgrade { return .russian }
        return systemLanguage?.lowercased().split(whereSeparator: { "-_".contains($0) }).first == "ru"
            ? .russian : .english
    }

    /// A copy of the choice for background tasks (file names). Only AppState changes it.
    private static let mirror = OSAllocatedUnfairLock(initialState: AppLanguage.russian)
    static func updateMirror(_ language: AppLanguage) { mirror.withLock { $0 = language } }

    /// Current language. On the main thread it reads AppState so SwiftUI tracks the dependency.
    static var current: AppLanguage {
        guard Thread.isMainThread else { return mirror.withLock { $0 } }
        return MainActor.assumeIsolated { AppState.shared.language }
    }
}

/// One phrase in two languages. Store this instead of a plain string when the text
/// stays on screen (toast, error, window title) and may outlive a language switch.
struct Phrase: Equatable, Sendable {
    let ru: String
    let en: String

    init(_ ru: String, _ en: String) {
        self.ru = ru
        self.en = en
    }

    /// Same in both languages: a file name or a system error message.
    init(verbatim text: String) {
        self.init(text, text)
    }

    func text(in language: AppLanguage) -> String { language == .russian ? ru : en }

    var text: String { text(in: .current) }

    /// A number with a noun in the right plural form: 1 screenshot, 2 screenshots (Russian has three forms).
    static func count(_ n: Int, ru: (one: String, few: String, many: String),
                      en: (one: String, other: String)) -> Phrase {
        let mod10 = abs(n) % 10, mod100 = abs(n) % 100
        let word: String
        if mod10 == 1 && mod100 != 11 {
            word = ru.one
        } else if (2...4).contains(mod10) && !(12...14).contains(mod100) {
            word = ru.few
        } else {
            word = ru.many
        }
        return Phrase("\(n) \(word)", "\(n) \(abs(n) == 1 ? en.one : en.other)")
    }

    static func screenshots(_ n: Int) -> Phrase {
        count(n, ru: ("скрин", "скрина", "скринов"), en: ("screenshot", "screenshots"))
    }
}

/// An error with a human-readable text in both languages.
protocol PhraseError: Error {
    var phrase: Phrase { get }
}

/// Interface string in the current language: tr("Готово", "Done").
func tr(_ ru: String, _ en: String) -> String {
    Phrase(ru, en).text
}
