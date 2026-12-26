import Foundation

/// A message to the developer from Settings. ScreenShelf sends nothing itself:
/// it opens Telegram or GitHub with the text filled in, and the user presses Send there.
struct Feedback: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case idea, problem

        var id: String { rawValue }

        var title: Phrase {
            switch self {
            case .idea: Phrase("Предложение", "Suggestion")
            case .problem: Phrase("Проблема", "Problem")
            }
        }

        var prompt: Phrase {
            switch self {
            case .idea: Phrase("Что добавить или улучшить?", "What should be added or improved?")
            case .problem: Phrase("Что случилось и после чего?", "What happened, and what did you do before that?")
            }
        }
    }

    static let telegram = "DanZhivilov"
    /// The text travels inside a link. t.me and the GitHub sign-in page lose it if the link has more than
    /// about 4,000 characters, so this keeps the longest one near 3,200.
    static let maxLength = 500
    /// A Cyrillic letter takes this much of a link, and a Latin one less.
    private static let linkCharactersPerLetter = 6

    /// Characters as the user counts them. Emoji and hieroglyphs take more room in a link, so they count as more.
    static func length(of text: String) -> Int {
        max(text.count, (encoded(text).utf8.count + linkCharactersPerLetter - 1) / linkCharactersPerLetter)
    }

    /// The beginning of the text that fits.
    static func fitting(_ text: String) -> String {
        guard length(of: text) > maxLength else { return text }
        var fits = 0, tooLong = min(text.count, maxLength) + 1
        while tooLong - fits > 1 {
            let middle = (fits + tooLong) / 2
            if length(of: String(text.prefix(middle))) <= maxLength { fits = middle } else { tooLong = middle }
        }
        return String(text.prefix(fits))
    }

    var kind: Kind
    var text: String
    var appVersion: String
    var system: String

    static var currentSystem: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let patch = version.patchVersion > 0 ? ".\(version.patchVersion)" : ""
        return "macOS \(version.majorVersion).\(version.minorVersion)\(patch)"
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isEmpty: Bool { trimmed.isEmpty }

    /// What the developer gets: the text, then the versions.
    func message(in language: AppLanguage) -> String {
        "\(kind.title.text(in: language)) · ScreenShelf \(appVersion), \(system)\n\n\(trimmed)"
    }

    /// Opens the chat right in the Telegram app.
    func telegramAppURL(in language: AppLanguage) -> URL? {
        Self.url("tg://resolve", [("domain", Self.telegram), ("text", message(in: language))])
    }

    /// The same chat through the browser, if the app isn't installed.
    func telegramWebURL(in language: AppLanguage) -> URL? {
        Self.url("https://t.me/\(Self.telegram)", [("text", message(in: language))])
    }

    /// Field names are the ids from .github/ISSUE_TEMPLATE.
    var gitHubURL: URL? {
        let fields = switch kind {
        case .idea: [("template", "feature_request.yml"), ("idea", trimmed)]
        case .problem: [("template", "bug_report.yml"), ("what", trimmed), ("version", appVersion), ("macos", system)]
        }
        return Self.url("https://github.com/\(Updater.repo)/issues/new", fields)
    }

    /// Encodes everything except letters and digits: "+", "&" and "#" would break the text otherwise.
    private static func encoded(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func url(_ base: String, _ fields: [(String, String)]) -> URL? {
        URL(string: base + "?" + fields.map { "\($0)=\(encoded($1))" }.joined(separator: "&"))
    }
}
