import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Private info that was hidden on the picture must not stay in the name of the file.
    @MainActor
    @Suite struct PrivateNameTests {
        let state = AppState.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("names-\(UUID().uuidString)", isDirectory: true)

        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

        private func screenshot(_ name: String, _ text: String, original: String? = nil, app: String? = "chrome") throws -> HistoryItem {
            let url = folder.appendingPathComponent(name)
            try TestPicture.save(TestPicture.draw(1300, 400, [.init(text: text, x: 60, y: 150, size: 50)]), to: url)
            return HistoryItem(originalName: original ?? "Screenshot 2026-12-23 at 17.47.36.png", currentURL: url, category: .other, app: app,
                               date: Date(timeIntervalSince1970: 1_765_700_000), isVideo: false, pinned: true)
        }

        private func cleanUp() {
            state.history.forEach { EditBackup.remove($0.id) }
            state.history = []
            state.openEditors = [:]
            state.shelf.toast = nil
            try? FileManager.default.removeItem(at: folder)
        }

        private func hide(_ item: HistoryItem) async throws -> HistoryItem {
            state.shelf.toast = nil
            state.redactPrivate(item)
            for _ in 0..<6000 where state.shelf.toast.map({ $0.text.ru.hasSuffix("…") }) ?? true { try await Task.sleep(for: .milliseconds(10)) }
            return try #require(state.history.first { $0.id == item.id })
        }

        private var files: [String] {
            get throws { try FileManager.default.contentsOfDirectory(atPath: folder.path).map(\.precomposedStringWithCanonicalMapping).sorted() }
        }

        @Test(arguments: [
            ("chrome-Call-8-777-123-45-67-tomorrow.png", "Call 8.777.123.45.67 tomorrow", "chrome-Call-tomorrow.png"),
            ("chrome-Mail-anna-example.com-now.jpg", "Mail anna@example.com now", "chrome-Mail-now.jpg"),
            ("Карта 4400 1234 5678 9010 Анна.png", "Card 4400 1234 5678 9010", "Карта Анна.png"),
            ("anna@example.com photo.png", "Mail anna@example.com", "photo.png"),
            ("telegram-чат-77771234567.png", "Call +7 777 123 45 67", "telegram-чат.png"),
        ])
        func nameOnDiskAndInTheHistory(name: String, text: String, expected: String) async throws {
            defer { cleanUp() }
            let item = try screenshot(name, text, app: name.hasPrefix("telegram") ? "telegram" : "chrome")
            let before = try Data(contentsOf: item.currentURL)
            state.history = [item]
            let hidden = try await hide(item)
            #expect(hidden.displayName == expected)
            #expect(try files == [expected])
            #expect(hidden.isPinned)
            #expect(state.shelf.toast?.text.en.contains("file name cleaned") == true)
            // Search and the history on disk.
            state.saveBeforeQuit()
            // Without identifiers and file numbers: random digits in them may look like a part of the number.
            let saved = try String(contentsOf: HistoryStore().fileURL, encoding: .utf8).replacing(#/[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}/#, with: "")
                .replacing(#/"file"\s*:\s*\{[^}]*\}/#, with: "")
            for word in ["777", "anna", "4400"] {
                #expect(!state.matches(hidden, query: word))
                #expect(!saved.contains(word), "\(word) in \(saved)")
            }
            // The original of the picture comes back into the file with the new name.
            #expect(state.hasEditBackup(hidden))
            state.restoreEdit(hidden)
            #expect(try Data(contentsOf: folder.appendingPathComponent(expected)) == before)
            #expect(try files == [expected])
        }

        /// Nothing but a number: the app and the date, as for a screenshot without a title.
        @Test func onlyANumber() async throws {
            defer { cleanUp() }
            let item = try screenshot("chrome-87771234567.png", "+7 777 123 45 67")
            state.history = [item]
            #expect(try await hide(item).displayName == "chrome-\(Namer.timestamp(item.date)).png")
        }

        @Test func anotherFileIsNotReplaced() async throws {
            defer { cleanUp() }
            let other = folder.appendingPathComponent("chrome-Call.png")
            try Data("other".utf8).write(to: other)
            let item = try screenshot("chrome-Call-87771234567.png", "Call 87771234567")
            state.history = [item]
            #expect(try await hide(item).displayName == "chrome-Call-2.png")
            #expect(try Data(contentsOf: other) == Data("other".utf8))
        }

        /// "Restore Original Name" must not bring it back. A clean original name is kept.
        @Test func originalName() async throws {
            defer { cleanUp() }
            let dropped = try screenshot("anna@example.com.png", "Mail anna@example.com", original: "anna@example.com.png")
            let renamed = try screenshot("chrome-Call-87771234567.png", "Call 87771234567")
            state.history = [dropped, renamed]
            let first = try await hide(dropped), second = try await hide(renamed)
            #expect(!first.isRenamed && !first.originalName.contains("anna"))
            #expect(second.originalName == renamed.originalName && second.isRenamed)
        }

        /// The picture was hidden by an earlier version, and the name was left.
        @Test func alreadyHidden() async throws {
            defer { cleanUp() }
            let item = try screenshot("chrome-Mail-anna-example.com.png", "Mail anna@example.com")
            #expect(try await Redactor.apply(itemID: item.id, url: item.currentURL).outcome == .hidden(1))
            state.history = [item]
            #expect(try await hide(item).displayName == "chrome-Mail.png")
        }

        @Test func ordinaryNamesStay() async throws {
            defer { cleanUp() }
            for name in ["chrome-2026-12-24-1509.png", "Order 1048576 v2.14.2.png", "photo_2026-12-26_14-30-55.png", "IMG_20261226_143055.png",
                         "550e8400-e29b-41d4-a716-446655440000.png", "1766800000123.png", "chrome-Trip-2026.png"] {
                let item = try screenshot(name, "Pay £20 and call +7 701 555 01 42")
                state.history = [item]
                #expect(try await hide(item).displayName == name)
                #expect(state.shelf.toast?.text.en.contains("name") == false)
                state.history = []
                try FileManager.default.removeItem(at: item.currentURL)
            }
        }

        /// The folder can't be changed: the picture and the message stay honest.
        @Test func nameThatCannotBeChanged() async throws {
            defer { cleanUp() }
            let item = try screenshot("chrome-Mail-anna-example.com.png", "Mail anna@example.com")
            state.history = [item]
            let rename = state.renameFile
            state.renameFile = { _, _ in throw CocoaError(.fileWriteNoPermission) }
            defer { state.renameFile = rename }
            #expect(try await hide(item).displayName == item.displayName)
            #expect(state.shelf.toast?.text.en.contains("still in the file name") == true)
        }

        @Test func inTheEditor() async throws {
            defer { cleanUp() }
            let item = try screenshot("chrome-Mail-anna-example.com.png", "Mail anna@example.com")
            state.history = [item]
            let model = try #require(EditorModel(item: item))
            model.addPrivateBlurs()
            guard case let .saved(saved) = await state.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(saved.displayName == "chrome-Mail.png" && state.history[0].displayName == "chrome-Mail.png")
            #expect(try files == ["chrome-Mail.png"])
        }

        /// The cover was removed by hand, so this is not private for the user.
        @Test func removedCoverKeepsTheName() async throws {
            defer { cleanUp() }
            let item = try screenshot("chrome-Mail-anna-example.com.png", "Mail anna@example.com")
            state.history = [item]
            let model = try #require(EditorModel(item: item))
            model.addPrivateBlurs()
            _ = await model.finishPrivateSearch()
            model.undo()
            model.setBackground(model.background == nil ? .ocean : nil)
            guard case let .saved(saved) = await state.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(saved.displayName == item.displayName)
        }

        @Test func onlyWhatWasFound() {
            func cleaned(_ name: String, _ found: String...) -> String? {
                PrivateName.cleaned(name, of: found, app: "chrome", date: .now, language: .english)
            }
            #expect(cleaned("Top 20 songs", "£20") == nil)
            #expect(cleaned("Budget £20 trip", "£20 ") == "Budget trip")
            #expect(cleaned("IMG_9877712345678", "+7 771 234 56 78") == nil)
            #expect(cleaned("Joanna-example.com", "anna@example.com") == nil)
            #expect(cleaned("Trip (8 777 123-45-67)", "+7 777 123 45 67") == "Trip")
            #expect(cleaned("Order 1048576, 777 123 45 67", "8 777 123 45 67") == "Order 1048576")
        }

        // MARK: Automatic names of new screenshots

        @Test(arguments: [
            "4400 1234 5678 9010", "4400.1234.5678.9010", "4400–1234–5678–9010", "+7 777 123 45 67", "8.777.123.45.67", "8 777 123–45–67",
            "anna@mail.ru", "анна@почта.рф", "wJalrXUtnFEMI/K7MDENG", "sk-proj-abc123def456", "0123456789abcdef0123",
            "Код 481205", "123 456", "123-456", "G-123456", "900101300123", "40817810099910004312",
        ])
        func automaticNames(text: String) {
            let secret = Set(text.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() }.filter { $0.count > 2 && $0 != "код" })
            for subject in [ScreenSubject.title("Letter \(text) today"), .chat("Letter \(text)"), .profile("Letter \(text)"), .group("Letter \(text)"),
                            .channel("Letter \(text)")] {
                let name = Namer.baseName(NameInput(appShort: "chrome", subject: subject, date: Date(timeIntervalSince1970: 1_765_700_000), isVideo: false))
                let words = Set(name.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() })
                #expect(words.isDisjoint(with: secret), "\(name)")
                #expect(name.contains("Letter"))
            }
        }
    }
}
