import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ScreenShelf

extension SharedStateTests {
    /// Pictures from Finder: WebP, BMP and .tif too. Nothing is skipped without a word.
    @MainActor
    @Suite struct FormatTests {
        let state = AppState.shared
        /// macOS can't write WebP, so here are two ready files: "+7 777 123 45 67" and an animation.
        static let webp = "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"
        static let animatedWebP = "UklGRnIBAABXRUJQVlA4WAoAAAACAAAAWQAAHQAAQU5JTQYAAAAAAAAAAABBTk1GoAAAAAAAAAAAAFkAAB0AAGQAAAJWUDggiAAAALAEAJ0BKloAHgAu+ZzOZyUvLy8PAPhLSWbFQDtA9HagA/f8AYBrpfDZgAwPcAAA/vBOnx4ltMgOFOMccgcfDbmzCgmpczYa5feH0U3lq/dEY3JjUlUCR7v88TxldaI9ikTEgw7c9IoHW+/yp5rq0MyjGdYSNW7fflGFoKi6wfwWHybf0y6AAABBTk1GngAAAAMAAAUAAC8AAAMAAGQAAABWUDgghgAAAHQDAJ0BKjAABAAu+ZzOZwAAD4S0ncPQGglQD1e7CJmqACvpwAD+8H3pfP1o21W8qn9wdFAsNOE3gN9rJFTz/Yz3te3mkYl+pT5xczFzldK+ssTcvPklr9/aS+tZTTifr+BLr7fOhCQxBip1xk8X1So3ef+CbtBDkWjZUkArbR5NVei3AAAA"

        private func file(_ ext: String) throws -> URL {
            let url = TestPicture.newURL(ext)
            switch ext {
            case "webp":
                try #require(Data(base64Encoded: Self.webp)).write(to: url)
            case "png", "bmp", "tif":
                let type = try #require(UTType(filenameExtension: ext)).identifier
                let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
                CGImageDestinationAddImage(destination, TestPicture.draw(900, 300, [.init(text: "+7 777 123 45 67", x: 60, y: 100)]), nil)
                try #require(CGImageDestinationFinalize(destination))
            default:
                try Data("not a picture".utf8).write(to: url)
            }
            return url
        }

        private func type(_ url: URL) -> String? {
            CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(CGImageSourceGetType) as String?
        }

        private func waitForResult() async throws {
            for _ in 0..<6000 where state.shelf.toast.map({ $0.text.ru.hasSuffix("…") }) ?? true { try await Task.sleep(for: .milliseconds(10)) }
        }

        private func cleanUp() {
            state.history.forEach { EditBackup.remove($0.id); try? FileManager.default.removeItem(at: $0.currentURL) }
            state.history = []
            state.shelf.toast = nil
        }

        @Test(arguments: ["bmp", "tif"]) func hiddenInItsFormat(ext: String) async throws {
            defer { cleanUp() }
            let url = try file(ext), before = type(url)
            state.redactFromService([url])
            try await waitForResult()
            let item = try #require(state.history.first)
            #expect(item.currentURL.pathExtension == ext && type(item.currentURL) == before)
            #expect(state.hasEditBackup(item) && state.shelf.toast?.symbol == "eye.slash")
            let saved = try #require(EditorRenderer.load(item.currentURL)).image
            #expect(try await Redactor.privatePlaces(in: saved, pixelSize: CGSize(width: 900, height: 300)).isEmpty)
        }

        /// The hidden version becomes a PNG, and "revert" brings the WebP back.
        @Test func webP() async throws {
            defer { cleanUp() }
            let url = try file("webp"), before = try Data(contentsOf: url)
            state.redactFromService([url])
            try await waitForResult()
            let item = try #require(state.history.first)
            #expect(item.currentURL.pathExtension == "png" && type(item.currentURL) == "public.png")
            #expect(!FileManager.default.fileExists(atPath: url.path), "the open version must not stay next to it")
            #expect(state.shelf.toast?.text.en.contains("PNG") == true && state.hasEditBackup(item))
            let saved = try #require(EditorRenderer.load(item.currentURL)).image
            #expect(try await Redactor.privatePlaces(in: saved, pixelSize: CGSize(width: 900, height: 300)).isEmpty)

            state.restoreEdit(item)
            let restored = try #require(state.history.first)
            #expect(restored.currentURL.lastPathComponent == url.lastPathComponent)
            #expect(try Data(contentsOf: restored.currentURL) == before)
        }

        @Test func webPInTheEditor() async throws {
            defer { cleanUp() }
            let item = TestPicture.item(try file("webp"))
            state.history = [item]
            let model = try #require(EditorModel(item: item))
            model.annotations.append(Annotation(shape: .blur(CGRect(x: 0, y: 50, width: 900, height: 120), .cover, 1), ink: .red, width: 4))
            model.dirty = true
            guard case let .saved(saved) = await state.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(saved.currentURL.pathExtension == "png" && type(saved.currentURL) == "public.png")
            #expect(state.shelf.toast?.text.en.contains("PNG") == true)
            // The edits can still be continued.
            #expect(EditorModel(item: saved)?.annotations.count == 1)
        }

        /// A name of another file is never taken.
        @Test func pngWithThisNameExists() async throws {
            defer { cleanUp() }
            let url = try file("webp"), other = url.deletingPathExtension().appendingPathExtension("png")
            try Data("other".utf8).write(to: other)
            defer { try? FileManager.default.removeItem(at: other) }
            state.redactFromService([url])
            try await waitForResult()
            #expect(try String(contentsOf: other, encoding: .utf8) == "other")
            #expect(state.history.first.map { type($0.currentURL) } == "public.png")
        }

        /// The same rule as for GIFs.
        @Test func animatedWebPStaysAsItIs() throws {
            defer { cleanUp() }
            let url = TestPicture.newURL("webp"), data = try #require(Data(base64Encoded: Self.animatedWebP))
            try data.write(to: url)
            state.redactFromService([url])
            #expect(state.shelf.toast?.text.en.contains("not hidden") == true, "\(state.shelf.toast?.text.en ?? "")")
            #expect(try Data(contentsOf: url) == data && state.history.first.map(state.hasEditBackup) == false)
        }

        @Test func othersAreReported() async throws {
            defer { cleanUp() }
            let good = try file("png"), bad = try file("avif"), movie = try file("mov")
            defer { [bad, movie].forEach { try? FileManager.default.removeItem(at: $0) } }
            state.redactFromService([good, bad, movie])
            try await waitForResult()
            let toast = try #require(state.shelf.toast)
            #expect(toast.text.en.contains("Hidden and copied: 1") && toast.text.en.contains("not supported: 2"), "\(toast.text.en)")
            #expect(toast.text.ru.contains("не поддерживаются: 2"))
            #expect(toast.symbol == "exclamationmark.triangle" && toast.details?.en.contains(bad.lastPathComponent) == true)
        }

        @Test func onlyUnsupported() throws {
            defer { cleanUp() }
            let bad = try file("avif")
            defer { try? FileManager.default.removeItem(at: bad) }
            state.redactFromService([bad])
            #expect(state.history.isEmpty && state.shelf.toast?.text.en.contains("AVIF") == true && state.shelf.toast?.text.en.contains("not hidden") == true)
            state.addDropped([bad])
            #expect(state.history.isEmpty && state.shelf.toast?.text.en.contains("AVIF") == true)
        }

        @Test func addingSeveral() throws {
            defer { cleanUp() }
            let good = ["webp", "bmp", "tif", "gif"].compactMap { try? file($0) }, bad = try file("svg")
            defer { try? FileManager.default.removeItem(at: bad) }
            state.addDropped(good + [bad])
            #expect(state.history.count == 4)
            #expect(state.shelf.toast?.text.en == "Added 4 files to the shelf · not supported: 1")
            // The others are there already, and the last one is still not supported.
            state.addDropped(good + [bad])
            #expect(state.history.count == 4 && state.shelf.toast?.text.en.contains("SVG") == true)
        }
    }
}
