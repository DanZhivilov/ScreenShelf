import Foundation

/// Card, phone, account and similar numbers in a line of text. Dates, time, versions, IP addresses, prices and
/// order numbers are made of the same digits, so the length, the groups and the word before a number all count.
enum PrivateNumbers {
    /// Every hyphen, dash and minus: recognition mixes them up.
    private static let dash = #"\-\u2010-\u2015\u2212"#

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// Never private. They are taken out first, so that their digits don't join a number next to them.
    private static let harmless: [NSRegularExpression] = {
        let day = "(?:0?[1-9]|[12][0-9]|3[01])", month = "(?:0?[1-9]|1[0-2])", year = "(?:19|20)[0-9]{2}"
        let octet = "(?:25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])"
        // Not in the middle of a longer number: 8-727-12-10-2024.
        let start = "(?<![0-9])(?<![0-9][.\\/\(dash)])"
        return [
            regex("(?<![0-9:])[0-9]{1,2}:[0-9]{2}(?::[0-9]{2})?(?![0-9:])"),
            regex("\(start)(?:\(day)([.\\/\(dash)])\(month)\\1\(year)|\(month)([.\\/\(dash)])\(day)\\2\(year)|\(year)([.\\/\(dash)])\(month)\\3\(day))(?![0-9])"),
            regex("(?<![0-9.])\(octet)(?:\\.\(octet)){3}(?::[0-9]{1,5})?(?![0-9]|\\.[0-9])"),
        ]
    }()

    /// These are clear from their shape alone, with any separators.
    private static let card = regex("(?<![0-9])(?:[0-9]{4}(?:[\\s.\(dash)]{1,3}[0-9]{4}){3}|3[47][0-9]{2}[\\s.\(dash)]{1,3}[0-9]{6}[\\s.\(dash)]{1,3}[0-9]{5})(?![0-9])")
    private static let phones = [
        regex("\\+[0-9]{1,3}(?:[\\s.()\(dash)]{0,3}[0-9]){7,12}(?![0-9])"),
        // 8.777.123.45.67 and 415.555.0132
        regex("(?<![0-9])(?<![0-9]\\.)(?:[0-9][\\s.(\(dash)]{1,2})?[0-9]{3}[\\s.)\(dash)]{1,2}[0-9]{3}[\\s.\(dash)]{1,2}(?:[0-9]{4}|[0-9]{2}[\\s.\(dash)]{1,2}[0-9]{2})(?![0-9])(?!\\.[0-9])"),
        regex("(?<![0-9])(?<![0-9]\\.)0[0-9](?:\\.[0-9]{2}){4}(?![0-9])(?!\\.[0-9])"),
    ]
    /// Everything else that is written without dots.
    private static let run = regex("\\(?[0-9](?:[\\s()\(dash)]{0,3}[0-9]){4,}")

    /// The number belongs to an order: "Order No. 123", "Заказ № 123", "INV-123".
    private static let orderBefore = regex(
        "(?:(?:\\b(?:order|invoice|ticket|tracking|parcel|sku|заказ(?!чик)\\w*|накладн\\w*|артикул\\w*|заявк\\w*|тикет\\w*|трек\\w*)\\b)"
            + "(?:[\\s:.#№]|\\b(?:number|no|num|id|номер|n)\\b){0,6}|\\b(?-i:[A-ZА-Я]{2,5})[_\(dash)])$"
    )
    /// ИИН-900101300123 is a person and not an order.
    private static let personBefore = regex("\\b(?:иин|жсн|бин|бсн|инн|iin|bin)\\b[\\s:.#№\(dash)]{0,3}$")

    /// "Code" of an order, a product or a country, and program code are something else.
    private static let word = "(?:"
        + "(?<!\\b(?:zip|postal|post|error|country|area|bar|qr|source|status|exit|product|item|promo|order|vs|studio|claude)[\\s\(dash)])\\bcodes?"
        + "|\\b(?:otp|pin|passcode|password|verification|пин|парол[ьяюие]\\w{0,2}|растау|подтвержден\\w*)"
        // Recognition doesn't know Kazakh and gives similar letters.
        + "|\\b[қкk][ұүуyv]пия\\w*"
        + "|\\bкод(?:а|у|ы|ом|е|ты|ы[ңн]ыз\\w*|i[ңн]iз)?\\b(?!\\s+(?:товар|заказ|ошибк|стран|город|регион|программ|валют|проект|оператор|продукт))"
        + ")\\b"
    private static let codeWord = regex(word)
    private static let codeBefore = regex(
        "(?:\\b(?:code|pin|otp|password|passcode|код|пин|пароль|растау\\s+коды|[қкk][ұүуyv]пия\\s*с[өоеё]з)"
            + "|\\bкод\\w*\\s+(?:для\\s+)?(?:подтверждения|получения|выдачи|доступа|входа|безопасности)(?:\\s+\\p{L}+)?)\\b[\\s:.\(dash)]{0,3}$"
    )
    /// A part of a longer number, a version, a path or a number of something.
    private static let otherBefore = regex("(?:[0-9][.,]|[#№]\\s*|[_/]|\\b(?:v|version|build|версия|сборка)[\\s:.]*)$")
    private static let otherAfter = regex("^(?:[.,:/][0-9]|\\s?%|_)")

    /// The length of an IBAN by country. Without the length, the words after it would look like a part of it.
    private static let ibanLengths = [
        "KZ": 20, "RU": 33, "BY": 28, "UA": 29, "GE": 22, "AZ": 28, "MD": 24, "TR": 26, "AE": 23, "SA": 24, "IL": 23,
        "GB": 22, "IE": 22, "DE": 22, "AT": 20, "CH": 21, "LI": 21, "FR": 27, "MC": 27, "IT": 27, "SM": 27, "ES": 24, "PT": 25, "NL": 18, "BE": 16,
        "LU": 20, "DK": 18, "NO": 15, "SE": 24, "FI": 18, "IS": 26, "EE": 20, "LV": 21, "LT": 20, "PL": 28, "CZ": 24, "SK": 24, "HU": 28, "SI": 19,
        "HR": 21, "RS": 22, "ME": 22, "BA": 20, "MK": 19, "AL": 28, "RO": 24, "BG": 22, "GR": 27, "CY": 28, "MT": 31, "GI": 23, "QA": 29, "KW": 30,
        "BH": 22, "JO": 30, "LB": 28, "PK": 24, "BR": 29,
    ]
    private static let iban = regex("(?<![\\p{L}0-9])[A-ZКЗ]{2}[0-9]{2}(?:[\\s\(dash)]{0,2}[\\p{L}0-9]){11,29}")

    static func ibans(in text: String) -> [Range<String.Index>] {
        iban.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            // Recognition may give К instead of K.
            let country = text[range].prefix(2).uppercased().replacing("К", with: "K").replacing("З", with: "Z")
            let signs = text[range].indices.filter { text[$0].isLetter || text[$0].isNumber }
            guard let length = ibanLengths[country], signs.count >= length else { return nil }
            let end = text.index(after: signs[length - 1])
            // It ends where a word ends, and most of it is digits.
            guard end == text.endIndex || !(text[end].isLetter || text[end].isNumber),
                  signs.prefix(length).count(where: { text[$0].isNumber }) * 2 >= length else { return nil }
            return range.lowerBound..<end
        }
    }

    static func ranges(in text: String) -> [Range<String.Index>] {
        let found = find(in: text, nearCodeWord: false)
        return ibans(in: text) + found.numbers + found.codes
    }

    /// Codes of 5–9 digits. They are private only with a word like "code" in the same line or, if it is known, near it.
    static func codes(in text: String, nearCodeWord: Bool) -> [Range<String.Index>] {
        find(in: text, nearCodeWord: nearCodeWord).codes
    }

    /// A line about a code that is somewhere near. A number of its own is that code.
    static func isAboutCode(_ line: String) -> Bool {
        Patterns.contains(codeWord, in: line) && !Patterns.contains(ownNumber, in: line)
    }
    private static let ownNumber = regex("[0-9](?:[\\s\(dash)]?[0-9]){4}")

    /// "Order No.": the number after it is not a code.
    static func isAboutOrder(_ line: String) -> Bool { Patterns.contains(orderBefore, in: line + " ") }

    private static func find(in text: String, nearCodeWord: Bool) -> (numbers: [Range<String.Index>], codes: [Range<String.Index>]) {
        let line = NSMutableString(string: text)
        let nearCodeWord = nearCodeWord || Patterns.contains(codeWord, in: text)
        var found: [NSRange] = [], codes: [NSRange] = []
        func all(_ regex: NSRegularExpression) -> [NSRange] {
            regex.matches(in: line as String, range: NSRange(location: 0, length: line.length)).map(\.range)
        }
        func take(_ range: NSRange) { line.replaceCharacters(in: range, with: String(repeating: "|", count: range.length)) }

        // Before dates: "4400-1234-…" is never a date, and "8 (727) 12-10-24" ends like one.
        for range in all(card) where !isTable(groups(line.substring(with: range))) {
            found.append(range)
            take(range)
        }
        for regex in harmless { all(regex).forEach(take) }
        for regex in phones {
            for range in all(regex) where !isThousands(groups(line.substring(with: range))) {
                found.append(range)
                take(range)
            }
        }
        for range in all(run) {
            let groups = groups(line.substring(with: range)), before = line.substring(to: range.location)
            if isPrivate(groups, after: before) {
                found.append(range)
            } else if nearCodeWord, isCode(groups, before: before, after: line.substring(from: NSMaxRange(range))) {
                codes.append(range)
            }
        }
        return (found.compactMap { Range($0, in: text) }, codes.compactMap { Range($0, in: text) })
    }

    private static func groups(_ number: String) -> [String] {
        number.split { !$0.isNumber }.map(String.init)
    }

    private static func isPrivate(_ groups: [String], after before: String) -> Bool {
        let sizes = groups.map(\.count), count = sizes.reduce(0, +)
        if Patterns.contains(codeBefore, in: before) || (count == 12 && Patterns.contains(personBefore, in: before)) { return true }
        guard !isTable(groups), !isThousands(groups), !isSequence(groups) else { return false }
        if Patterns.contains(orderBefore, in: before) {
            // A phone or a card may follow such a word too.
            return (sizes == [11] && "78".contains(groups[0].prefix(1))) || (sizes.count == 1 && isCardNumber(groups[0]))
        }
        if groups.count == 1 { return count >= 10 }
        // Numbers of large stores: 112-1234567-1234567.
        if sizes == [3, 7, 7] { return false }
        if count >= 10 { return true }
        // Local phones: 123-45-67, 555-0132, 25-34-67.
        if sizes == [2, 2, 2] { return !isShortDate(groups) }
        return [[3, 2, 2], [3, 4], [3, 3, 2], [3, 3, 3], [2, 3, 2, 2]].contains(sizes)
    }

    private static func isCode(_ groups: [String], before: String, after: String) -> Bool {
        let sizes = groups.map(\.count)
        guard (5...9).contains(sizes.reduce(0, +)), !isTable(groups), !isSequence(groups) else { return false }
        // 123 456 is a code, and 250 000 and 1 250 000 are amounts of something.
        if isThousands(groups), sizes != [3, 3] || groups[1] == "000" { return false }
        if sizes == [2, 2, 2], isShortDate(groups) { return false }
        // 2025-2026, 20261226 and 26122026.
        if sizes == [4, 4], groups.allSatisfy({ (1900...2099).contains(Int($0) ?? 0) }) { return false }
        if sizes == [8], isDate(groups[0]) { return false }
        return ![orderBefore, otherBefore].contains { Patterns.contains($0, in: before) } && !Patterns.contains(otherAfter, in: after)
    }

    private static func isDate(_ digits: String) -> Bool {
        func number(_ from: Int, _ count: Int) -> Int { Int(digits.dropFirst(from).prefix(count)) ?? 0 }
        func isDay(_ year: Int, _ month: Int, _ day: Int) -> Bool {
            (1900...2099).contains(year) && (1...12).contains(month) && (1...31).contains(day)
        }
        return isDay(number(0, 4), number(4, 2), number(6, 2)) || isDay(number(4, 4), number(2, 2), number(0, 2))
    }

    /// Years or round prices in the columns of a table look like a card.
    static func isTable(_ groups: [String]) -> Bool {
        let numbers = groups.compactMap { Int($0) }
        return groups.count > 1 && groups.allSatisfy { $0.count == 4 }
            && (numbers.allSatisfy { (1900...2099).contains($0) } || numbers.allSatisfy { $0 % 10 == 0 })
    }

    /// 1 250 000. Longer ones are phones: 777 123 456.
    private static func isThousands(_ groups: [String]) -> Bool {
        groups.count > 1 && groups[0].count <= 3 && groups.dropFirst().allSatisfy { $0.count == 3 }
            && groups.reduce(0) { $0 + $1.count } <= 8
    }

    /// Days in a calendar: 14 15 16 17 18.
    private static func isSequence(_ groups: [String]) -> Bool {
        let numbers = groups.compactMap { Int($0) }
        return numbers.count > 2 && zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 }
    }

    /// 26-12-26 in any order of the parts.
    private static func isShortDate(_ groups: [String]) -> Bool {
        let numbers = groups.compactMap { Int($0) }
        guard numbers.count == 3 else { return false }
        func isDay(_ day: Int, _ month: Int) -> Bool { (1...31).contains(day) && (1...12).contains(month) }
        return isDay(numbers[0], numbers[1]) || isDay(numbers[1], numbers[0]) || isDay(numbers[2], numbers[1])
    }

    /// The check digit that all bank cards have.
    private static func isCardNumber(_ digits: String) -> Bool {
        guard (13...19).contains(digits.count) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, digit in
            let value = (digit.element.wholeNumberValue ?? 0) * (digit.offset % 2 + 1)
            return sum + (value > 9 ? value - 9 : value)
        }
        return sum % 10 == 0
    }
}
