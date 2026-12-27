import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// "Hide Private Info" in the editor, and then "Done" before the search is over.
    @MainActor
    @Suite struct EditorSearchTests {
        let state = AppState.shared
        let place = CGRect(x: 50, y: 40, width: 300, height: 60)

        /// The search waits until the test lets it go.
        @MainActor
        final class Search {
            private var waiting: CheckedContinuation<[CGRect], Error>?
            private var answer: Result<[CGRect], Error>?

            func run() async throws -> [CGRect] {
                if let answer { return try answer.get() }
                return try await withCheckedThrowingContinuation { waiting = $0 }
            }

            func finish(_ result: Result<[CGRect], Error>) {
                answer = result
                waiting?.resume(with: result)
                waiting = nil
            }
        }

        struct Broken: Error {}

        private func openEditor() throws -> (EditorModel, Search) {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(600, 300, [.init(text: "Number", x: 60, y: 50)]), to: url)
            let item = TestPicture.item(url), model = try #require(EditorModel(item: item)), search = Search()
            model.searchForPrivate = { _, _ in try await search.run().map { PrivatePlace(area: $0, texts: []) } }
            state.history = [item]
            state.openEditors[item.id] = model
            return (model, search)
        }

        private func cleanUp(_ model: EditorModel) {
            state.openEditors = [:]
            state.history = []
            state.askAboutEdits = { _ in .cancel }
            EditBackup.remove(model.item.id)
            try? FileManager.default.removeItem(at: model.item.currentURL)
        }

        private func isOpen(_ model: EditorModel) -> Bool { state.openEditors[model.item.id] != nil }

        private func wait(until done: () -> Bool) async throws {
            for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
            try #require(done())
        }

        @Test func doneWaitsForTheSearch() async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            let before = try Data(contentsOf: model.item.currentURL)
            model.addPrivateBlurs()
            state.finishEditing(model)
            try await Task.sleep(for: .milliseconds(100))
            #expect(isOpen(model))
            #expect(model.isFinishing, "the button shows that work goes on")
            #expect(try Data(contentsOf: model.item.currentURL) == before)

            search.finish(.success([place]))
            try await wait { !isOpen(model) }
            let saved = try #require(EditBackup.source(model.item.id, model.item.currentURL)?.document)
            #expect(saved.annotations.map(\.bounds) == [place])
            #expect(try Data(contentsOf: model.item.currentURL) != before)
        }

        @Test(arguments: [false, true])
        func failedSearchKeepsTheWindow(edited: Bool) async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            let before = try Data(contentsOf: model.item.currentURL)
            if edited { model.setBackground(model.background == nil ? .ocean : nil) }
            model.addPrivateBlurs()
            state.finishEditing(model)
            search.finish(.failure(Broken()))
            try await wait { !model.isFinishing }
            #expect(isOpen(model))
            #expect(model.errorText != nil)
            #expect(try Data(contentsOf: model.item.currentURL) == before)
        }

        @Test func cancelClosesDuringTheSearch() async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            let before = try Data(contentsOf: model.item.currentURL)
            model.addPrivateBlurs()
            state.finishEditing(model)
            #expect(state.confirmCloseEditor(model))
            state.closeEditor(model)
            search.finish(.success([place]))
            try await Task.sleep(for: .milliseconds(200))
            #expect(!isOpen(model))
            #expect(try Data(contentsOf: model.item.currentURL) == before)
        }

        /// The search ends while the question about unsaved edits is on the screen: nothing is saved without an answer.
        @Test func cancelTakesDoneBack() async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            let before = try Data(contentsOf: model.item.currentURL)
            model.addPrivateBlurs()
            state.finishEditing(model)
            _ = state.confirmCloseEditor(model)
            #expect(!model.isFinishing)
            search.finish(.success([place]))
            try await wait { !model.findingPrivate }
            try await Task.sleep(for: .milliseconds(200))
            #expect(isOpen(model))
            #expect(try Data(contentsOf: model.item.currentURL) == before)
        }

        /// Quit during the search: the found places are not lost silently.
        @Test func quitWaitsForTheSearch() async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            var asked = 0
            state.askAboutEdits = { _ in asked += 1; return .cancel }
            model.addPrivateBlurs()
            #expect(state.hasUnsettledEdits)
            Task { try? await Task.sleep(for: .milliseconds(100)); search.finish(.success([place])) }
            #expect(await !state.settleEdits())
            #expect(asked == 1)
            #expect(model.annotations.count == 1)
        }

        /// Done was pressed, then Quit, and the search failed: the app stays and shows the error.
        @Test func quitStopsAfterAFailedSearch() async throws {
            let (model, search) = try openEditor()
            defer { cleanUp(model) }
            model.addPrivateBlurs()
            state.finishEditing(model)
            Task { try? await Task.sleep(for: .milliseconds(100)); search.finish(.failure(Broken())) }
            #expect(await !state.settleEdits())
            #expect(isOpen(model) && model.errorText != nil)
        }

        /// The whole way with real recognition.
        @Test func doneRightAfterHide() async throws {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(1200, 500, [.init(text: "Phone +7 777 123 45 67", x: 60, y: 200, size: 60)]), to: url)
            let item = TestPicture.item(url), model = try #require(EditorModel(item: item))
            state.history = [item]
            state.openEditors[item.id] = model
            defer { cleanUp(model) }
            model.addPrivateBlurs()
            state.finishEditing(model)
            for _ in 0..<2000 where isOpen(model) { try await Task.sleep(for: .milliseconds(10)) }
            #expect(await !OCRService.extract(url: url).text.contains("777"))
        }
    }
}
