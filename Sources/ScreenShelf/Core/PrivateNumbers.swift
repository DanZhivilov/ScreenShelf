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
        "(?:(?:\\b(?:order|invoice|ticket|tracking|parcel|sku|заказ\\w*|накладн\\w*|артикул\\w*|заявк\\w*|тикет\\w*|трек\\w*)\\b)"
            + "(?:[\\s:.#№]|\\b(?:number|no|num|id|номер|n)\\b){0,6}|\\b(?-i:[A-ZА-Я]{2,5})[_\(dash)])$"
    )
    private static let codeBefore = regex("\\b(?:code|pin|otp|password|код|пин|пароль)\\b[\\s:.\(dash)]{0,3}$")

    static func ranges(in text: String) -> [Range<String.Index>] {
        let line = NSMutableString(string: text)
        var found: [NSRange] = []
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
        for range in all(run) where isPrivate(groups(line.substring(with: range)), after: line.substring(to: range.location)) {
            found.append(range)
        }
        return found.compactMap { Range($0, in: text) }
    }

    private static func groups(_ number: String) -> [String] {
        number.split { !$0.isNumber }.map(String.init)
    }

    private static func isPrivate(_ groups: [String], after before: String) -> Bool {
        let sizes = groups.map(\.count), count = sizes.reduce(0, +)
        if Patterns.contains(codeBefore, in: before) { return true }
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
