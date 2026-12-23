import Foundation
import os

/// Язык интерфейса. Сам выбор хранится в AppState.language (@Observable) —
/// поэтому всё, что читает `tr` или `Phrase.text`, перерисовывается сразу после переключения.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case russian = "ru"
    case english = "en"

    var id: String { rawValue }

    /// Название на самом этом языке — одинаковое при любом интерфейсе.
    var title: String {
        switch self {
        case .russian: "Русский"
        case .english: "English"
        }
    }

    var other: AppLanguage { self == .russian ? .english : .russian }

    /// Какой язык ставить при запуске: сохранённый → русский тем, кто обновился со старой версии → язык системы.
    static func initial(saved: String?, isUpgrade: Bool, systemLanguage: String?) -> AppLanguage {
        if let saved = saved.flatMap(AppLanguage.init(rawValue:)) { return saved }
        if isUpgrade { return .russian }
        return systemLanguage?.lowercased().split(whereSeparator: { "-_".contains($0) }).first == "ru"
            ? .russian : .english
    }

    /// Копия выбора для фоновых задач (имена файлов). Меняет её только AppState.
    private static let mirror = OSAllocatedUnfairLock(initialState: AppLanguage.russian)
    static func updateMirror(_ language: AppLanguage) { mirror.withLock { $0 = language } }

    /// Текущий язык. На главном потоке читает AppState, чтобы SwiftUI заметил зависимость.
    static var current: AppLanguage {
        guard Thread.isMainThread else { return mirror.withLock { $0 } }
        return MainActor.assumeIsolated { AppState.shared.language }
    }
}

/// Одна фраза на двух языках. Хранить нужно её, а не готовую строку, если текст
/// остаётся на экране (плашка, ошибка, заголовок окна) и может пережить смену языка.
struct Phrase: Equatable, Sendable {
    let ru: String
    let en: String

    init(_ ru: String, _ en: String) {
        self.ru = ru
        self.en = en
    }

    /// Одинаково на обоих языках: имя файла, текст системной ошибки.
    init(verbatim text: String) {
        self.init(text, text)
    }

    func text(in language: AppLanguage) -> String { language == .russian ? ru : en }

    var text: String { text(in: .current) }

    /// Число со словом: 1 скрин, 2 скрина, 5 скринов / 1 screenshot, 2 screenshots.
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

/// Ошибка с текстом для человека на обоих языках.
protocol PhraseError: Error {
    var phrase: Phrase { get }
}

/// Строка интерфейса на текущем языке: tr("Готово", "Done").
func tr(_ ru: String, _ en: String) -> String {
    Phrase(ru, en).text
}
