import AppKit
import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Many recognitions at once. Vision needs a free Swift Concurrency thread, so when 8 of them waited
    /// on such threads, all of them stopped for good.
    @MainActor
    @Suite struct RecognitionLoadTests {
        /// Stuck threads never come back, and even Task.sleep needs one of them. So the limit is watched
        /// from an ordinary thread, and it stops the tests with a clear message.
        private func wait(_ seconds: Double = 15, for what: String, until done: () -> Bool) async {
            let watchdog = DispatchWorkItem { fatalError("Text recognition hangs: \(what)") }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: watchdog)
            while !done() { try? await Task.sleep(for: .milliseconds(10)) }
            watchdog.cancel()
        }

        private func picture(_ text: String) throws -> URL {
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 900, height: 300).fill()
            (text as NSString).draw(at: NSPoint(x: 60, y: 120), withAttributes: [
                .font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black,
            ])
            NSGraphicsContext.restoreGraphicsState()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("load-\(UUID().uuidString).png")
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
            return url
        }

        @Test func twoAtATimeAndFailuresDoNotStopTheRest() async throws {
            struct Broken: Error {}
            final class Load: @unchecked Sendable {
                let lock = NSLock()
                var now = 0, most = 0
                func change(_ by: Int) { lock.withLock { now += by; most = max(most, now) } }
            }
            let queue = RecognitionQueue(limit: 2), load = Load()
            var results: [Int: Bool] = [:]
            for index in 0..<20 {
                Task {
                    let value = try? await queue.run(timeout: 5) { () -> Int in
                        load.change(1)
                        defer { load.change(-1) }
                        Thread.sleep(forTimeInterval: 0.01)
                        if index % 5 == 0 { throw Broken() }
                        return index
                    }
                    results[index] = value == index
                }
            }
            await wait(for: "the queue") { results.count == 20 }
            #expect(load.most == 2)
            #expect(results.filter { !$0.value }.map(\.key).sorted() == [0, 5, 10, 15])
        }

        /// Stuck work gives its place away.
        @Test func stuckWorkDoesNotHoldTheQueue() async {
            let queue = RecognitionQueue(limit: 1), release = DispatchSemaphore(value: 0)
            defer { release.signal() }
            var stuck: Bool?, next: Int?
            Task {
                do { try await queue.run(timeout: 0.2) { release.wait() }; stuck = false } catch { stuck = error is RecognitionQueue.TimedOut }
                next = try? await queue.run(timeout: 5) { 7 }
            }
            await wait(for: "a stuck picture") { next != nil }
            #expect(stuck == true)
            #expect(next == 7)
        }

        /// Every way the app reads text, 20 at once.
        @Test func twentyAtOnce() async throws {
            let url = try picture("Card 4111 1111 1111 1111")
            defer { try? FileManager.default.removeItem(at: url) }
            let image = Unchecked(value: try #require(EditorRenderer.load(url)).image)
            var found: [Bool] = []
            for index in 0..<20 {
                Task {
                    let ok = await Task.detached { () -> Bool in
                        switch index % 4 {
                        case 0: return await OCRService.recognize(url: url).isEmpty == false
                        case 1: return await OCRService.extract(url: url).text.contains("4111")
                        case 2: return await OCRService.recognizeHeader(image.value).isEmpty == false
                        default:
                            let size = CGSize(width: 900, height: 300)
                            return (try? await Redactor.sensitiveRects(in: image.value, pixelSize: size))?.isEmpty == false
                        }
                    }.value
                    found.append(ok)
                }
            }
            await wait(for: "20 at once") { found.count == 20 }
            #expect(found.count { $0 } == 20)
        }

        // MARK: Hide Private Info on the shelf

        /// The pictures on an empty shelf, all selected. Everything is cleaned up after the test.
        private func onShelf(_ urls: [URL], _ test: ([HistoryItem]) async throws -> Void) async throws {
            let state = AppState.shared
            state.history = []
            state.addDropped(urls)
            state.selectAll()
            state.shelf.toast = nil
            defer {
                urls.forEach { try? FileManager.default.removeItem(at: $0) }
                state.history.forEach { EditBackup.remove($0.id) }
                state.history = []
                state.shelf.selection = []
                state.shelf.toast = nil
            }
            try #require(state.selectedItems.count == urls.count)
            try await test(state.selectedItems)
        }

        private func waitForResult() async {
            await wait(for: "Hide Private Info on the shelf") {
                AppState.shared.shelf.toast.map { !$0.text.ru.hasSuffix("…") } ?? false
            }
        }

        /// Reads the picture again, as anyone who gets it could.
        private func expectClean(_ urls: [URL]) async throws {
            for url in urls {
                let image = try #require(EditorRenderer.load(url)).image
                #expect(try await Redactor.sensitiveRects(in: image, pixelSize: CGSize(width: 900, height: 300)).isEmpty)
                #expect(await !OCRService.extract(url: url).text.contains("4111"))
            }
        }

        /// The reported case: 12 copies are selected, but the command changed only the card it was chosen on.
        @Test(arguments: [true, false])
        func theWholeSelectionIsHidden(copies: Bool) async throws {
            let first = try picture("Card 4111 1111 1111 1111")
            let urls = try [first] + (2...15).map { number in
                guard copies else { return try picture("Order \(number) card 4111 1111 1111 1111") }
                let copy = first.deletingLastPathComponent().appendingPathComponent("load-\(UUID().uuidString) copy \(number).png")
                try FileManager.default.copyItem(at: first, to: copy)
                return copy
            }
            let before = try urls.map { try Data(contentsOf: $0) }
            try await onShelf(urls) { items in
                AppState.shared.redactPrivate(items[3])
                // The selection may change right after that.
                AppState.shared.shelf.selection = []
                await waitForResult()
                try await expectClean(urls)
                for (url, data) in zip(urls, before) {
                    let item = try #require(items.first { $0.currentURL.lastPathComponent == url.lastPathComponent })
                    try EditBackup.restore(item.id, to: url, expecting: EditBackup.fingerprint(url))
                    #expect(try Data(contentsOf: url) == data)
                }
            }
        }

        /// Hide, delete, Undo: within a day the screenshot is back together with its original.
        /// After a day the original is erased, so Undo (⌘Z in History) doesn't work either.
        @Test(arguments: [(0, true), (2, true), (23.9, true), (24, false), (25, false)], [true, false])
        func undoLivesAsLongAsTheOriginal(_ time: (hours: Double, canUndo: Bool), hourlyCheck: Bool) async throws {
            let url = try picture("Card 4111 1111 1111 1111"), before = try Data(contentsOf: url)
            let trash = FileManager.default.temporaryDirectory.appendingPathComponent("load-\(UUID().uuidString)/.Trash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            let state = AppState.shared, realTrash = state.moveToTrash
            state.moveToTrash = { file in
                let place = trash.appendingPathComponent(file.lastPathComponent)
                try FileManager.default.moveItem(at: file, to: place)
                return place
            }
            defer {
                state.moveToTrash = realTrash
                state.clock = { Date() }
                try? FileManager.default.removeItem(at: trash.deletingLastPathComponent())
            }
            try await onShelf([url]) { items in
                state.redactPrivate(items)
                await waitForResult()
                state.trash(items)
                #expect(state.history.isEmpty && !FileManager.default.fileExists(atPath: url.path))
                let later = Date().addingTimeInterval(time.hours * 3600)
                state.clock = { later }
                // It may come before Undo or not yet.
                if hourlyCheck { state.checkOriginals() }
                state.undoTrash()
                guard time.canUndo else {
                    #expect(state.history.isEmpty)
                    #expect(FileManager.default.fileExists(atPath: trash.appendingPathComponent(url.lastPathComponent).path))
                    state.checkOriginals()
                    #expect(!EditBackup.exists(items[0].id))
                    return
                }
                let back = try #require(state.history.first)
                try await expectClean([back.currentURL])
                try #require(state.hasEditBackup(back))
                try EditBackup.restore(back.id, to: back.currentURL, expecting: EditBackup.fingerprint(back.currentURL))
                #expect(try Data(contentsOf: back.currentURL) == before)
            }
        }

        /// One message that says what happened to every file.
        @Test func theResultIsHonest() async throws {
            let hidden = try picture("Order 1 card 4111 1111 1111 1111"), clean = try picture("Nothing special here")
            let broken = FileManager.default.temporaryDirectory.appendingPathComponent("load-\(UUID().uuidString).png")
            try Data("not a picture".utf8).write(to: broken)
            try await onShelf([hidden, clean, broken]) { items in
                let state = AppState.shared
                state.redactPrivate(items[0])
                await waitForResult()
                #expect(state.shelf.toast?.text.en == "Hidden and copied: 1 · nothing private: 1 · failed: 1")
                #expect(state.shelf.toast?.details?.en.contains("Nothing private: " + clean.deletingPathExtension().lastPathComponent) == true)
                #expect(state.shelf.toast?.details?.en.contains("Failed: " + broken.deletingPathExtension().lastPathComponent) == true)
            }
        }

        /// A card outside the selection is on its own.
        @Test func onlyTheCardOutsideTheSelection() async throws {
            try await onShelf(try (1...3).map { try picture("Order \($0)") }) { items in
                let state = AppState.shared
                state.shelf.selection = [items[0].id, items[1].id]
                #expect(state.redactTargets(for: items[2]).map(\.id) == [items[2].id])
                #expect(Set(state.redactTargets(for: items[0]).map(\.id)) == state.shelf.selection)
            }
        }

        /// Impatient clicks: the same pictures again while the first run is still going, and once more after it.
        @Test func hidingAgainKeepsTheOriginal() async throws {
            let urls = try (1...4).map { try picture("Order \($0) card 4111 1111 1111 1111") }
            let before = try urls.map { try Data(contentsOf: $0) }
            try await onShelf(urls) { items in
                let state = AppState.shared
                for _ in 0..<4 { state.redactPrivate(items) }
                await waitForResult()
                #expect(state.shelf.toast?.text.en == "Hidden and copied: 4")
                let hidden = try urls.map { try Data(contentsOf: $0) }
                state.shelf.toast = nil
                state.redactPrivate(items)
                await waitForResult()
                // Hidden once: the second run finds nothing new and doesn't say that nothing private was there.
                #expect(state.shelf.toast?.text.en == "Already hidden: 4")
                #expect(try urls.map { try Data(contentsOf: $0) } == hidden)
                try await expectClean(urls)
                for (url, data) in zip(urls, before) {
                    let item = try #require(items.first { $0.currentURL.lastPathComponent == url.lastPathComponent })
                    try EditBackup.restore(item.id, to: url, expecting: EditBackup.fingerprint(url))
                    #expect(try Data(contentsOf: url) == data)
                }
            }
        }

        /// Services → Hide Private Info for many files, one of them damaged.
        @Test func hidePrivateInfoInManyFiles() async throws {
            let state = AppState.shared
            state.history = []
            var urls = try (1...19).map { try picture("Card \($0) 4111 1111 1111 1111") }
            let broken = FileManager.default.temporaryDirectory.appendingPathComponent("load-\(UUID().uuidString).png")
            try Data("not a picture".utf8).write(to: broken)
            urls.insert(broken, at: 5)
            defer {
                urls.forEach { try? FileManager.default.removeItem(at: $0) }
                state.history.forEach { EditBackup.remove($0.id) }
                state.history = []
            }
            let before = try urls.map { try Data(contentsOf: $0) }

            // The interface must stay alive all this time.
            var longestPause: TimeInterval = 0, last = Date()
            state.redactFromService(urls)
            await wait(for: "Hide Private Info in 20 files") {
                longestPause = max(longestPause, Date().timeIntervalSince(last))
                last = Date()
                return state.shelf.toast.map { !$0.text.ru.hasSuffix("…") } ?? false
                    && state.history.count { state.hasEditBackup($0) } >= 19
            }
            #expect(longestPause < 0.5)
            for (index, url) in urls.enumerated() {
                #expect((try Data(contentsOf: url) == before[index]) == (url == broken))
            }
            #expect(state.shelf.toast?.text.en == "Hidden and copied: 19 · failed: 1")
            #expect(AppProfile.pasteboard.readObjects(forClasses: [NSURL.self])?.count == 19)
        }
    }
}
