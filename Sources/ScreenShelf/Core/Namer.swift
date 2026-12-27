import Foundation

struct NameInput {
    var appShort: String?
    /// What is on the screenshot. nil: not clear, the date will do.
    var subject: ScreenSubject?
    var date: Date
    var isVideo: Bool
    var duration: Double?
    var language: AppLanguage = .current
}

enum Namer {
    static let maxLength = 60
    static let fallbackApp = Phrase("скрин", "screenshot")
    static let chat = Phrase("чат", "chat-with")
    static let conversation = Phrase("переписка", "conversation")
    static let profile = Phrase("профиль", "profile")
    static let group = Phrase("группа", "group")
    static let channel = Phrase("канал", "channel")
    static let settings = Phrase("настройки", "settings")
    /// A chat without a name.
    static let bareChat = Phrase("чат", "chat")
    static let recording = Phrase("запись", "recording")

    static func baseName(_ input: NameInput) -> String {
        let stamp = timestamp(input.date)
        if input.isVideo {
            var parts = [recording.text(in: input.language), stamp]
            if let duration = input.duration {
                parts.append(formatDuration(duration, language: input.language))
            }
            return limit(parts)
        }
        let cleanedApp = sanitize(input.appShort ?? "")
        let app = cleanedApp.isEmpty ? fallbackApp.text(in: input.language) : cleanedApp
        // Private data must not get into a name, wherever the title came from.
        func fileTitle(_ text: String) -> String { Namer.fileTitle(Patterns.scrubbedTitle(text)) }
        func named(_ kind: Phrase, _ name: String?) -> String {
            limit([app, kind.text(in: input.language)] + fileTitle(name ?? "").split(separator: "-").map(String.init))
        }
        switch input.subject {
        case .chat(let name?) where !fileTitle(name).isEmpty:
            return named(chat, name)
        case .chat:
            return named(app == "telegram" ? bareChat : conversation, nil)
        case .profile(let name): return named(profile, name)
        case .group(let name): return named(group, name)
        case .channel(let name): return named(channel, name)
        case .settings: return named(settings, nil)
        case .title(let title) where !fileTitle(title).isEmpty:
            return limit([app] + fileTitle(title).split(separator: "-").map(String.init))
        default:
            return limit([app, stamp])
        }
    }

    /// A title as a part of a file name: the same letters and short words, hyphens instead of spaces.
    /// A dot stays inside a word: Namer.swift.
    static func fileTitle(_ text: String) -> String {
        let characters = Array(text.precomposedStringWithCanonicalMapping)
        var out = ""
        for (index, ch) in characters.enumerated() {
            let isInnerDot = ch == "." && index > 0 && index + 1 < characters.count
                && (characters[index - 1].isLetter || characters[index - 1].isNumber) && characters[index + 1].isLetter
            if ch.isLetter || ch.isNumber || isInnerDot {
                out.append(ch)
            } else if !out.isEmpty, !out.hasSuffix("-"), ch != "'", ch != "’" {
                out.append("-")
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// Lowercase, only letters, digits and single hyphens.
    static func sanitize(_ text: String) -> String {
        var out = ""
        var lastWasDash = false
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
                lastWasDash = false
            } else if !lastWasDash && !out.isEmpty {
                out.append("-")
                lastWasDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// Manual rename: keep what the user typed, remove only unsafe characters.
    static func cleanManual(_ text: String) -> String {
        let name = text.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A name that starts with a dot would hide the file in Finder.
        return String(name.drop { $0 == "." })
    }

    /// Joins the parts and trims to maxLength at a word boundary.
    static func limit(_ parts: [String]) -> String {
        var parts = parts.filter { !$0.isEmpty }
        var joined = parts.joined(separator: "-")
        while joined.count > maxLength && parts.count > 2 {
            parts.removeLast()
            joined = parts.joined(separator: "-")
        }
        if joined.count > maxLength {
            joined = String(joined.prefix(maxLength))
            while joined.hasSuffix("-") { joined.removeLast() }
        }
        return joined
    }

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter
    }()

    static func timestamp(_ date: Date) -> String {
        stampFormatter.string(from: date)
    }

    static func date(fromStamp stamp: String) -> Date? {
        stampFormatter.date(from: stamp)
    }

    /// 1м20с / 1m20s
    static func formatDuration(_ seconds: Double, language: AppLanguage) -> String {
        let total = max(0, Int(seconds.rounded()))
        let phrase = total < 60
            ? Phrase("\(total)с", "\(total)s")
            : Phrase("\(total / 60)м\(total % 60)с", "\(total / 60)m\(total % 60)s")
        return phrase.text(in: language)
    }
}
