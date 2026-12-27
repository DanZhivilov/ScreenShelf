import Foundation
import ImageIO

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
    /// Fractions of the image, from its top left corner.
    let box: CGRect
}

struct Job: Sendable {
    let url: URL
    let app: AppInfo?
    let placeholderID: UUID
    /// Windows on the screen, from front to back.
    var windows: [ScreenWindow] = []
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
    /// Finds the file after it was renamed in Finder (nil in old records).
    var file: FileMark?

    /// The file never finished saving. History stores the Russian text, which identifies the error for display.
    static let unfinished = Phrase("Файл не дописался", "The file didn’t finish saving")

    /// Error reason in the current language. Messages from macOS are shown as is.
    var errorLine: String {
        guard let errorText else { return tr("Ошибка", "Error") }
        return errorText == Self.unfinished.ru ? Self.unfinished.text : errorText
    }

    var isPinned: Bool { pinned == true }

    var isGIF: Bool { currentURL.pathExtension.lowercased() == "gif" }
    /// The editor and Hide Private Info save a still picture: a GIF would lose its animation.
    var isEditable: Bool { !isVideo && !isGIF }
    static let gifNote = Phrase("GIF нельзя править: пропадёт анимация", "GIFs can’t be edited: the animation would be lost")

    /// Animated WebP or PNG and TIFF with pages follow the rule for GIFs. Reads the file, so not for menus.
    var hasManyFrames: Bool {
        guard !isGIF else { return true }
        guard ["webp", "png", "tif", "tiff"].contains(currentURL.pathExtension.lowercased()),
              let source = CGImageSourceCreateWithURL(currentURL as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }
    static let framesNote = Phrase("Нельзя править: останется один кадр или страница", "Can’t be edited: only one frame or page would be left")

    /// Pictures and videos the shelf takes from Finder. New screenshots are only in the formats of macOS.
    static let supported = InboxWatcher.supported.union(["tif", "webp", "bmp", "gif"])

    var displayName: String { currentURL.lastPathComponent }
    var baseName: String { currentURL.deletingPathExtension().lastPathComponent }
    /// Name for display: what the screenshot is about, without the app, extension and hyphens.
    /// The app is on the second line of the card. The file on disk keeps its full name (see displayName).
    var title: String { Self.title(fromBase: baseName, app: app, language: .current) }

    /// The app for the second line. nil if the title already names it.
    var appTitle: String? {
        guard let app, Self.stamp(in: baseName) == nil,
              Self.chat(in: baseName, app: app) == nil else { return nil }
        return AppNames.title(app)
    }

    static func title(fromBase base: String, app: String?, language: AppLanguage) -> String {
        // No text on the screenshot: the app, date and time tell such screenshots apart.
        if let stamp = stamp(in: base) {
            let name = stamp.name == app ? AppNames.title(stamp.name) : readable(stamp.name)
            let copy = stamp.copy.map { " (\($0))" } ?? ""
            return "\(name), \(RelativeTime.day(stamp.date, language: language))\(copy)"
        }
        if let app, let chat = chat(in: base, app: app) {
            return "\(AppNames.title(app)), \(chat)"
        }
        if let app, base.hasPrefix(app + "-") {
            return readable(String(base.dropFirst(app.count + 1)))
        }
        return readable(base)
    }

    // Duration comes in both formats: 1м20с and 1m20s.
    // Compiled once: titles are read for every tile while History scrolls.
    nonisolated(unsafe) private static let stampPattern =
        #/(.+)-(\d{4}-\d{2}-\d{2}-\d{4})(?:-(?:\d+[чh])?(?:\d+[мm])?(?:\d+[сs]))?(?:-(\d+))?/#

    /// Our own names with a date: figma-2026-12-24-1509, recording-2026-12-24-1509-1m20s-2.
    private static func stamp(in base: String) -> (name: String, date: Date, copy: String?)? {
        // Most names have no date at all, and that is quick to see.
        guard base.utf8.count(where: { (48...57).contains($0) }) >= 12,
              let match = base.wholeMatch(of: stampPattern),
              let date = Namer.date(fromStamp: String(match.output.2)) else { return nil }
        return (String(match.output.1), date, match.output.3.map(String.init))
    }

    /// Our names of chats: telegram-чат-Артём, telegram-профиль-Артём, telegram-переписка-2.
    private static func chat(in base: String, app: String) -> String? {
        guard AppKind(app) == .messenger, base.hasPrefix(app + "-") else { return nil }
        let rest = String(base.dropFirst(app.count + 1))
        let isChat = [Namer.chat, Namer.profile, Namer.group, Namer.channel, Namer.settings, Namer.bareChat, Namer.conversation].contains { phrase in
            [phrase.ru, phrase.en].contains { rest == $0 || rest.hasPrefix($0 + "-") }
        }
        return isChat ? spaced(rest) : nil
    }

    private static func readable(_ base: String) -> String {
        let text = spaced(base)
        // New names keep the letters as they were on the screen: "iPhone", "index.html".
        guard text == text.lowercased(), !text.contains(".") else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Hyphens become spaces, except between digits, where they are a part of a date or number.
    private static func spaced(_ base: String) -> String {
        let characters = Array(base)
        func isDigit(_ index: Int) -> Bool { characters.indices.contains(index) && characters[index].isNumber }
        return String(characters.indices.map { index in
            characters[index] == "-" && !(isDigit(index - 1) && isDigit(index + 1)) ? " " : characters[index]
        })
    }

    /// The file has a name different from the one macOS gave it.
    var isRenamed: Bool { originalBase != baseName }
    var originalBase: String { (originalName as NSString).deletingPathExtension }
}
