import AppKit
import Testing
@testable import ScreenShelf

/// The whole way from a picture of Telegram to the name of its file. The window is drawn with made up people:
/// the chats on the left, the open one on a blue row, and a profile, a chat or settings on the right.
@Suite struct TelegramNameTests {
    enum Pane {
        /// A page about a person, or a group and so on: it depends on the status and buttons.
        case profile(status: String?, fields: [(String, String)], tabs: Bool)
        case chat(status: String?, composer: String?)
        case settings
    }

    struct Window {
        var name: String
        var pane: Pane
        /// Another person in the blue row. nil: the same one.
        var selected: String?
        var others = ["Костя", "Дача", "Ольга Белова", "Работа", "Лев"]
        var dark = false
        var english = false
        var saved = true
        var size = CGSize(width: 850, height: 760)
    }

    private static let ru = (phone: ("номер телефона", "+7 701 123 45 67"), user: ("имя пользователя", "@example_name"), id: ("peer id", "1234567890"))
    private static let en = (phone: ("phone", "+7 701 123 45 67"), user: ("username", "@example_name"), id: ("peer id", "1234567890"))

    private static func person(_ name: String, status: String? = "был(а) сегодня в 12:30", username: Bool = true, phone: Bool = true,
                               tabs: Bool = true, english: Bool = false) -> Window {
        let text = english ? en : ru
        let fields = (phone ? [text.phone] : []) + (username ? [text.user] : []) + [text.id]
        return Window(name: name, pane: .profile(status: status, fields: fields, tabs: tabs), english: english)
    }

    // MARK: Drawing

    private static func draw(_ window: Window) throws -> CGImage {
        let size = window.size
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

        func rgb(_ hex: Int) -> NSColor {
            NSColor(deviceRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        let back = rgb(window.dark ? 0x18222D : 0xFFFFFF), page = rgb(window.dark ? 0x131415 : 0xEFEFF3)
        let ink = window.dark ? NSColor.white : .black, gray = rgb(0x8E8E93), blue = rgb(window.dark ? 0x3E6A97 : 0x3390EC)
        func fill(_ color: NSColor, _ rect: CGRect) {
            color.setFill()
            NSRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height).fill()
        }
        func circle(_ color: NSColor, _ rect: CGRect) {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)).fill()
        }
        enum Align { case left, center, right }
        func text(_ string: String, _ x: CGFloat, _ top: CGFloat, _ font: CGFloat, _ color: NSColor, bold: Bool = false, _ align: Align = .left) {
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: font, weight: bold ? .semibold : .regular), .foregroundColor: color]
            let box = (string as NSString).size(withAttributes: attributes)
            let left = align == .left ? x : align == .center ? x - box.width / 2 : x - box.width
            (string as NSString).draw(at: NSPoint(x: left, y: size.height - top - box.height), withAttributes: attributes)
        }

        fill(back, CGRect(origin: .zero, size: size))
        let edge: CGFloat = 300, middle = (edge + size.width) / 2
        fill(page, CGRect(x: edge, y: 0, width: size.width - edge, height: size.height))
        let en = window.english

        // The list on the left.
        if case .settings = window.pane {
            text(en ? "Settings" : "Настройки", 150, 16, 13, ink, bold: true, .center)
            let rows = en ? ["My Profile", "General", "Notifications and Sounds", "Privacy and Security", "Data and Storage", "Appearance", "Language"]
                : ["Мой профиль", "Общие настройки", "Уведомления и звуки", "Конфиденциальность", "Данные и память", "Оформление", "Язык"]
            for (index, row) in rows.enumerated() {
                let top = 90 + CGFloat(index) * 42
                if index == 1 { fill(blue, CGRect(x: 0, y: top, width: edge, height: 42)) }
                text(row, 50, top + 12, 13, index == 1 ? .white : ink)
            }
            text(rows[1], middle, 16, 13, ink, bold: true, .center)
            for (index, row) in (en ? ["Accept Incoming Calls", "Sidebar", "Text Size"] : ["Принимать звонки", "Боковая панель", "Размер текста"]).enumerated() {
                text(row, edge + 30, 90 + CGFloat(index) * 40, 13, ink)
            }
        } else {
            text(en ? "Chats" : "Чаты", 183, 16, 13, ink, bold: true, .center)
            text(en ? "Search (⌘K)" : "Поиск (⌘K)", 155, 58, 13, gray, .center)
            var names = window.others
            names.insert(window.selected ?? window.name, at: 3)
            for (index, name) in names.enumerated() {
                let top = 127 + CGFloat(index) * 69, open = index == 3
                if open {
                    blue.setFill()
                    NSBezierPath(roundedRect: NSRect(x: 6, y: size.height - top - 68, width: edge - 12, height: 67), xRadius: 12, yRadius: 12).fill()
                }
                circle(rgb(0xE58A54), CGRect(x: 10, y: top + 9, width: 50, height: 50))
                text(String(name.prefix(18)), 78, top + 9, 13, open ? .white : ink, bold: true)
                text(["12:30", "Пт", "24.12.26"][index % 3], 290, top + 9, 12, open ? .white : gray, .right)
                text(en ? "See you tomorrow" : "Увидимся завтра утром", 78, top + 28, 13, open ? .white : gray)
            }
        }

        switch window.pane {
        case .settings: break
        case let .chat(status, composer):
            fill(back, CGRect(x: edge, y: 0, width: size.width - edge, height: 50))
            circle(rgb(0x54A0E5), CGRect(x: edge + 12, y: 7, width: 36, height: 36))
            text(window.name, edge + 56, 8, 13, ink, bold: true)
            if let status { text(status, edge + 56, 26, 12, gray) }
            // Outgoing messages are blue too.
            for (index, message) in ["Купи хлеб и молоко", "Поиск", "Звонок был вчера", "Игорь"].enumerated() {
                let top = 120 + CGFloat(index) * 80
                fill(blue, CGRect(x: size.width - 260, y: top, width: 240, height: 56))
                text(message, size.width - 250, top + 8, 13, .white)
                text("12:3\(index)", size.width - 30, top + 34, 11, .white, .right)
            }
            if let composer {
                fill(back, CGRect(x: edge, y: size.height - 50, width: size.width - edge, height: 50))
                text(composer, edge + 60, size.height - 34, 13, gray)
            }
        case let .profile(status, fields, tabs):
            if window.saved { text(en ? "Edit" : "Изм.", size.width - 14, 16, 13, blue, .right) }
            circle(rgb(0x54A0E5), CGRect(x: middle - 50, y: 48, width: 100, height: 100))
            text(window.name, middle, 158, 17, ink, bold: true, .center)
            if let status { text(status, middle, 184, 13, gray, .center) }
            let buttons = en ? ["call", "video", "mute", "search", "more"] : ["звонок", "видео", "звук", "поиск", "ещё"]
            for (index, button) in buttons.enumerated() {
                let x = middle + CGFloat(index - 2) * 75
                fill(back, CGRect(x: x - 34, y: 226, width: 68, height: 66))
                circle(blue, CGRect(x: x - 10, y: 238, width: 20, height: 20))
                text(button, x, 270, 12, blue, .center)
            }
            var top: CGFloat = 316
            for (caption, value) in fields {
                fill(back, CGRect(x: edge + 20, y: top - 8, width: size.width - edge - 40, height: 54))
                text(caption, edge + 32, top, 12, gray)
                text(value, edge + 32, top + 18, 13, ink)
                top += 58
            }
            if tabs {
                for (index, tab) in (en ? ["Media", "Files", "Links", "Voice"] : ["Медиа", "Файлы", "Ссылки", "Голосовые"]).enumerated() {
                    text(tab, edge + 110 + CGFloat(index) * 85, 520, 13, blue)
                }
            }
        }
        return try #require(bitmap.cgImage)
    }

    /// The name of the file for a part of the window, given in points.
    private static func fileName(_ window: Window, part: CGRect? = nil, fullScreen: Bool = false) async throws -> String {
        let whole = CGRect(origin: .zero, size: window.size), part = part ?? whole
        let image = try #require(draw(window).cropping(to: CGRect(x: part.minX * 2, y: part.minY * 2, width: part.width * 2, height: part.height * 2)))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("telegram-\(UUID().uuidString).png")
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = part.size
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        // macOS writes the same into a real screenshot.
        let origin = CGPoint(x: 40, y: 60)
        let area = [part.minX + origin.x, part.minY + origin.y, part.width, part.height].map(Double.init)
        for (key, value) in [("kMDItemScreenCaptureGlobalRect", area as Any), ("kMDItemScreenCaptureType", "selection")] {
            let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
            _ = data.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:" + key, $0.baseAddress, data.count, 0, 0) }
        }
        let app = AppInfo(short: "telegram", bundleID: "ru.keepcoder.Telegram")
        let windows = [ScreenWindow(app: app, bounds: whole.offsetBy(dx: origin.x, dy: origin.y))]
        let screen = await ScreenReader.read(url, lines: OCRService.recognize(url: url), windows: windows, frontApp: app)
        return Namer.baseName(NameInput(appShort: screen.app?.short, subject: screen.subject, date: Date(), isVideo: false,
                                        language: window.english ? .english : .russian))
    }

    private static func expect(_ window: Window, part: CGRect? = nil, _ name: String, _ comment: Comment? = nil,
                               at location: SourceLocation = #_sourceLocation) async throws {
        let actual = try await fileName(window, part: part)
        #expect(actual == name, comment, sourceLocation: location)
    }

    // MARK: Profiles

    /// The reported case: a username was the only field the app knew, so without it the profile wasn't one.
    @Test func cutAtTheBottom() async throws {
        // With tabs, without them, one card, no cards, right after the buttons.
        for username in [true, false] {
            for height: CGFloat in [760, 545, 500, 440, 372, 312, 292] {
                try await Self.expect(Self.person("Игорь", username: username), part: CGRect(x: 0, y: 0, width: 850, height: height),
                                      "telegram-профиль-Игорь", "height \(height), username \(username)")
            }
        }
    }

    @Test func cutOnOtherSides() async throws {
        let window = Self.person("Марина Лебедева", username: false)
        for share: CGFloat in [0.05, 0.1] {
            let x = 850 * share, y = 760 * share
            try await Self.expect(window, part: CGRect(x: x, y: 0, width: 850 - x, height: 560), "telegram-профиль-Марина-Лебедева", "left \(share)")
            try await Self.expect(window, part: CGRect(x: 0, y: 0, width: 850 - x, height: 560), "telegram-профиль-Марина-Лебедева", "right \(share)")
            try await Self.expect(window, part: CGRect(x: 0, y: y, width: 850, height: 560), "telegram-профиль-Марина-Лебедева", "top \(share)")
            try await Self.expect(window, part: CGRect(x: x, y: y, width: 850 - 2 * x, height: 440), "telegram-профиль-Марина-Лебедева", "all \(share)")
        }
        // Without the list of chats.
        try await Self.expect(window, part: CGRect(x: 302, y: 0, width: 548, height: 600), "telegram-профиль-Марина-Лебедева")
        try await Self.expect(window, part: CGRect(x: 330, y: 40, width: 490, height: 260), "telegram-профиль-Марина-Лебедева")
    }

    @Test(arguments: ["был(а) недавно", "была вчера в 21:40", "в сети", "был(а) 5 минут назад", "на этой неделе", nil])
    func anyStatus(status: String?) async throws {
        try await Self.expect(Self.person("Игорь", status: status, username: false, tabs: false), "telegram-профиль-Игорь")
        var stranger = Self.person("Игорь", status: status, username: true, phone: false)
        stranger.saved = false
        try await Self.expect(stranger, part: CGRect(x: 0, y: 0, width: 850, height: 380), "telegram-профиль-Игорь")
    }

    @Test(arguments: [("Лёва", "Лёва"), ("Марина", "Марина"), ("Willian", "Willian"), ("Emil Hill", "Emil-Hill"), ("Игорь 🎸", "Игорь"),
                      ("Анна Белова", "Анна-Белова"), ("Александра Константинопольская", "Александра-Константинопольская")])
    func names(name: String, title: String) async throws {
        try await Self.expect(Self.person(name, username: false), part: CGRect(x: 0, y: 0, width: 850, height: 480), "telegram-профиль-" + title)
    }

    @Test(arguments: [true, false], [true, false])
    func themesAndLanguages(dark: Bool, english: Bool) async throws {
        var window = Self.person("Marina", status: english ? "last seen recently" : "был(а) недавно", username: false, english: english)
        window.dark = dark
        try await Self.expect(window, part: CGRect(x: 0, y: 0, width: 850, height: 450), english ? "telegram-profile-Marina" : "telegram-профиль-Marina")
        var chat = Window(name: "Marina", pane: .chat(status: english ? "last seen recently" : "был(а) недавно", composer: english ? "Message..." : "Сообщение..."))
        chat.dark = dark
        chat.english = english
        try await Self.expect(chat, english ? "telegram-chat-with-Marina" : "telegram-чат-Marina")
    }

    /// Different people are different names, so no numbers.
    @Test func threePeopleInARow() async throws {
        var names: [String] = []
        for person in ["Игорь", "Вера", "Marina"] { names.append(try await Self.fileName(Self.person(person, username: false))) }
        #expect(names == ["telegram-профиль-Игорь", "telegram-профиль-Вера", "telegram-профиль-Marina"])
    }

    // MARK: When the name isn't under the picture

    @Test func nameFromTheBlueRow() async throws {
        // The top with the name is not in the picture.
        let cut = CGRect(x: 0, y: 215, width: 850, height: 500)
        try await Self.expect(Self.person("Игорь", username: false), part: cut, "telegram-профиль-Игорь")
        try await Self.expect(Window(name: "Вера", pane: .chat(status: "в сети", composer: "Сообщение...")), part: cut, "telegram-чат-Вера")
        // The name on the right is more important: the profile may be opened from a group.
        var member = Self.person("Игорь", username: false)
        member.selected = "Поход"
        try await Self.expect(member, "telegram-профиль-Игорь")
    }

    @Test func nameFromTheUsername() async throws {
        try await Self.expect(Self.person("Игорь"), part: CGRect(x: 302, y: 215, width: 548, height: 400), "telegram-профиль-example_name".replacing("_", with: "-"))
    }

    /// No name is better than a name from another row.
    @Test func noNameAtAll() async throws {
        try await Self.expect(Self.person("Игорь", username: false), part: CGRect(x: 302, y: 215, width: 548, height: 400), "telegram-профиль")
        try await Self.expect(Window(name: "Вера", pane: .chat(status: "в сети", composer: "Сообщение...")),
                              part: CGRect(x: 302, y: 60, width: 548, height: 500), "telegram-чат")
        // The open chat is not in the visible part of the list.
        try await Self.expect(Window(name: "Вера", pane: .chat(status: "в сети", composer: "Сообщение...")),
                              part: CGRect(x: 0, y: 60, width: 850, height: 250), "telegram-чат")
        // Half of the name is cut off.
        try await Self.expect(Window(name: "Вера Белова", pane: .chat(status: nil, composer: nil)),
                              part: CGRect(x: 100, y: 200, width: 700, height: 400), "telegram-чат")
    }

    // MARK: Not profiles

    @Test(arguments: [("Вера", "была недавно", "telegram-чат-Вера"), ("Соседи", "12 участников, 3 в сети", "telegram-группа-Соседи"),
                      ("Новости города", "1 204 подписчика", "telegram-канал-Новости-города"), ("Погода", "бот", "telegram-чат-Погода"),
                      ("Weather", "18 members", "telegram-группа-Weather"), ("City News", "2 310 subscribers", "telegram-канал-City-News"),
                      ("marIanna", "был(а) недавно", "telegram-чат-marlanna")])
    func chats(name: String, status: String, file: String) async throws {
        let window = Window(name: name, pane: .chat(status: status, composer: status.contains("подписчик") ? nil : "Сообщение..."))
        try await Self.expect(window, file)
        try await Self.expect(window, part: CGRect(x: 302, y: 0, width: 548, height: 500), file)
    }

    @Test func lettersThatLookAlike() {
        #expect(TelegramFinder.fixed("marIanna") == "marlanna")
        #expect(TelegramFinder.fixed("wiIIow") == "willow")
        #expect(TelegramFinder.fixed("marIanna", like: "marianna") == "marianna")
        #expect(TelegramFinder.fixed("marIanna", like: "Oleg") == "marlanna")
        // The row is another name, so it says nothing.
        #expect(TelegramFinder.fixed("marIanna", like: "darianna") == "marlanna")
        for name in ["Igor Ivanov", "ANNA III", "Анна I", "iOS"] { #expect(TelegramFinder.fixed(name) == name) }
    }

    /// The title says "marIanna", and the blue row of the same chat says "marianna".
    @Test func blueRowSettlesALetter() {
        func line(_ text: String, _ x: CGFloat, _ y: CGFloat) -> WindowText.Line {
            WindowText.Line(text: text, frame: CGRect(x: x, y: y, width: CGFloat(text.count) * 7, height: 13))
        }
        func subject(row: String) -> ScreenSubject? {
            var window = WindowText(lines: [line("marIanna", 356, 9), line("был(а) недавно", 356, 27), line(row, 78, 210), line("12:30", 252, 210),
                                            line("Сообщение...", 360, 726)], width: 850, height: 760, showsTop: true)
            let open = CGRect(x: 6, y: 201, width: 288, height: 67)
            window.color = { open.contains($0) ? PixelColor(red: 51, green: 144, blue: 236) : PixelColor(red: 255, green: 255, blue: 255) }
            return SubjectFinder.subject(app: "telegram", in: window)
        }
        #expect(subject(row: "marianna") == .chat("marianna"))
        #expect(subject(row: "marIanna") == .chat("marlanna"))
        #expect(subject(row: "Ольга") == .chat("marlanna"))
    }

    @Test(arguments: [("Соседи", "12 участников", "telegram-группа-Соседи"), ("Новости города", "1 204 подписчика", "telegram-канал-Новости-города"),
                      ("Погода", "бот", "telegram-чат-Погода")])
    func pagesOfGroupsAndChannels(name: String, status: String, file: String) async throws {
        try await Self.expect(Window(name: name, pane: .profile(status: status, fields: [("описание", "Просто пример"), ("ссылка", "t.me/example_name")], tabs: true)), file)
    }

    @Test(arguments: [true, false])
    func settings(english: Bool) async throws {
        var window = Window(name: "", pane: .settings)
        window.english = english
        try await Self.expect(window, english ? "telegram-settings" : "telegram-настройки")
        try await Self.expect(window, part: CGRect(x: 40, y: 60, width: 780, height: 400), english ? "telegram-settings" : "telegram-настройки")
    }

    /// The number appears only next to a file with the same name.
    @Test func numberOnlyForTheSameName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("telegram-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func add(_ base: String) throws -> String {
            let file = folder.appendingPathComponent("Screenshot \(UUID().uuidString).png")
            try Data("x".utf8).write(to: file)
            return try FileOrganizer.rename(file, toBase: base).lastPathComponent
        }
        #expect(try add("telegram-профиль-Игорь") == "telegram-профиль-Игорь.png")
        #expect(try add("telegram-профиль-Вера") == "telegram-профиль-Вера.png")
        #expect(try add("telegram-профиль-Игорь") == "telegram-профиль-Игорь-2.png")
    }
}
