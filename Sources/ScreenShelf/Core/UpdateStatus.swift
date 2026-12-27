import Foundation

/// What is known about updates right now: one line in the menu and in Settings.
enum UpdateStatus: Equatable {
    /// Nobody has asked GitHub lately.
    case unknown
    case checking
    case latest
    case available(String)
    case installing(String)
    /// Not the same as "up to date".
    case failed(Updater.CheckError)

    /// Only a new version calls for a click.
    var isProminent: Bool {
        if case .available = self { return true }
        return false
    }

    func text(version: String) -> Phrase {
        switch self {
        case .unknown: Phrase("Обновления ещё не проверялись", "Updates haven’t been checked yet")
        case .checking: Phrase("Проверяю обновления…", "Checking for updates…")
        case .latest: Phrase("У тебя последняя версия, \(version)", "You’re up to date: \(version)")
        case let .available(new): Phrase("Обновить до \(new)", "Update to \(new)")
        case let .installing(new): Phrase("Устанавливаю \(new)…", "Installing \(new)…")
        case .failed(.network): Phrase("Не удалось проверить обновления: нет сети", "Couldn’t check for updates: no connection")
        case .failed(.badResponse): Phrase("Не удалось проверить обновления: GitHub не ответил", "Couldn’t check for updates: no answer from GitHub")
        }
    }
}
