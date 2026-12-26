import AppKit
import Foundation
import Testing
@testable import ScreenShelf

/// All chats and people here are made up.
@Suite struct ScreenSubjectTests {
    private func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ height: CGFloat = 13) -> WindowText.Line {
        WindowText.Line(text: text, frame: CGRect(x: x, y: y, width: CGFloat(text.count) * height * 0.55, height: height))
    }

    private func subject(_ app: String, _ lines: [WindowText.Line], width: CGFloat = 855, height: CGFloat = 1073,
                         top: Bool = true) -> ScreenSubject? {
        SubjectFinder.subject(app: app, in: WindowText(lines: lines, width: width, height: height, showsTop: top), userName: "anna")
    }

    // MARK: Messengers

    private var chatList: [WindowText.Line] {
        [line("Чаты", 170, 24), line("Поиск (⌘K)", 120, 64),
         line("Артём", 72, 110), line("Видеосообщение", 72, 130), line("15:40", 240, 110),
         line("Костя", 72, 180), line("Стикер", 72, 200), line("Дача", 72, 250), line("Оля: всё купила", 72, 270)]
    }

    private var openChat: [WindowText.Line] {
        [line("Артём", 356, 17), line("был(а) 7 минут назад", 356, 33), line("Закреплённое сообщение", 342, 65),
         line("Пришли фото с дачи", 340, 240), line("Сообщение...", 374, 1034)]
    }

    /// The reported case: near-identical screenshots of one chat got words from the menu and the chat list.
    @Test func openChatNotTheList() {
        let moved = chatList.map { line($0.text, $0.frame.minX, $0.frame.minY == 110 ? 320 : $0.frame.minY) }
        for list in [chatList, moved, chatList.reversed()] {
            #expect(subject("telegram", list + openChat) == .chat("Артём"))
        }
    }

    @Test func unclearChat() {
        #expect(subject("telegram", chatList) == .chat(nil))
        #expect(subject("telegram", [line("Пришли фото с дачи", 30, 40), line("Держи", 300, 90)], top: false) == .chat(nil))
        // A number instead of a name is private.
        #expect(subject("whatsapp", [line("+7 701 123 45 67", 356, 17), line("в сети", 356, 33)]) == .chat(nil))
    }

    @Test(arguments: ["last seen today at 14:01", "12 members, 3 online", "был(-а) сегодня в 12:30", "печатает…", "1 204 подписчика"])
    func statusUnderTheName(status: String) {
        #expect(subject("whatsapp", [line("Design Team", 356, 17), line(status, 356, 33)]) == .chat("Design Team"))
    }

    @Test func channelFromTheMessageField() {
        #expect(subject("slack", [line("# general", 28, 110), line("Message #design", 304, 1030)]) == .chat("design"))
    }

    // MARK: Profiles in messengers

    /// A profile in place of the chat: the name is under the picture, far below the window title.
    private func profile(_ name: String, status: String = "был(а) недавно", title: String = "Информация",
                         labels: [String] = ["мобильный", "имя пользователя", "о себе"]) -> [WindowText.Line] {
        func centered(_ text: String, _ y: CGFloat, _ height: CGFloat) -> WindowText.Line {
            let width = CGFloat(text.count) * height * 0.55
            return WindowText.Line(text: text, frame: CGRect(x: 590 - width / 2, y: y, width: width, height: height))
        }
        return [centered(title, 18, 14), line("Изм.", 800, 18), centered(name, 196, 22), centered(status, 224, 13),
                centered("сообщение", 290, 11)]
            + labels.enumerated().flatMap { [line($1, 360, 340 + CGFloat($0) * 50, 12), line("value \($0)", 360, 357 + CGFloat($0) * 50, 14)] }
    }

    @Test func openProfile() {
        #expect(subject("telegram", chatList + profile("Артём")) == .profile("Артём"))
        #expect(subject("telegram", profile("Anna Smith", status: "last seen recently", title: "Info",
                                            labels: ["mobile", "username", "bio"])) == .profile("Anna Smith"))
        #expect(subject("telegram", chatList + profile("Дача", status: "12 участников", labels: ["описание", "ссылка"])) == .group("Дача"))
        // Only the profile is in the picture, without the top of the window.
        #expect(subject("telegram", profile("Артём").filter { $0.frame.minY > 100 }, top: false) == .profile("Артём"))
        // A phone or a username instead of a status.
        #expect(subject("whatsapp", profile("Оля", status: "+7 701 123 45 67", labels: ["Телефон", "О себе"])) == .profile("Оля"))
    }

    /// Telegram Desktop: the picture is on the left, the name and the status start at one line.
    @Test func profileCard() {
        let card = [line("Информация", 300, 210, 15), line("Артём Иванов", 390, 262, 17), line("был(а) вчера в 21:40", 390, 286, 13),
                    line("+7 701 123 45 67", 370, 350, 14), line("Телефон", 370, 368, 12), line("@artem", 370, 400, 14),
                    line("Имя пользователя", 370, 418, 12), line("Уведомления", 370, 460, 14)]
        #expect(subject("telegram", chatList + card) == .profile("Артём Иванов"))
    }

    @Test func privateNameOfAProfile() {
        #expect(subject("telegram", profile("+7 701 123 45 67")) == .profile(nil))
    }

    @Test func chatIsNotAProfile() {
        // The profile is open next to the chat: the chat is still the main thing.
        let column = profile("Артём").filter { $0.frame.minY > 100 }.map { WindowText.Line(text: $0.text, frame: $0.frame.offsetBy(dx: 450, dy: 0)) }
        #expect(subject("telegram", chatList + openChat + column, width: 1200) == .chat("Артём"))
        // "typing" in the list of chats, and words from a profile in a message.
        let typing = chatList + [line("печатает…", 72, 130), line("телефон", 340, 400), line("о себе", 340, 440)]
        #expect(subject("telegram", typing) == .chat(nil))
        #expect(subject("telegram", chatList + [line("Телефон", 340, 300)]) == .chat(nil))
    }

    /// The whole way: a drawn profile, text recognition and the name of the file.
    @Test func drawnProfile() async throws {
        let size = NSSize(width: 520, height: 700)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1040, pixelsHigh: 1400, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.systemBlue.setFill()
        NSBezierPath(ovalIn: NSRect(x: 210, y: 540, width: 100, height: 100)).fill()
        func draw(_ text: String, _ x: CGFloat?, _ top: CGFloat, _ fontSize: CGFloat, _ color: NSColor = .black) {
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: color]
            let box = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: NSPoint(x: x ?? (size.width - box.width) / 2, y: size.height - top - box.height), withAttributes: attributes)
        }
        draw("Информация", nil, 16, 14)
        draw("Марина Лебедева", nil, 176, 22)
        draw("была недавно", nil, 206, 13, .gray)
        for (index, row) in [("мобильный", "+7 701 123 45 67"), ("имя пользователя", "@marina_example"), ("о себе", "Люблю горы")].enumerated() {
            draw(row.0, 40, 300 + CGFloat(index) * 60, 12, .gray)
            draw(row.1, 40, 318 + CGFloat(index) * 60, 14)
        }
        NSGraphicsContext.restoreGraphicsState()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("profile-\(UUID().uuidString).png")
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let screen = await ScreenReader.read(url, lines: OCRService.recognize(url: url), windows: [], frontApp: chat)
        #expect(screen.subject == .profile("Марина Лебедева"))
        let name = Namer.baseName(NameInput(appShort: "telegram", subject: screen.subject, date: Date(), isVideo: false, language: .russian))
        #expect(name == "telegram-профиль-Марина-Лебедева")
    }

    // MARK: Browsers

    @Test func activeTab() {
        let lines = [line("Inbox (12) - Mail", 124, 14), line("Trip to Lisbon - Google Docs", 358, 14),
                     line("docs.example.com/d/42", 126, 52), line("Day 1. Arrive at the airport", 80, 240)]
        let window = WindowText(lines: lines, width: 1500, height: 1000, showsTop: true) { $0.minX > 300 && $0.minX < 500 }
        #expect(SubjectFinder.subject(app: "chrome", in: window) == .title("Trip to Lisbon"))
    }

    @Test func safariTabBySite() {
        let lines = [line("sound.example.io/app", 300, 20), line("Bookmarks", 150, 52), line("Search results", 290, 52),
                     line("Weather for the weekend", 370, 84)]
        // The site icon is read as different letters. The name must stay the same.
        for icon in ["", "I ", "II ", "G ", "• "] {
            #expect(subject("safari", lines + [line(icon + "Text to Speech | Example", 640, 84)], width: 1500) == .title("Text to Speech"))
        }
    }

    @Test func pageHeading() {
        let text = (0..<5).map { line("Small tools do one thing and do it well", 80, 260 + CGFloat($0) * 30, 16) }
        #expect(subject("safari", [line("Why small tools win", 80, 180, 40)] + text, top: false) == .title("Why small tools win"))
        #expect(subject("safari", text, top: false) == nil)
    }

    @Test func smallCardAndReceipt() {
        let card = [line("Trip to Lisbon", 20, 20, 25), line("Gate", 20, 70, 16), line("B14", 120, 68, 23), line("Host", 20, 110, 18),
                    line("+1 555 0142", 120, 110, 18), line("Check in", 20, 150, 19)]
        #expect(subject("safari", card, top: false) == .title("Trip to Lisbon"))
        let receipt = [line("Flat white", 20, 60, 10), line("Croissant", 20, 80, 10), line("Orange juice", 20, 100, 11), line("TOTAL", 20, 160, 20)]
        #expect(subject("preview", receipt, top: false) == nil)
    }

    // MARK: Editors, terminals, Finder, tables

    @Test func editorFile() {
        let side = [line("main.py", 30, 110), line("notes.md", 30, 132)]
        #expect(subject("vscode", side + [line("cart.ts", 340, 45), line("index.ts", 510, 45), line("src › cart › cart.ts", 324, 76)],
                        width: 1600) == .title("cart.ts"))
        #expect(subject("vscode", side + [line("weather-app", 760, 10)], width: 1600) == .title("weather-app"))
    }

    @Test func terminalFolder() {
        #expect(subject("terminal", [line("tiny-tools — -zsh — 120×30", 350, 9)], width: 900) == .title("tiny-tools"))
        #expect(subject("terminal", [line("anna — -zsh — 80×24", 350, 9), line("anna@mac weather-app %", 12, 60)],
                        width: 900) == .title("weather-app"))
    }

    @Test func finderFolder() {
        #expect(subject("finder", [line("Загрузки", 36, 88), line("Документы", 270, 16), line("Отчёт", 225, 152)],
                        width: 900) == .title("Документы"))
    }

    @Test func tableNumbersAreNotATitle() {
        let cells = (0..<4).flatMap { row in (0..<4).map { line("\(2040 + row * 4 + $0)", 20 + CGFloat($0) * 130, 90 + CGFloat(row) * 28) } }
        let months = ["Month", "January", "February"].enumerated().map { line($1, 600, 90 + CGFloat($0) * 28) }
        #expect(subject("numbers", cells + months, top: false) == nil)
        #expect(subject("numbers", [line("Family Budget 2026", 480, 9)] + cells, width: 1100) == .title("Family Budget 2026"))
    }

    @Test func shelfIsIgnored() {
        let page = [line("Checkout failed", 80, 180, 30), line("Try again", 80, 260), line("Line 42", 80, 290), line("Details", 80, 320)]
        let shelf = [line("Скрины", 1400, 700, 28), line("Окно костя стикер", 1484, 760, 40), line("Открыть папку", 1420, 930, 12),
                     line("Выбрать все", 1602, 930, 12)]
        #expect(subject("safari", page + shelf, width: 1700, top: false) == .title("Checkout failed"))
    }

    // MARK: Main window

    private let chat = AppInfo(short: "telegram", bundleID: "chat"), browser = AppInfo(short: "chrome", bundleID: "browser")
    private let screen = CaptureArea(kind: .display, rect: CGRect(x: 0, y: 0, width: 1710, height: 1107))

    @Test func mainWindow() {
        let windows = [ScreenWindow(app: AppInfo(short: "x", bundleID: "x"), bounds: CGRect(x: 1380, y: 700, width: 312, height: 380), isOwn: true),
                       ScreenWindow(app: browser, bounds: CGRect(x: 855, y: 34, width: 855, height: 1073)),
                       ScreenWindow(app: chat, bounds: CGRect(x: 0, y: 34, width: 855, height: 1073))]
        // Whole screen: the active app. The shelf covers a part of its window.
        let front = MainWindow.find(in: screen, windows: windows, frontApp: browser)
        #expect(front?.app == browser)
        #expect(front?.covers.count == 1)
        // A part of the screen: what is in it, whatever app is active.
        let area = CaptureArea(kind: .selection, rect: CGRect(x: 300, y: 40, width: 500, height: 900))
        #expect(MainWindow.find(in: area, windows: windows, frontApp: browser)?.app == chat)
        #expect(MainWindow.find(in: screen, windows: [], frontApp: browser) == nil)
    }
}
