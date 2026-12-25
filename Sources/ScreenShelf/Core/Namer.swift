import Foundation
import NaturalLanguage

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

    /// Large lines (headings) first, without stop words and private data, 2–4 words.
    /// Two words of a clear heading, or three of plain text, are a complete name:
    /// words from the next line would only be a stray tail.
    static func keywords(from lines: [OCRLine], limit: Int = 4) -> [String] {
        let ordered = byImportance(lines)

        var result: [String] = []
        var seen = Set<String>()
        for (index, line) in ordered.enumerated() {
            let clean = Patterns.scrubbed(line.text)
            for raw in words(in: clean) {
                let word = raw.lowercased()
                guard isKeyword(word), !seen.contains(word) else { continue }
                seen.insert(word)
                result.append(word)
                if result.count == limit { return result }
            }
            let next = ordered.indices.contains(index + 1) ? ordered[index + 1].height : 0
            let isHeading = next < line.height * 0.8
            if result.count >= (isHeading ? 2 : 3) { return result }
        }
        return result
    }

    /// Large lines first. Lines of about the same size stay in reading order:
    /// recognition measures two lines of one heading slightly differently.
    private static func byImportance(_ lines: [OCRLine]) -> [OCRLine] {
        let sorted = lines.enumerated().sorted {
            ($1.element.height, $0.offset) < ($0.element.height, $1.offset)
        }
        var result: [OCRLine] = []
        var group: [(offset: Int, element: OCRLine)] = []
        for line in sorted {
            if let largest = group.first, line.element.height < largest.element.height * 0.85 {
                result += group.sorted { $0.offset < $1.offset }.map(\.element)
                group = []
            }
            group.append((line.offset, line.element))
        }
        return result + group.sorted { $0.offset < $1.offset }.map(\.element)
    }

    /// Splits by anything that isn't a letter or digit. Chinese, Japanese and Thai
    /// don't put spaces between words, so the system finds the words there.
    static func words(in text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted).flatMap { chunk -> [String] in
            guard chunk.unicodeScalars.contains(where: isUnspaced) else { return [chunk] }
            let tokenizer = NLTokenizer(unit: .word)
            tokenizer.string = chunk
            return tokenizer.tokens(for: chunk.startIndex..<chunk.endIndex).map { String(chunk[$0]) }
        }
    }

    /// Thai, Lao, Khmer, Burmese, kana and Chinese characters.
    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF: true
        default: false
        }
    }

    /// Scripts where two characters already make a word, including Korean.
    private static func isCompact(_ word: String) -> Bool {
        word.unicodeScalars.contains { isUnspaced($0) || (0xAC00...0xD7AF).contains($0.value) }
    }

    static func isKeyword(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        if word.allSatisfy({ $0.isLetter }) {
            return ((isCompact(word) ? 2 : 3)...25).contains(word.count) && !StopWords.all.contains(word)
        }
        if word.allSatisfy({ $0.isNumber }) {
            return (3...4).contains(word.count)
        }
        return false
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
