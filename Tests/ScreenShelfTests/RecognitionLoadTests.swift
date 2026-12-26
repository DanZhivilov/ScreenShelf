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
            #expect(state.shelf.toast?.text.en == "Hidden in 19 screenshots, copied. Failed: 1")
            #expect(AppProfile.pasteboard.readObjects(forClasses: [NSURL.self])?.count == 19)
        }
    }
}
