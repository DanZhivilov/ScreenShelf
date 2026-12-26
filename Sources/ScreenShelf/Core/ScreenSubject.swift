import CoreGraphics
import Foundation

/// What a screenshot is about.
enum ScreenSubject: Equatable, Sendable {
    /// A messenger. nil: the open chat isn't clear.
    case chat(String?)
    /// A page about a person, group or channel in a messenger. nil: the name is private or isn't clear.
    case profile(String?)
    /// Telegram tells groups and channels from chats with people.
    case group(String?)
    case channel(String?)
    /// Settings of a messenger.
    case settings
    /// A page, document, file or window title.
    case title(String)
}

/// The text of the main window. Positions are in points from the window's top left corner.
struct WindowText: Sendable {
    struct Line: Equatable, Sendable {
        var text: String
        var frame: CGRect
    }

    var lines: [Line]
    var width: CGFloat
    var height: CGFloat
    /// Which part of the window is in the picture. Its title is readable only if the top is there.
    var showsTop: Bool
    /// The active browser tab has the same color as the toolbar under it.
    var isActiveTab: (@Sendable (CGRect) -> Bool)?
    /// The part of the window that is in the picture. nil: all of it.
    var visible: CGRect?
    /// The color of a point of the window. Only Telegram needs it.
    var color: (@Sendable (CGPoint) -> PixelColor?)?

    var visibleFrame: CGRect { visible ?? CGRect(x: 0, y: 0, width: width, height: height) }
}

enum AppKind: Sendable {
    case messenger, browser, editor, terminal, files, other

    init(_ short: String?) {
        switch short ?? "" {
        case "telegram", "whatsapp", "messages", "discord", "slack", "viber", "signal", "messenger", "vk-messenger",
             "microsoft-teams", "mattermost", "element", "wechat", "line", "сообщения", "max", "skype":
            self = .messenger
        case "safari", "chrome", "google-chrome", "arc", "firefox", "microsoft-edge", "brave-browser", "opera", "vivaldi",
             "yandex", "chromium", "orion", "zen", "zen-browser", "dia", "comet", "tor-browser":
            self = .browser
        case "vscode", "cursor", "xcode", "pycharm", "zed", "sublime-text", "nova", "windsurf", "android-studio",
             "intellij-idea", "webstorm", "phpstorm", "goland", "rubymine", "clion", "bbedit", "coteditor", "textmate":
            self = .editor
        case "terminal", "iterm", "iterm2", "warp", "ghostty", "kitty", "alacritty", "hyper", "wezterm", "терминал":
            self = .terminal
        case "finder":
            self = .files
        default:
            self = .other
        }
    }
}

/// Finds what is open in the window. Every rule looks at one place where the answer is known to be.
/// If it isn't there, the answer is nil: a plain name with a date beats words from random places.
enum SubjectFinder {
    typealias Line = WindowText.Line

    static func subject(app: String?, in window: WindowText, userName: String = NSUserName()) -> ScreenSubject? {
        var window = window
        window.lines = withoutShelf(window.lines)
        if app == "telegram" { return TelegramFinder.subject(in: window) }
        switch AppKind(app) {
        case .messenger: return chatName(in: window).map { .chat($0) } ?? profile(in: window) ?? .chat(nil)
        case .browser: return pageTitle(in: window, app: app).map(ScreenSubject.title)
        case .editor: return (openFile(in: window) ?? projectName(in: window, app: app)).map(ScreenSubject.title)
        case .terminal: return terminalFolder(in: window, userName: userName).map(ScreenSubject.title)
        case .files: return folderName(in: window).map(ScreenSubject.title)
        case .other:
            return (windowTitle(in: window, app: app) ?? heading(in: window.lines)).map(ScreenSubject.title)
        }
    }

    // MARK: Messengers

    /// The line under a chat name: when the person was online, how many members a group has.
    static let status = #/(?i)^\W{0,3}(был[аи]?(\(-?а\))?\s|в сети|онлайн|online|last seen|active\s|печата(ет|ют)|typing|запис\w+ (голос|видео)|recording|\d[\d\s.,]*[KMКМ]?\s?(участник|подписчик|member|subscriber|online|в сети|human|people)|данные (контакта|группы)|(click|tap|select) here for|нажмите.*(контакт|групп)|бот$|bot$|сервисные уведомления|service notifications|contact info|group info|недавно|recently)/#
    /// The empty message field at the bottom.
    static let composer = #/(?i)^\W{0,3}(сообщение|message|imessage|введите сообщение|напишите сообщение|написать сообщение|type a message|write a message|текстовое сообщение|sms|broadcast|комментарий|comment)\W{0,4}$/#
    /// Slack and Discord name the chat right in the field: "Message #design".
    private static let addressedComposer = #/(?i)^\W{0,3}(?:message|сообщение для|написать в|написать|отправить сообщение в|отправить сообщение|jot something down in)\s+(?<name>[#@]?\s?\S.*)$/#

    /// right: only the lines next to the list of chats, if it is known where the list ends.
    static func chatName(in window: WindowText, right: [Line]? = nil) -> String? {
        let bottom = (right ?? window.lines).filter { $0.frame.midY > window.height - 130 }
        for line in bottom {
            if let match = line.text.firstMatch(of: addressedComposer), let name = cleanChat(String(match.output.name)) { return name }
        }
        guard window.showsTop else { return nil }
        let header = (right ?? window.lines).filter { $0.frame.midY < 84 && isWhole($0.frame, in: window) }.sorted { $0.frame.minY < $1.frame.minY }

        // The surest sign: a name with a status right below it.
        for line in header where line.text.contains(status) {
            let above = header.filter {
                $0 != line && $0.frame.midY < line.frame.midY - 5 && line.frame.minY - $0.frame.maxY < 14
                    && (abs($0.frame.minX - line.frame.minX) < 14 || abs($0.frame.midX - line.frame.midX) < 14)
            }
            if let name = above.last.flatMap({ cleanChat($0.text) }) { return name }
        }

        let field = bottom.first { $0.text.contains(composer) && $0.frame.minX > 20 }
        let titles = header.filter { $0.frame.midY < 62 && !$0.text.contains(status) && cleanChat($0.text) != nil }
        // The open chat is also in the list on the left.
        let list = window.lines.filter { $0.frame.midY > 84 }
        for title in titles {
            let name = key(title.text)
            if name.count > 1, list.contains(where: { $0.frame.minX < title.frame.minX - 60 && key($0.text) == name }) {
                return cleanChat(title.text)
            }
        }
        // Without a list: the only name above the message field.
        guard let field else { return nil }
        let own = titles.filter { $0.frame.minX > field.frame.minX - 90 }
        return own.count == 1 ? cleanChat(own[0].text) : nil
    }

    /// Captions of the fields in a profile: a person, a group or a channel.
    private static let profileField = #/(?i)^\W{0,3}(телефон|мобильный|моб\.?|phone|mobile|имя пользователя|username|о себе|bio|about|день рождения|дата рождения|birthday|date of birth|описание|description|ссылка|ссылка-приглашение|link|invite link|share link|общие группы|groups in common|общие медиа|shared media)\W{0,3}$/#
    /// What may be under the name instead of a status.
    static let contact = #/^(\+?\d[\d\s()\-]{6,}|@\w+)$/#

    /// A name in large letters with a status right below it, and the fields of a profile further down.
    /// Without the fields it may be a row in the list of chats.
    static func profile(in window: WindowText) -> ScreenSubject? {
        let fields = window.lines.filter { $0.text.contains(profileField) }
        guard !fields.isEmpty else { return nil }
        for line in window.lines.sorted(by: { $0.frame.minY < $1.frame.minY })
        where line.text.contains(status) || line.text.contains(contact) {
            let name = window.lines.filter {
                let gap = line.frame.minY - $0.frame.maxY
                return $0 != line && gap > -4 && gap < 16 && $0.frame.height > line.frame.height * 1.15
                    && (abs($0.frame.minX - line.frame.minX) < 14 || abs($0.frame.midX - line.frame.midX) < 14)
            }.max { $0.frame.minY < $1.frame.minY }
            guard let name, fields.contains(where: {
                $0.frame.minY > line.frame.maxY && $0.frame.minY - line.frame.maxY < 500
                    && abs($0.frame.minX - name.frame.midX) < 320
            }) else { continue }
            return .profile(cleanChat(name.text))
        }
        return nil
    }

    /// Not cut by the side of the picture: a part of a name is another name.
    static func isWhole(_ frame: CGRect, in window: WindowText) -> Bool {
        guard let visible = window.visible else { return true }
        return frame.minX > visible.minX + 3 && frame.maxX < visible.maxX - 3 && frame.minY > visible.minY + 0.5
    }

    static func cleanChat(_ text: String) -> String? {
        let words = ["чаты", "chats", "поиск", "search", "все", "all", "изменить", "edit", "закреплённое сообщение", "pinned message",
                     "контакты", "contacts", "звонки", "calls", "настройки", "settings", "сообщения", "messages", "избранные", "непрочитанные",
                     "unread", "groups", "группы", "threads", "треды", "канал", "channel", "home", "главная", "whatsapp", "telegram", "slack", "discord"]
        guard let name = clean(text), !words.contains(name.lowercased()), name.contains(where: \.isLetter) else { return nil }
        return name
    }

    // MARK: Browsers

    private static func pageTitle(in window: WindowText, app: String?) -> String? {
        let page = window.showsTop ? window.lines.filter { $0.frame.minY > 78 } : window.lines
        guard window.showsTop else { return heading(in: page) }

        let address = window.lines.first { $0.frame.midY < 80 && isAddress($0.text) }
        let tabs = tabRow(in: window, app: app)
        var candidates = app == "safari" ? [] : tabs.filter { window.isActiveTab?($0.frame) ?? false }
        if candidates.count != 1, let site = address.flatMap({ siteName($0.text) }) {
            candidates = tabs.filter { key($0.text).contains(site) }
        }
        if candidates.count != 1, app != "safari", tabs.count == 1 { candidates = tabs }
        let tab = candidates.count == 1 ? candidates[0] : nil
        guard let tab, let title = clean(withoutSite(withoutIcon(tab.text.precomposedStringWithCanonicalMapping))), isMeaningful(title), !isAppName(title, app) else {
            return heading(in: page)
        }
        // A tab is often cut off. The same title on the page is complete.
        let start = key(String(title.prefix(12)))
        if let full = headings(in: page).first(where: { key($0).hasPrefix(start) }) { return full }
        guard isCut(tab.text) else { return title }
        return heading(in: page) ?? title
    }

    private static func tabRow(in window: WindowText, app: String?) -> [Line] {
        func row(_ range: Range<CGFloat>) -> [Line] {
            window.lines.filter {
                range.contains($0.frame.midY) && $0.text.count(where: \.isLetter) >= 3 && !isAddress($0.text)
            }
        }
        guard app == "safari" else { return row(0..<38) }
        // Safari keeps tabs under the address. With one row there it may be bookmarks, and those are short.
        let lower = row(78..<106), upper = row(46..<74)
        return lower.isEmpty || upper.isEmpty ? upper.filter { $0.text.split(separator: " ").count >= 3 } : lower
    }

    /// "docs.example.com/d/42" → "example".
    private static func siteName(_ address: String) -> String? {
        let host = address.replacing(#/^https?:\/\//#, with: "").split(separator: "/").first ?? ""
        let parts = host.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        let name = key(String(parts[parts.count - 2]))
        return name.count >= 4 ? name : nil
    }

    /// A site icon is often read as a letter, and not the same one every time: "f Shop", "I Search", "II Search".
    private static func withoutIcon(_ text: String) -> String {
        let words = text.split(separator: " ")
        guard let first = words.first, words.count > 1 else { return text }
        let letters = first.filter { $0.isLetter || $0.isNumber }
        let isRare = letters.unicodeScalars.allSatisfy { (0x100...0x24F).contains($0.value) || (0x1E00...0x1EFF).contains($0.value) }
        let isIcon = letters.isEmpty || (letters.count == 1 && !"aаияквсоу0123456789".contains(letters.lowercased()))
            || (letters.count <= 2 && isRare) || letters == "II"
        return isIcon ? words.dropFirst().joined(separator: " ") : text
    }

    private static func isAddress(_ text: String) -> Bool {
        !text.contains(" ") && text.contains(#/^\S+\.[a-zа-я]{2,}(\/\S*)?$/#)
    }

    private static func isCut(_ text: String) -> Bool {
        text.hasSuffix("…") || text.hasSuffix("...") || text.hasSuffix("..")
    }

    /// "Trip to Lisbon - Google Docs" → "Trip to Lisbon". A single word says too little: "Shop - Checkout" stays whole.
    private static func withoutSite(_ text: String) -> String {
        // The number of unread messages changes all the time.
        let text = text.replacing(#/\(\d+\+?\)/#, with: "")
        let first = text.split(separator: #/\s+[-–—|·•]\s+/#).first.map(String.init) ?? text
        return first.split(separator: " ").count { $0.contains(where: \.isLetter) } >= 2 ? first : text
    }

    // MARK: Editors and terminals

    private static let fileName = #/(?i)(?:^|[\s\/(>›»])(?<file>[\w@+][\w@+.\-]*\.(?:swift|m|mm|h|hpp|c|cc|cpp|cs|js|jsx|mjs|cjs|ts|tsx|vue|svelte|py|ipynb|rb|go|rs|java|kt|kts|php|html?|css|scss|less|json|jsonc|ya?ml|toml|xml|plist|md|mdx|txt|csv|sql|sh|zsh|bash|env|lock|ini|cfg|conf|gradle|dart|lua|r|ex|exs|proto|graphql|tf|log|dockerfile|xib|storyboard|xcconfig|strings))(?![\w])/#

    private static func files(in text: String) -> [String] {
        text.matches(of: fileName).map { String($0.output.file) }
    }

    private static func openFile(in window: WindowText) -> String? {
        guard window.showsTop else { return nil }
        // Title bar: "Namer.swift — ScreenShelf".
        for line in window.lines where line.frame.midY < 40 && line.text.contains(#/\s[-–—]\s/#) {
            if let file = files(in: line.text).first { return file }
        }
        let header = window.lines.filter { $0.frame.midY < 125 }
        // The path above the text: "Sources › Core › Namer.swift".
        for line in header where line.text.contains(#/\S\s?[>›»]\s?\S/#) {
            if let file = files(in: line.text).first { return file }
        }
        // The only open tab, right of the file list.
        let tabs = Set(header.filter { $0.frame.midY < 75 }.flatMap { files(in: $0.text) })
        return tabs.count == 1 ? tabs.first : nil
    }

    private static func projectName(in window: WindowText, app: String?) -> String? {
        guard window.showsTop else { return nil }
        let bar = window.lines.filter { $0.frame.midY < 30 && $0.frame.minX > 60 }
        let centered = bar.filter { abs($0.frame.midX - window.width / 2) < window.width * 0.12 }
        guard let line = centered.count == 1 ? centered[0] : (bar.count == 1 ? bar[0] : nil) else { return nil }
        let parts = line.text.split(separator: #/\s+[-–—|]\s+/#).map(String.init)
        return parts.compactMap { clean($0) }.first { isMeaningful($0) && !isAppName($0, app) && !isPlaceholder($0) }
    }

    private static func terminalFolder(in window: WindowText, userName: String) -> String? {
        // The home folder has the user's name, and that says nothing about the work.
        let users = window.lines.compactMap { $0.text.firstMatch(of: #/^(\S+)@\S+/#).map { String($0.output.1).lowercased() } }
            + [userName.lowercased()]
        func folder(_ raw: String) -> String? {
            let path = raw.trimmingCharacters(in: .whitespaces)
            let last = path.split(separator: "/").last.map(String.init) ?? path
            guard last != "~", !users.contains(last.lowercased()), !last.isEmpty else { return nil }
            return clean(last).flatMap { isMeaningful($0) ? $0 : nil }
        }
        if window.showsTop {
            // "ScreenShelf — -zsh — 120×30"
            for line in window.lines where line.frame.midY < 34 && line.frame.minX > 60 {
                let parts = line.text.split(separator: #/\s+[-–—|]+\s*|\s*[—–]\s*/#).map(String.init).filter {
                    !$0.contains(#/^\W*\d+\s*[xх×*]\s*\d+\W*$/#)
                        && !$0.contains(#/(?i)^\W*(zsh|bash|fish|sh|login|tmux|ssh|terminal|терминал)\W*$/#)
                }
                let first = parts.first?.replacing(#/\s*\(.*\)\s*$/#, with: "") ?? ""
                if parts.count < 4, !first.contains("@"), let name = folder(first) { return name }
            }
        }
        // "anna@mac ScreenShelf %"
        for line in window.lines.reversed() {
            if let match = line.text.firstMatch(of: #/^\S+@\S+[\s:]+(?<path>[~\w.\-\/]+)\s?[%$#]/#),
               let name = folder(String(match.output.path)) { return name }
        }
        return nil
    }

    // MARK: Finder and everything else

    private static func folderName(in window: WindowText) -> String? {
        guard window.showsTop else { return nil }
        return window.lines
            .filter { $0.frame.midY < 40 && $0.frame.minX > 80 }
            .sorted { $0.frame.minX < $1.frame.minX }
            .lazy.compactMap { clean($0.text) }
            .first { isMeaningful($0) && !isPlaceholder($0) }
    }

    private static func windowTitle(in window: WindowText, app: String?) -> String? {
        guard window.showsTop else { return nil }
        let bar = window.lines.filter { $0.frame.midY < 32 && $0.frame.minX > 60 && $0.text.contains(where: \.isLetter) }
            .sorted { $0.frame.minX < $1.frame.minX }
        let centered = bar.filter { abs($0.frame.midX - window.width / 2) < window.width * 0.06 }
        guard let line = centered.count == 1 ? centered[0] : (bar.count <= 2 ? bar.first : nil) else { return nil }
        let parts = line.text.split(separator: #/\s+[-–—|]\s+/#).map(String.init)
        return parts.compactMap { clean($0) }.first { isMeaningful($0) && !isAppName($0, app) && !isPlaceholder($0) }
    }

    /// Text that is clearly larger than the rest. nil if nothing stands out.
    static func heading(in lines: [Line]) -> String? { headings(in: lines).first }

    private static func headings(in lines: [Line]) -> [String] {
        let real = lines.filter { $0.text.contains(where: \.isLetter) }
        guard !real.isEmpty else { return [] }
        // A word or a phrase cut out of the screen: nothing to choose from.
        if real.count <= 2, lines.count <= 3 {
            let text = real.sorted { $0.frame.minY < $1.frame.minY }.map(\.text).joined(separator: " ")
            if text.split(separator: " ").count <= 8, let name = clean(text), isMeaningful(name) { return [name] }
            if real.count == 1 { return [] }
        }
        let heights = lines.map(\.frame.height).sorted()
        // Short pages have few lines of plain text, so look below the middle.
        let usual = heights[(heights.count - 1) * 2 / 5]
        // A heading is at the top. A large line at the bottom is more like the total of a receipt.
        let top = lines.map(\.frame.minY).min() ?? 0, bottom = lines.map(\.frame.maxY).max() ?? 0
        let first = lines.min { $0.frame.midY < $1.frame.midY }, largest = heights.last ?? 0
        let large = real.filter {
            // The first line that is also the largest needs less of a difference.
            let ratio = $0 == first && $0.frame.height == largest ? 1.25 : 1.45
            return $0.frame.height >= usual * ratio && $0.frame.midY <= top + (bottom - top) * 0.6
        }
            .sorted { $0.frame.height > $1.frame.height }

        var result: [String] = []
        var used = Set<Int>()
        for (index, first) in large.enumerated() where !used.contains(index) {
            // A heading may take several lines of the same size.
            var block = [first]
            for (other, line) in large.enumerated() where other != index && !used.contains(other) {
                guard line.frame.height > first.frame.height * 0.78,
                      block.contains(where: {
                          let gap = max($0.frame.minY, line.frame.minY) - min($0.frame.maxY, line.frame.maxY)
                          return gap < first.frame.height * 0.8
                              && (abs($0.frame.minX - line.frame.minX) < first.frame.height * 1.2
                                  || abs($0.frame.midX - line.frame.midX) < first.frame.height * 1.2)
                      }) else { continue }
                block.append(line)
                used.insert(other)
            }
            used.insert(index)
            let text = block.sorted { $0.frame.midY < $1.frame.midY }.map(\.text).joined(separator: " ")
            if let name = clean(text), isMeaningful(name) { result.append(name) }
        }
        return result
    }

    // MARK: Cleaning

    /// Without private data, icons read as symbols and state marks.
    static func clean(_ text: String) -> String? {
        var text = Patterns.scrubbedTitle(text)
        text = text.replacing(#/\s[-–—]\s(Edited|Изменено|Read-only)\s*$/#, with: "")
        // Emoji and icons come out as lone symbols around the words.
        text = text.replacing(#/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/#, with: "")
        text = text.split(whereSeparator: \.isWhitespace)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    /// Real words, not a number from a table, a time or a stray letter.
    private static func isMeaningful(_ text: String) -> Bool {
        // An address or a command is not a title.
        if text.contains(#/(?i)^\S+\.(com|ru|kz|org|net|io|dev|ai|me)(?![\w])/#) || text.contains(#/[{}$=;<>\\]|\/\S+\//#) { return false }
        let words = text.split(separator: " ")
        let lettered = words.filter { $0.count(where: \.isLetter) >= 2 }
        guard !lettered.isEmpty, lettered.count * 2 >= words.count else { return false }
        let letters = text.count(where: \.isLetter)
        return letters >= 3 || (letters == 2 && text.unicodeScalars.contains { $0.value >= 0x0E00 })
    }

    private static func isAppName(_ text: String, _ app: String?) -> Bool {
        let name = Namer.sanitize(text)
        return name == app || app.map { Namer.sanitize(AppNames.title($0)) == name } ?? false
            || ["visual-studio-code", "google-chrome"].contains(name)
    }

    private static func isPlaceholder(_ text: String) -> Bool {
        ["untitled", "без названия", "без имени", "поиск", "search", "welcome", "get started", "new tab", "новая вкладка",
         "file", "edit", "view", "файл", "правка", "вид", "back", "назад", "done", "готово", "cancel", "отмена"].contains(text.lowercased())
    }

    private static func key(_ text: String) -> String {
        String(text.lowercased().replacing("ё", with: "е").filter { $0.isLetter || $0.isNumber })
    }

    // MARK: The shelf

    /// The shelf shows names of other screenshots. It is recognized by its title and bottom row,
    /// in case it was on the screen but its position is unknown.
    static func withoutShelf(_ lines: [Line]) -> [Line] {
        let titles = ["скрины", "screenshots"], folders = ["открыть папку", "open folder"], selects = ["выбрать все", "select all"]
        func name(_ line: Line) -> String { line.text.lowercased() }
        guard let folder = lines.first(where: { line in folders.contains { name(line).hasSuffix($0) } }),
              let select = lines.first(where: { line in
                  selects.contains(name(line)) && abs(line.frame.midY - folder.frame.midY) < folder.frame.height * 1.5
                      && line.frame.minX > folder.frame.maxX
              }),
              let title = lines.last(where: { line in
                  titles.contains(name(line)) && line.frame.maxY < folder.frame.minY
                      && abs(line.frame.minX - folder.frame.minX) < 40
              }) else { return lines }
        let area = CGRect(x: min(title.frame.minX, folder.frame.minX) - 12, y: title.frame.minY - 10,
                          width: select.frame.maxX - min(title.frame.minX, folder.frame.minX) + 24,
                          height: folder.frame.maxY - title.frame.minY + 20)
        return lines.filter { !area.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }
}
