import AppKit
import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Quitting and updating must not drop what is drawn in an open editor.
    @MainActor
    @Suite struct UnsavedEditsTests {
        let state = AppState.shared

        /// An open editor (without a window) on a new picture.
        private func openEditor(edited: Bool = true) throws -> EditorModel {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("unsaved-\(UUID().uuidString).png")
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
            let item = HistoryItem(originalName: "a.png", currentURL: url, category: .other, date: Date(), isVideo: false)
            let model = try #require(EditorModel(item: item))
            if edited { model.setBackground(model.background == nil ? .ocean : nil) }
            state.openEditors[item.id] = model
            return model
        }

        private func answer(_ answers: AppState.EditsAnswer...) -> () -> Int {
            var asked = 0
            state.askAboutEdits = { _ in
                defer { asked += 1 }
                return answers[min(asked, answers.count - 1)]
            }
            return { asked }
        }

        private func cleanUp() {
            state.openEditors = [:]
            state.askAboutEdits = { _ in .cancel }
        }

        @Test func quitsAtOnceWithoutUnsavedEdits() throws {
            defer { cleanUp() }
            _ = try openEditor(edited: false)
            #expect(AppDelegate().applicationShouldTerminate(NSApplication.shared) == .terminateNow)
        }

        @Test func quitWaitsForAnAnswer() async throws {
            defer { cleanUp() }
            _ = try openEditor()
            let asked = answer(.cancel)
            #expect(AppDelegate().applicationShouldTerminate(NSApplication.shared) == .terminateCancel)
            for _ in 0..<100 where asked() == 0 { try await Task.sleep(for: .milliseconds(10)) }
            #expect(asked() == 1)
            #expect(state.openEditors.count == 1)
        }

        @Test func saveWritesTheEdits() async throws {
            defer { cleanUp() }
            let model = try openEditor()
            let before = try Data(contentsOf: model.item.currentURL)
            _ = answer(.save)
            #expect(await state.settleEdits())
            #expect(try Data(contentsOf: model.item.currentURL) != before)
            #expect(state.openEditors.isEmpty)
        }

        @Test func dontSaveLeavesTheFile() async throws {
            defer { cleanUp() }
            let model = try openEditor()
            let before = try Data(contentsOf: model.item.currentURL)
            _ = answer(.discard)
            #expect(await state.settleEdits())
            #expect(try Data(contentsOf: model.item.currentURL) == before)
            #expect(state.openEditors.isEmpty)
        }

        @Test func cancelKeepsTheEditor() async throws {
            defer { cleanUp() }
            let model = try openEditor()
            _ = answer(.cancel)
            #expect(await !state.settleEdits())
            #expect(model.hasUnsavedWork)
            #expect(state.openEditors.count == 1)
        }

        @Test func everyEditorIsAskedAbout() async throws {
            defer { cleanUp() }
            _ = try openEditor()
            _ = try openEditor()
            _ = try openEditor(edited: false)
            let asked = answer(.save, .discard)
            #expect(await state.settleEdits())
            #expect(asked() == 2)
        }

        @Test func failedSaveKeepsTheAppRunning() async throws {
            defer { cleanUp() }
            let model = try openEditor()
            try FileManager.default.removeItem(at: model.item.currentURL)
            _ = answer(.save)
            #expect(await !state.settleEdits())
            #expect(model.errorText != nil)
        }

        @Test func updateIsNotStartedAfterCancel() async throws {
            defer { cleanUp() }
            _ = try openEditor()
            let asked = answer(.cancel)
            state.availableUpdate = AvailableUpdate(version: "99", url: URL(fileURLWithPath: "/nowhere.zip"), notes: "")
            defer { state.availableUpdate = nil }
            state.installUpdate()
            for _ in 0..<100 where state.installingUpdate { try await Task.sleep(for: .milliseconds(10)) }
            #expect(asked() == 1)
            #expect(!state.installingUpdate)
            // The download was not even tried.
            #expect(state.updateInstallError == nil)
        }
    }
}
