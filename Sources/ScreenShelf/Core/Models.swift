import Foundation

enum Category: String, CaseIterable, Codable, Identifiable, Sendable {
    case video = "Видео"
    case code = "Код"
    case chats = "Переписки"
    case money = "Деньги"
    case social = "Соцсети"
    case other = "Прочее"

    var id: String { rawValue }

    /// For display. rawValue is saved to files and must not change.
    var title: String {
        switch self {
        case .video: tr("Видео", "Video")
        case .code: tr("Код", "Code")
        case .chats: tr("Переписки", "Chats")
        case .money: tr("Деньги", "Money")
        case .social: tr("Соцсети", "Social")
        case .other: tr("Прочее", "Other")
        }
    }
}

struct AppInfo: Equatable, Sendable {
    let short: String
    let bundleID: String
}

struct OCRLine: Equatable, Sendable {
    let text: String
    /// Line height (fraction of the frame height). Large text means headings.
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
    /// Pinned to the top of the shelf and never pushed out by new screenshots (nil in old records).
    var pinned: Bool?
    /// Recognized text for search, without card numbers, phones, emails and tokens.
    var searchText: String?

    /// The file never finished saving. History stores the Russian text, which identifies the error for display.
    static let unfinished = Phrase("Файл не дописался", "The file didn’t finish saving")

    /// Error reason in the current language. Messages from macOS are shown as is.
    var errorLine: String {
        guard let errorText else { return tr("Ошибка", "Error") }
        return errorText == Self.unfinished.ru ? Self.unfinished.text : errorText
    }

    var isPinned: Bool { pinned == true }

    var displayName: String { currentURL.lastPathComponent }
    var baseName: String { currentURL.deletingPathExtension().lastPathComponent }
    /// Name for display: no extension or hyphens. The file on disk keeps its name (see displayName).
    var title: String { Self.title(fromBase: baseName) }

    static func title(fromBase base: String) -> String {
        // The date and duration in the name repeat the second line of the card, so drop them.
        // Duration comes in both formats: 1м20с and 1m20s.
        var text = base.replacing(#/-\d{4}-\d{2}-\d{2}-\d{4}(-(\d+[чh])?(\d+[мm])?(\d+[сs])?)?(-\d+)?$/#, with: "")
        if text.isEmpty { text = base }
        // A hyphen between digits is part of a date or number, the rest are just spaces.
        text = text.replacing(#/(?<before>\D)-|-(?<after>\D)/#) { match in
            "\(match.output.before ?? "") \(match.output.after ?? "")"
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    var originalBase: String { (originalName as NSString).deletingPathExtension }
}
