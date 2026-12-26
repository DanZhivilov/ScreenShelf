import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Selection and keyboard in the History window.
    @MainActor
    @Suite struct HistoryBrowserTests {
        private let browser = HistoryBrowser.shared
        private let ids: [UUID]

        init() {
            let names = ["safari-checkout-failed", "notes-lemon-pasta", "chrome-trip-lisbon", "figma-icons-set", "safari-sales-report"]
            let items = names.enumerated().map { index, name in
                HistoryItem(originalName: "Screenshot \(index).png", currentURL: URL(fileURLWithPath: "/tmp/\(name).png"),
                            category: .other, app: name.components(separatedBy: "-")[0],
                            date: Date(timeIntervalSinceNow: -Double(index)), isVideo: false)
            }
            AppState.shared.history = items
            ids = items.map(\.id)
            browser.reset()
            browser.columns = 2
        }

        private func press(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
            browser.handleKey(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode
            )))
        }

        @Test func clicksSelectAsInFinder() {
            browser.click(ids[0])
            browser.click(ids[1])
            #expect(browser.selection == [ids[1]])
            browser.click(ids[3], modifiers: .shift)
            #expect(browser.selection == Set(ids[1...3]))
            browser.click(ids[2], modifiers: .command)
            #expect(browser.selection == [ids[1], ids[3]])
            browser.click(ids[4], modifiers: .command)
            #expect(browser.selectedItems.map(\.id) == [ids[1], ids[3], ids[4]])
        }

        @Test func keyboardMovesAndSelects() throws {
            #expect(try press(124)) // the first arrow starts from the first tile
            #expect(browser.selection == [ids[0]])
            #expect(try press(125)) // down one row
            #expect(browser.selection == [ids[2]])
            #expect(try press(124, .shift))
            #expect(browser.selection == [ids[2], ids[3]])
            #expect(try press(0, .command)) // ⌘A
            #expect(browser.selection == Set(ids))
            #expect(try press(53)) // Esc
            #expect(browser.selection.isEmpty)
            // Nothing is selected: Esc and Delete are left to the window.
            #expect(try !press(53))
            #expect(try !press(51))
        }

        @Test func hiddenScreenshotsAreNotSelected() {
            browser.selectAll()
            browser.query = "safari"
            #expect(browser.selection == [ids[0], ids[4]])
            browser.query = ""
            #expect(browser.selection == [ids[0], ids[4]])
            browser.filter = .pinned
            #expect(browser.selection.isEmpty)
        }

        @Test func commandsApplyToTheSelection() {
            let items = browser.items
            browser.click(ids[0])
            browser.click(ids[1], modifiers: .command)
            #expect(browser.targets(for: items[1]).count == 2)
            #expect(browser.targets(for: items[3]).map(\.id) == [ids[3]])
        }

        @Test func renameStartsWithTheFullFileName() throws {
            browser.click(ids[1])
            #expect(try press(15, .command)) // ⌘R
            #expect(browser.renamingID == ids[1])
            #expect(browser.draft == "notes-lemon-pasta")
        }

        @Test func searchFindsWordsInAnyOrder() {
            browser.query = "failed safari"
            #expect(browser.items.map(\.id) == [ids[0]])
            browser.query = "lisbon safari"
            #expect(browser.items.isEmpty)
        }

        @Test func welcomeGoesStepByStepAndNeverTurnsOnAutostart() {
            #expect(AppState.WelcomeStep.allCases == [.hello, .setup, .firstShot])
            #expect(AppState.shared.welcomeStep == .hello)
            let before = AppState.shared.launchAtLogin
            AppState.shared.continueWelcome()
            #expect(AppState.shared.welcomeStep == .setup)
            #expect(AppState.shared.launchAtLogin == before)
            AppState.shared.welcomeStep = .hello
        }
    }
}
