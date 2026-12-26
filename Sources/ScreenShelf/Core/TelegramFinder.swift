import CoreGraphics
import Foundation

/// Telegram: what is open on the right, and only then its name. The list on the left has names of other people,
/// so the only row of it that counts is the one filled with color: the open chat.
enum TelegramFinder {
    typealias Line = WindowText.Line

    /// The filled row of the list. It also tells where the list ends.
    private struct OpenRow {
        var name: String?
        var frame: CGRect
    }

    private struct Page {
        var name: String?
        var status: String?
        /// Everything about the person is around this line.
        var middle: CGFloat
        var frame: CGRect
        var hasLeave: Bool
    }

    static func subject(in window: WindowText) -> ScreenSubject {
        if isSettings(window) { return .settings }
        let row = openRow(in: window)
        let edge = row?.frame.maxX ?? listEdge(in: window) ?? -.infinity
        let right = window.lines.filter { $0.frame.minX > edge }
        let header = chatHeader(in: right, window)

        if let page = page(in: right, window), !(isSideColumn(page, window) && (header != nil || hasComposer(right, window, besides: page))) {
            let name = (page.name ?? row?.name).map { fixed($0, like: row?.name) } ?? username(in: right, below: page)
            switch kind(page.status) {
            case .group: return .group(name)
            case .channel: return .channel(name)
            case .bot: return .chat(name)
            case nil: return page.hasLeave ? .chat(name) : .profile(name)
            }
        }
        let title = header?.name ?? SubjectFinder.chatName(in: window, right: right)
        let name = (title ?? row?.name).map { fixed($0, like: row?.name) }
        switch kind(header?.status) {
        case .group: return .group(name)
        case .channel: return .channel(name)
        default: return .chat(name)
        }
    }

    // MARK: Words

    private enum Kind { case group, channel, bot }

    private static func kind(_ status: String?) -> Kind? {
        guard let status else { return nil }
        if status.contains(#/(?i)подписчик|subscriber/#) { return .channel }
        if status.contains(#/(?i)участник|member/#) { return .group }
        if status.contains(#/(?i)^\W{0,3}(бот|bot)\W{0,3}$|в месяц$|monthly users/#) { return .bot }
        return nil
    }

    /// Captions under the round buttons of a page.
    private static let button = #/(?i)^\W{0,3}(звонок|видео|видеочат|звук|вкл\.? звук|поиск|[её]щ[её]|сообщение|чат|секретный|поделиться|подарок|выйти|call|video|video chat|mute|unmute|search|more|message|secret|share|gift|leave|join|discuss|open)\W{0,3}$/#
    private static let leave = #/(?i)^\W{0,3}(выйти|leave)\W{0,3}$/#
    private static let field = #/(?i)^\W{0,3}(телефон|номер телефона|мобильный|phone|mobile|имя пользователя|username|о себе|bio|about|info|день рождения|birthday|описание|description|ссылка|link|share link|peer id|заметк[аи]|notes)\W{0,3}$/#
    private static let tab = #/(?i)^\W{0,3}(медиа|файлы|ссылки|голосовые|музыка|подарки|группы|публикации|media|files|links|voice|music|gifts|groups|posts|gifs?)\W{0,3}$/#
    private static let editing = #/(?i)^\W{0,3}(изм\.?|изменить|edit)\W{0,3}$/#
    private static let pageTitle = #/(?i)^\W{0,3}(информация|инфо|профиль|info|profile|назад|back|готово|done)\W{0,3}$/#
    private static let settings: Set<String> = [
        "мой профиль", "my profile", "общие настройки", "основные", "general", "уведомления", "уведомления и звуки", "notifications and sounds",
        "конфиденциальность", "privacy and security", "данные и память", "data and storage", "активные сеансы", "устройства", "active sessions",
        "devices", "оформление", "appearance", "язык", "language", "стикеры и эмодзи", "stickers and emoji", "папки", "папки с чатами",
        "chat folders", "прокси", "proxy", "мои истории", "my stories", "telegram premium", "telegram business", "мои звёзды", "мои звезды",
        "my stars", "задать вопрос", "ask a question", "вопросы о telegram", "telegram faq", "добавить аккаунт", "add account",
    ]

    /// Several items of the menu, or its page alone. One of them may also be a word in a chat.
    private static func isSettings(_ window: WindowText) -> Bool {
        let found = Set(window.lines.map { $0.text.lowercased().trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) })
        return found.intersection(settings).count >= 3
    }

    // MARK: A page with a picture, a name, a status and buttons

    /// Any part of the page may be cut off, so no single sign is required.
    private static func page(in lines: [Line], _ window: WindowText) -> Page? {
        let buttons = buttonRow(in: lines)
        let signs = [lines.contains { $0.text.contains(field) },
                     lines.count { $0.text.contains(tab) } >= 2,
                     lines.contains { $0.text.contains(editing) }].count { $0 }

        if buttons.count >= 3 || (buttons.count == 2 && signs > 0) {
            let row = buttons.dropFirst().reduce(buttons[0].frame) { $0.union($1.frame) }
            // The name and the status are in the middle, between the picture and the buttons.
            let above = lines.filter {
                $0.frame.maxY < row.minY && $0.frame.minY > row.minY - 140 && $0.frame.midX > row.minX - 12 && $0.frame.midX < row.maxX + 12
                    && !$0.text.contains(editing) && !$0.text.contains(pageTitle)
            }
            let (name, status) = nameAndStatus(joined(above), buttons: row)
            return Page(name: name.flatMap { SubjectFinder.isWhole($0.frame, in: window) ? SubjectFinder.cleanChat($0.text) : nil },
                        status: status?.text, middle: name?.frame.midX ?? status?.frame.midX ?? row.midX, frame: row,
                        hasLeave: buttons.contains { $0.text.contains(leave) })
        }

        // The buttons are cut off or couldn't be read: a name in large letters with a status under its middle.
        guard signs > 0 else { return nil }
        for status in lines where isStatus(status.text) {
            guard let name = joined(lines).filter({
                let gap = status.frame.minY - $0.frame.maxY
                return gap > -4 && gap < 18 && $0.frame.height > status.frame.height * 1.1 && abs($0.frame.midX - status.frame.midX) < 14
                    && abs($0.frame.minX - status.frame.minX) > 3
            }).max(by: { $0.frame.minY < $1.frame.minY }) else { continue }
            return Page(name: SubjectFinder.isWhole(name.frame, in: window) ? SubjectFinder.cleanChat(name.text) : nil,
                        status: status.text, middle: name.frame.midX, frame: name.frame, hasLeave: false)
        }
        // Telegram Desktop: the name and the status are next to the picture.
        switch SubjectFinder.profile(in: WindowText(lines: lines, width: window.width, height: window.height, showsTop: window.showsTop)) {
        case let .profile(name)?:
            let frame = lines.first { $0.text.contains(field) }?.frame ?? .zero
            return Page(name: name, status: lines.first { kind($0.text) != nil }?.text, middle: frame.midX, frame: frame, hasLeave: false)
        default: return nil
        }
    }

    private static func isStatus(_ text: String) -> Bool {
        text.contains(SubjectFinder.status) || text.contains(SubjectFinder.contact) || kind(text) != nil
    }

    /// At least two captions on one line, each on its own.
    private static func buttonRow(in lines: [Line]) -> [Line] {
        let found = lines.filter { $0.text.contains(button) }
        let rows = found.map { first in found.filter { abs($0.frame.midY - first.frame.midY) < 7 } }
        let row = (rows.max { $0.count < $1.count } ?? []).sorted { $0.frame.minX < $1.frame.minX }
        // The same word twice is a list of something, not a row of buttons.
        return Set(row.map { $0.text.lowercased() }).count == row.count && row.count >= 2 ? row : []
    }

    private static func nameAndStatus(_ lines: [Line], buttons: CGRect) -> (name: Line?, status: Line?) {
        let lines = lines.sorted { $0.frame.minY < $1.frame.minY }
        if let index = lines.lastIndex(where: { isStatus($0.text) }) {
            let status = lines[index]
            let name = lines[..<index].last { status.frame.minY - $0.frame.maxY < 18 }
            // A phone number in place of the name of an unsaved person.
            if name == nil, buttons.minY - status.frame.midY > 100 { return (nil, nil) }
            return (name, status)
        }
        // An unusual status is still under the name.
        if lines.count >= 2 {
            let status = lines[lines.count - 1], name = lines[lines.count - 2]
            return status.frame.minY - name.frame.maxY < 18 ? (name, status) : (status, nil)
        }
        guard let only = lines.first else { return (nil, nil) }
        // The name may be cut off above the status, and the letters of the status are smaller.
        return buttons.minY - only.frame.midY > 100 || only.frame.height > 15.5 ? (only, nil) : (nil, only)
    }

    /// Emoji split one line into parts.
    private static func joined(_ lines: [Line]) -> [Line] {
        var result: [Line] = []
        for line in lines.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            if let index = result.firstIndex(where: {
                abs($0.frame.midY - line.frame.midY) < 5 && line.frame.minX - $0.frame.maxX < 30 && line.frame.minX >= $0.frame.maxX - 4
            }) {
                result[index].text += " " + line.text
                result[index].frame = result[index].frame.union(line.frame)
            } else {
                result.append(line)
            }
        }
        return result
    }

    private static func username(in lines: [Line], below page: Page) -> String? {
        lines.filter { $0.frame.minY > page.frame.minY }
            .lazy.compactMap { $0.text.wholeMatch(of: #/@([A-Za-z]\w{3,})/#).map { String($0.output.1) } }.first
    }

    /// A page may be open in a column next to the chat. Then the chat is the main thing.
    private static func isSideColumn(_ page: Page, _ window: WindowText) -> Bool {
        page.middle > window.width * 0.75
    }

    // MARK: A chat

    /// The name with a status right below it, both next to a small picture at the top.
    private static func chatHeader(in lines: [Line], _ window: WindowText) -> (name: String, status: String)? {
        for status in lines where isStatus(status.text) && status.frame.midY < 62 {
            let name = joined(lines).filter {
                let gap = status.frame.minY - $0.frame.maxY
                return gap > -6 && gap < 10 && abs($0.frame.minX - status.frame.minX) < 8 && $0.frame.midY < status.frame.midY - 5
            }.max { $0.frame.minY < $1.frame.minY }
            if let name, SubjectFinder.isWhole(name.frame, in: window), let text = SubjectFinder.cleanChat(name.text) { return (text, status.text) }
        }
        return nil
    }

    private static func hasComposer(_ lines: [Line], _ window: WindowText, besides page: Page) -> Bool {
        lines.contains {
            $0.text.contains(SubjectFinder.composer) && $0.frame.midY > window.height - 130 && !$0.frame.intersects(page.frame)
        }
    }

    // MARK: The list

    /// A time, a date or a day at the right end of a row.
    private static let when = #/(?i)(\d{1,2}[:.]\d{2}(\.\d{2,4})?|пн|вт|ср|чт|пт|сб|вс|mon|tue|wed|thu|fri|sat|sun|am|pm)\W*$/#

    /// Messages have a fill too. A row is wide, has a certain height, and its name shares the top line with a time.
    private static func openRow(in window: WindowText) -> OpenRow? {
        guard let color = window.color else { return nil }
        let bounds = window.visibleFrame
        for time in window.lines.sorted(by: { $0.frame.minX < $1.frame.minX }) where time.text.contains(when) {
            let names = joined(window.lines.filter { $0 != time && $0.frame.maxX < time.frame.minX })
            guard let name = names.filter({ abs($0.frame.midY - time.frame.midY) < 6 }).min(by: { $0.frame.minX < $1.frame.minX }) else { continue }
            // Between the picture and the name there is nothing from the top of the row to its bottom.
            let start = CGPoint(x: name.frame.minX - 4, y: name.frame.midY)
            guard let fill = color(start), fill.isVivid else { continue }
            func reach(_ point: CGPoint, _ dx: CGFloat, _ dy: CGFloat, _ limit: Int) -> CGPoint {
                var last = point
                for _ in 0..<limit {
                    let next = CGPoint(x: last.x + dx, y: last.y + dy)
                    guard bounds.contains(next), let other = color(next), other.isClose(to: fill) else { break }
                    last = next
                }
                return last
            }
            let top = reach(start, 0, -1, 90).y, bottom = reach(start, 0, 1, 90).y
            // Above the picture and the text it is empty from side to side. Its corners are round.
            let level = CGPoint(x: start.x, y: top + 5)
            let left = reach(level, -2, 0, 100).x, right = reach(level, 2, 0, 400).x
            let frame = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            guard frame.height >= 44, frame.height <= 100, frame.width >= 150, frame.width <= 700, time.frame.midY < frame.midY else { continue }
            return OpenRow(name: SubjectFinder.isWhole(name.frame, in: window) ? SubjectFinder.cleanChat(name.text) : nil, frame: frame)
        }
        return nil
    }

    /// Without the filled row: names start at one line and times end at another.
    private static func listEdge(in window: WindowText) -> CGFloat? {
        let times = window.lines.filter { $0.text.contains(when) && $0.frame.width < 70 }
        let rows = times.filter { time in
            window.lines.contains { $0.frame.maxX < time.frame.minX && abs($0.frame.midY - time.frame.midY) < 5 && $0.frame.minX < time.frame.minX - 40 }
        }
        for end in rows.sorted(by: { $0.frame.maxX < $1.frame.maxX }) {
            let column = rows.filter { abs($0.frame.maxX - end.frame.maxX) < 6 }
            if column.count >= 3 { return column.map(\.frame.maxX).max()! + 4 }
        }
        return nil
    }


    // MARK: Letters

    /// A capital I inside a word of small Latin letters is a misread one. If the open row has the same name,
    /// it shows which letter that is. Otherwise it is an l, which looks the same.
    static func fixed(_ name: String, like other: String? = nil) -> String {
        var letters = Array(name)
        let same = other.map(Array.init) ?? []
        func isSmall(_ index: Int) -> Bool { letters.indices.contains(index) && ("a"..."z").contains(letters[index]) }
        let doubtful = letters.indices.filter { letters[$0] == "I" }.filter { index in
            var next = index
            while next < letters.count, letters[next] == "I" { next += 1 }
            return isSmall(index - 1) && isSmall(next)
        }
        let agrees = same.count == letters.count && letters.indices.allSatisfy { letters[$0] == same[$0] || doubtful.contains($0) }
        // From the left, so the next I in a pair also comes after a small letter.
        for index in letters.indices where letters[index] == "I" && isSmall(index - 1) {
            guard doubtful.contains(index) || doubtful.contains(index - 1) else { continue }
            letters[index] = agrees && "il".contains(same[index]) ? same[index] : "l"
        }
        return String(letters)
    }
}

/// A color of the picture.
struct PixelColor: Equatable, Sendable {
    var red: Int, green: Int, blue: Int

    /// The open row is blue, or has another accent color. Lists themselves are gray, white or nearly black.
    var isVivid: Bool {
        let most = max(red, green, blue), least = min(red, green, blue)
        return most > 100 && Double(most - least) > Double(most) * 0.35
    }

    func isClose(to other: PixelColor) -> Bool {
        abs(red - other.red) <= 14 && abs(green - other.green) <= 14 && abs(blue - other.blue) <= 14
    }
}
