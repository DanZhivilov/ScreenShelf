import Foundation

struct NameInput {
    var appShort: String?
    var lines: [OCRLine]
    var date: Date
    var isVideo: Bool
    var duration: Double?
    var language: AppLanguage = .current
}

enum Namer {
    static let maxLength = 60
    static let fallbackApp = Phrase("скрин", "screenshot")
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
        let words = keywords(from: input.lines)
        if words.count >= 2 {
            return limit([app] + words)
        }
        return limit([app, stamp])
    }

    /// Крупные строки (заголовки) первыми, без стоп-слов и личных данных, 2–4 слова.
    static func keywords(from lines: [OCRLine], limit: Int = 4) -> [String] {
        let ordered = lines.enumerated()
            .sorted { a, b in
                a.element.height != b.element.height
                    ? a.element.height > b.element.height
                    : a.offset < b.offset
            }
            .map(\.element)

        var result: [String] = []
        var seen = Set<String>()
        for line in ordered {
            let clean = Patterns.scrubbed(line.text)
            for raw in clean.components(separatedBy: CharacterSet.alphanumerics.inverted) {
                let word = raw.lowercased()
                guard isKeyword(word), !seen.contains(word) else { continue }
                seen.insert(word)
                result.append(word)
                if result.count == limit { return result }
            }
        }
        return result
    }

    static func isKeyword(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        if word.allSatisfy({ $0.isLetter }) {
            return (3...25).contains(word.count) && !StopWords.all.contains(word)
        }
        if word.allSatisfy({ $0.isNumber }) {
            return (3...4).contains(word.count)
        }
        return false
    }

    /// Нижний регистр, только буквы, цифры и одиночные дефисы.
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

    /// Ручное переименование: сохраняем как ввёл пользователь, убираем только опасные символы.
    static func cleanManual(_ text: String) -> String {
        text.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Склеивает части и обрезает до maxLength по границе слова.
    static func limit(_ parts: [String]) -> String {
        var parts = parts.map(sanitize).filter { !$0.isEmpty }
        var joined = parts.joined(separator: "-")
        while joined.count > maxLength && parts.count > 1 {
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

    /// 1м20с / 1m20s
    static func formatDuration(_ seconds: Double, language: AppLanguage) -> String {
        let total = max(0, Int(seconds.rounded()))
        let phrase = total < 60
            ? Phrase("\(total)с", "\(total)s")
            : Phrase("\(total / 60)м\(total % 60)с", "\(total / 60)m\(total % 60)s")
        return phrase.text(in: language)
    }
}
