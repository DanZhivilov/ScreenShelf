import Foundation
import Testing
@testable import ScreenShelf

@Suite struct LocalizationTests {
    // MARK: Plurals

    @Test(arguments: [
        (0, "0 скринов", "0 screenshots"),
        (1, "1 скрин", "1 screenshot"),
        (2, "2 скрина", "2 screenshots"),
        (5, "5 скринов", "5 screenshots"),
        (11, "11 скринов", "11 screenshots"),
        (12, "12 скринов", "12 screenshots"),
        (21, "21 скрин", "21 screenshots"),
        (22, "22 скрина", "22 screenshots"),
        (111, "111 скринов", "111 screenshots"),
    ])
    func plurals(n: Int, ru: String, en: String) {
        #expect(Phrase.screenshots(n) == Phrase(ru, en))
    }

    // MARK: Time

    /// Noon, so that "minutes ago" doesn't cross midnight.
    private let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!

    private func time(_ secondsAgo: Double, _ language: AppLanguage) -> String {
        RelativeTime.string(for: noon.addingTimeInterval(-secondsAgo), now: noon, language: language)
    }

    @Test func recentTime() {
        #expect(time(10, .russian) == "только что")
        #expect(time(10, .english) == "Just now")
        #expect(time(5 * 60, .russian) == "5 мин назад")
        #expect(time(5 * 60, .english) == "5 min ago")
    }

    @Test func olderTime() {
        #expect(time(2 * 3600, .russian) == "10:00")
        #expect(time(2 * 3600, .english).hasPrefix("10:00"))
        #expect(time(3 * 24 * 3600, .russian) == "18 дек., 12:00")
        #expect(time(3 * 24 * 3600, .english).hasPrefix("Dec 18"))
        #expect(time(3 * 24 * 3600, .english).contains("12:00"))
    }

    // MARK: Language at launch

    @Test(arguments: [
        (nil, false, "ru-KZ", .russian),
        (nil, false, "ru", .russian),
        (nil, false, "en-US", .english),
        (nil, false, "de-DE", .english),
        (nil, false, nil, .english),
        // An upgrade from 2.9 stays Russian even if the system uses another language.
        (nil, true, "en-US", .russian),
        // A saved choice always wins.
        ("en", true, "ru-RU", .english),
        ("ru", false, "en-US", .russian),
    ] as [(String?, Bool, String?, AppLanguage)])
    func startLanguage(saved: String?, isUpgrade: Bool, system: String?, expected: AppLanguage) {
        #expect(AppLanguage.initial(saved: saved, isUpgrade: isUpgrade, systemLanguage: system) == expected)
    }

    // MARK: File names

    private func name(app: String?, video: Bool = false, duration: Double? = nil, _ language: AppLanguage) -> String {
        Namer.baseName(NameInput(appShort: app, lines: [], date: noon, isVideo: video,
                                 duration: duration, language: language))
    }

    @Test func fileNames() {
        #expect(name(app: nil, .russian) == "скрин-2026-12-21-1200")
        #expect(name(app: nil, .english) == "screenshot-2026-12-21-1200")
        #expect(name(app: nil, video: true, duration: 80, .russian) == "запись-2026-12-21-1200-1м20с")
        #expect(name(app: nil, video: true, duration: 80, .english) == "recording-2026-12-21-1200-1m20s")
        #expect(name(app: nil, video: true, duration: 7, .english) == "recording-2026-12-21-1200-7s")
    }

    @Test(arguments: AppLanguage.allCases)
    func titleReadsOwnNames(language: AppLanguage) {
        let recording = name(app: nil, video: true, duration: 80, language)
        let title = HistoryItem.title(fromBase: recording, app: nil, language: language)
        #expect(title.hasPrefix(language == .russian ? "Запись, " : "Recording, "))
        #expect(HistoryItem.title(fromBase: recording + "-2", app: nil, language: language) == title + " (2)")
        #expect(HistoryItem.title(fromBase: name(app: nil, language), app: nil, language: language)
            .hasPrefix(language == .russian ? "Скрин, " : "Screenshot, "))
    }

    /// Our English names start with "screenshot", like the macOS ones, and must not be taken for new screenshots.
    @MainActor
    @Test func ownFilesAreNotNewCaptures() {
        func isCapture(_ name: String) -> Bool {
            InboxWatcher.isSystemCapture(URL(fileURLWithPath: "/tmp/\(name)"))
        }
        #expect(!isCapture("screenshot-2026-12-21-1200.png"))
        #expect(!isCapture("screenshot-invoice-total-2.png"))
        #expect(!isCapture("recording-2026-12-21-1200-1m20s.mov"))
        #expect(isCapture("Screenshot 2026-12-21 at 12.00.00.png"))
        #expect(isCapture("Screenshot.png"))
        #expect(isCapture("Screen Recording 2026-12-21 at 12.00.00.mov"))
        #expect(isCapture("Снимок экрана 2026-12-21 в 12.00.00.png"))
    }

    // MARK: Archive

    @Test func archiveFolderIsReused() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        func archive(_ language: AppLanguage) -> String {
            FileOrganizer.archiveFolder(in: root, language: language).lastPathComponent
        }
        #expect(archive(.russian) == "Архив ScreenShelf")
        #expect(archive(.english) == "ScreenShelf Archive")

        try fm.createDirectory(at: root.appendingPathComponent("Архив ScreenShelf"), withIntermediateDirectories: true)
        #expect(archive(.english) == "Архив ScreenShelf")
    }

    // MARK: Translation

    @Test(arguments: [
        (.russian, "ru", "ru", "en"), (.russian, "en", "en", "ru"), (.russian, "de", "de", "ru"),
        (.english, "en", "en", "ru"), (.english, "ru", "ru", "en"), (.english, "de", "de", "en"),
    ] as [(AppLanguage, String, String, String)])
    func translationDirection(language: AppLanguage, detected: String, source: String, target: String) {
        let direction = ScreenTranslator.direction(detected: detected, language: language)
        #expect(direction.source == source)
        #expect(direction.target == target)
    }

    // MARK: Old files

    @Test func savedRawValuesStayRussian() {
        #expect(Category.allCases.map(\.rawValue) == ["Видео", "Код", "Переписки", "Деньги", "Соцсети", "Прочее"])
        #expect(BeautyStyle.allCases.map(\.rawValue) == ["Закат", "Океан", "Мята", "Графит"])
    }

    @Test func oldHistoryDecodes() throws {
        let json = """
        [{"id":"7D3C2A9E-1111-4C33-9E7A-2B1C3D4E5F60","originalName":"Запись экрана.mov",
          "currentURL":"file:///tmp/%D0%B7%D0%B0%D0%BF%D0%B8%D1%81%D1%8C-2026-12-01-1000-1%D0%BC20%D1%81.mov",
          "category":"Видео","date":"2026-12-01T10:00:00Z","isVideo":true,"duration":80,"failed":false,"pinned":true},
         {"id":"7D3C2A9E-2222-4C33-9E7A-2B1C3D4E5F60","originalName":"b.png","currentURL":"file:///tmp/b.png",
          "category":"Переписки","date":"2026-12-01T10:00:00Z","isVideo":false,"failed":true,
          "errorText":"Файл не дописался"}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = try decoder.decode([HistoryItem].self, from: Data(json.utf8))
        #expect(items.map(\.category) == [.video, .chats])
        #expect(items[0].title.hasPrefix("Запись, "))
        #expect(items[1].errorText == HistoryItem.unfinished.ru)
    }

    @Test func oldEditsDecode() throws {
        let style = try JSONDecoder().decode([BeautyStyle].self, from: Data(#"["Океан"]"#.utf8))
        #expect(style == [.ocean])
    }
}
