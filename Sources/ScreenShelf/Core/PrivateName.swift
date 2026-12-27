import Foundation

/// Private info that was found on a picture and is also in the name of its file.
enum PrivateName {
    /// What happened to the name after "Hide Private Info".
    enum Change {
        case unchanged, cleaned
        /// Private info is still there: the file could not be renamed.
        case failed
    }

    /// The name without the found texts. nil: it has none of them.
    /// If nothing else is left, the app and the date are used, as for a screenshot without a title.
    static func cleaned(_ base: String, of found: [String], app: String?, date: Date, language: AppLanguage = .current) -> String? {
        let old = base.precomposedStringWithCanonicalMapping
        // Long ones first: an amount may be a part of a longer number.
        let name = found.sorted { $0.count > $1.count }.reduce(old) { removing($1, from: $0) }
        guard name != old else { return nil }
        let prefix = app.map { $0 + "-" } ?? ""
        let rest = name == app ? "" : name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
        guard rest.count(where: { $0.isLetter || $0.isNumber }) > 2 else {
            return Namer.baseName(NameInput(appShort: app, subject: nil, date: date, isVideo: false, language: language))
        }
        return name
    }

    /// Names have other signs between the same letters and digits: "anna@mail.ru" becomes "anna-mail.ru".
    private static func removing(_ text: String, from name: String) -> String {
        let text = text.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".,;:")))
        let characters = text.filter { $0.isLetter || $0.isNumber }.map(String.init)
        guard !characters.isEmpty else { return name }
        let other = #"[^\p{L}\p{N}]"#
        var pattern = NSRegularExpression.escapedPattern(for: text)
        // Short ones only as they are: "£20" is not the 20 in "Top 20".
        if characters.count > 4 {
            var start = characters[0]
            if characters.count == 11, characters.allSatisfy({ $0.first?.isNumber == true }), "78".contains(start) {
                // One phone: +7 777…, 8 777… and 777….
                start = "(?:[78]\(other){0,3})?"
            } else {
                start += "\(other){0,3}"
            }
            pattern += "|\\+?" + start + characters.dropFirst().joined(separator: "\(other){0,3}")
        }
        guard let regex = try? NSRegularExpression(
            pattern: #"(\#(other)*)(?<![\p{L}\p{N}])(?:\#(pattern))(?![\p{L}\p{N}])(\#(other)*)"#, options: .caseInsensitive
        ) else { return name }

        let result = NSMutableString(string: name)
        for match in regex.matches(in: name, range: NSRange(name.startIndex..., in: name)).reversed() {
            let isInside = match.range.location > 0 && NSMaxRange(match.range) < result.length
            let around = result.substring(with: match.range(at: 1)) + result.substring(with: match.range(at: 2))
            // One of the signs around it is enough between the words that stay.
            let separator = around.first { " -_".contains($0) }.map(String.init) ?? "-"
            result.replaceCharacters(in: match.range, with: isInside ? separator : "")
        }
        return result as String
    }
}
