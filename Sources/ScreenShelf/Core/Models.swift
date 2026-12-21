import Foundation

enum Category: String, CaseIterable, Codable, Identifiable, Sendable {
    case video = "Видео"
    case code = "Код"
    case chats = "Переписки"
    case money = "Деньги"
    case social = "Соцсети"
    case other = "Прочее"

    var id: String { rawValue }
}

struct AppInfo: Equatable, Sendable {
    let short: String
    let bundleID: String
}

struct OCRLine: Equatable, Sendable {
    let text: String
    /// Высота строки (доля высоты кадра). Крупный текст = заголовки.
    let height: Double
}

struct Job: Sendable {
    let url: URL
    let app: AppInfo?
    let placeholderID: UUID
}

struct HistoryItem: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var originalName: String
    var currentURL: URL
    var category: Category
    var app: String?
    var date: Date
    var isVideo: Bool
    var duration: Double?
    var failed: Bool = false
    var errorText: String?
    /// Закреплён наверху полочки и не вытесняется новыми скринами (nil — у старых записей).
    var pinned: Bool?
    /// Распознанный текст для поиска — без номеров карт, телефонов, почт и токенов.
    var searchText: String?

    var isPinned: Bool { pinned == true }

    var displayName: String { currentURL.lastPathComponent }
    var baseName: String { currentURL.deletingPathExtension().lastPathComponent }
    /// Имя для глаз: без расширения и дефисов. Файл на диске называется по-прежнему (см. displayName).
    var title: String { Self.title(fromBase: baseName) }

    static func title(fromBase base: String) -> String {
        // Дата и длительность из имени повторяют вторую строку карточки — убираем.
        var text = base.replacing(#/-\d{4}-\d{2}-\d{2}-\d{4}(-(\d+ч)?(\d+м)?(\d+с)?)?(-\d+)?$/#, with: "")
        if text.isEmpty { text = base }
        // Дефис между цифрами — часть даты или номера, остальные — просто пробелы.
        text = text.replacing(#/(?<before>\D)-|-(?<after>\D)/#) { match in
            "\(match.output.before ?? "") \(match.output.after ?? "")"
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    var originalBase: String { (originalName as NSString).deletingPathExtension }
}
