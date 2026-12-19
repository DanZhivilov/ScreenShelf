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
    var originalBase: String { (originalName as NSString).deletingPathExtension }
}
