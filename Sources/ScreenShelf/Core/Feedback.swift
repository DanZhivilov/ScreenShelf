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
    /// Long enough for a detailed report, short enough for a link.
    static let maxLength = 1500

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
    private static func url(_ base: String, _ fields: [(String, String)]) -> URL? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let query = fields.compactMap { name, value in
            value.addingPercentEncoding(withAllowedCharacters: allowed).map { "\(name)=\($0)" }
        }
        return URL(string: base + "?" + query.joined(separator: "&"))
    }
}
