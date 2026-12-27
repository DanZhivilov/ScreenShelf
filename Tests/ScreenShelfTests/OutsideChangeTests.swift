import AppKit
import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Markup added in another app (Preview, for example) must survive everything ScreenShelf does to the file.
    @MainActor
    @Suite struct OutsideChangeTests {
        let id = UUID()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).png")
        /// Corners: ScreenShelf edits the first one, the other app the second one.
        let ours = CGRect(x: 20, y: 20, width: 60, height: 60)
        let theirs = CGPoint(x: 850, y: 350)

        var item: HistoryItem {
            HistoryItem(id: id, originalName: "a.png", currentURL: url, category: .other, date: Date(), isVideo: false)
        }

        init() throws {
            try draw { size in
                NSColor.white.setFill()
                NSRect(origin: .zero, size: size).fill()
                ("Card 4111 1111 1111 1111" as NSString).draw(
                    at: NSPoint(x: 120, y: 180),
                    withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black]
                )
            }
        }

        private func draw(_ body: (NSSize) -> Void) throws {
            let size = NSSize(width: 900, height: 400)
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            body(size)
            NSGraphicsContext.restoreGraphicsState()
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }

        /// Another app opens the file, adds a blue square and saves.
        private func markUpOutside(_ color: NSColor = .blue) throws {
            let image = try #require(NSImage(data: Data(contentsOf: url)))
            try draw { size in
                image.draw(in: NSRect(origin: .zero, size: size))
                color.setFill()
                NSRect(x: theirs.x - 30, y: 400 - theirs.y - 30, width: 60, height: 60).fill()
            }
        }

        private func pixel(_ point: CGPoint, of image: CGImage) throws -> [Int] {
            let color = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.deviceRGB))
            return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
        }

        private func isBlue(_ image: CGImage) throws -> Bool {
            let rgb = try pixel(theirs, of: image)
            return rgb[2] > 200 && rgb[0] < 80
        }

        private func current() throws -> CGImage { try #require(EditorRenderer.load(url)).image }

        /// An edit made in ScreenShelf.
        private func edit() throws {
            let document = EditDocument(annotations: [Annotation(shape: .rect(ours), ink: .red, width: 8)])
            let source = try #require(EditBackup.source(id, url))
            let loaded = try #require(EditorRenderer.load(source.url))
            let image = try #require(EditorRenderer.render(base: loaded.image, document: document, unit: 1))
            try EditBackup.save(image, document: document, id: id, over: url, source: source, properties: loaded.properties)
        }

        private func backup(_ suffix: String) -> URL {
            AppFolder.url.appendingPathComponent("Originals/\(id.uuidString)\(suffix)")
        }

        @Test func hidePrivateInfoKeepsOutsideMarkup() async throws {
            try edit()
            try markUpOutside()
            guard case .hidden = try await Redactor.apply(itemID: id, url: url).outcome else { Issue.record("not hidden"); return }
            #expect(try isBlue(current()))
        }

        @Test func reopenedEditorShowsOutsideMarkup() throws {
            try edit()
            try markUpOutside()
            let model = try #require(EditorModel(item: item))
            #expect(try isBlue(model.base))
        }

        // MARK: Edits from 2.14 have no fingerprint

        @Test func oldEditsNoticeOutsideMarkup() throws {
            try edit()
            try FileManager.default.removeItem(at: backup(".sha256"))
            #expect(try #require(EditBackup.source(id, url)).document != nil)
            try markUpOutside()
            let model = try #require(EditorModel(item: item))
            #expect(try isBlue(model.base))
        }

        // MARK: Nothing changes for screenshots that only ScreenShelf edits

        @Test func ownEditsStayChangeableAndRevertIsExact() throws {
            let original = try Data(contentsOf: url)
            try edit()
            #expect(try #require(EditorModel(item: item)).annotations.count == 1)
            try edit()
            #expect(!FileManager.default.fileExists(atPath: backup(".base").path))
            try EditBackup.restore(id, to: url, expecting: EditBackup.fingerprint(url))
            #expect(try Data(contentsOf: url) == original)
            #expect(!EditBackup.exists(id))
        }

        // MARK: Revert

        @Test func revertAsksBeforeDroppingOutsideMarkup() throws {
            let original = try Data(contentsOf: url)
            try edit()
            try markUpOutside()
            let marked = try Data(contentsOf: url)
            let state = AppState.shared
            defer { state.confirmRevert = { _ in false } }

            var asked = 0
            state.confirmRevert = { _ in asked += 1; return false }
            state.restoreEdit(item)
            #expect(asked == 1)
            #expect(try Data(contentsOf: url) == marked)
            #expect(EditBackup.exists(id))

            state.confirmRevert = { _ in true }
            state.restoreEdit(item)
            #expect(try Data(contentsOf: url) == original)
        }

        @Test func revertGoesToOutsideVersionFirst() throws {
            let original = try Data(contentsOf: url)
            try edit()
            try markUpOutside()
            let marked = try Data(contentsOf: url)
            try edit()

            let state = AppState.shared
            defer { state.confirmRevert = { _ in false } }
            var asked = 0
            state.confirmRevert = { _ in asked += 1; return true }
            state.restoreEdit(item)
            #expect(asked == 0)
            #expect(try Data(contentsOf: url) == marked)
            // The very first original is still there.
            state.restoreEdit(item)
            #expect(asked == 1)
            #expect(try Data(contentsOf: url) == original)
        }

        @Test func revertStopsIfTheFileChangedDuringTheQuestion() throws {
            try edit()
            let seen = EditBackup.fingerprint(url)
            try markUpOutside()
            let marked = try Data(contentsOf: url)
            #expect(throws: EditBackup.Failure.self) { try EditBackup.restore(id, to: url, expecting: seen) }
            #expect(try Data(contentsOf: url) == marked)
            #expect(EditBackup.exists(id))
        }

        // MARK: The file changes while the editor is open

        private func arrow() -> Annotation {
            Annotation(shape: .rect(CGRect(x: 300, y: 300, width: 60, height: 60)), ink: .green, width: 8)
        }

        @Test(arguments: [false, true])
        func openEditorMovesEditsToTheNewVersion(editedBefore: Bool) async throws {
            if editedBefore { try edit() }
            let model = try #require(EditorModel(item: item))
            model.annotations.append(arrow())
            model.dirty = true
            try markUpOutside()
            let marked = try Data(contentsOf: url)

            guard case .needsReview = await AppState.shared.saveEdits(model) else { Issue.record("saved without showing"); return }
            #expect(try Data(contentsOf: url) == marked)
            #expect(try isBlue(model.base))
            #expect(model.annotations.count == 1)
            #expect(model.hasUnsavedWork)

            guard case .saved = await AppState.shared.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(try isBlue(current()))
            #expect(try pixel(CGPoint(x: 300, y: 330), of: current()) != [255, 255, 255])
            if editedBefore { #expect(try pixel(CGPoint(x: 20, y: 50), of: current()) != [255, 255, 255]) }
        }

        @Test func editsThatDoNotFitAreSavedNextToTheFile() async throws {
            let model = try #require(EditorModel(item: item))
            model.annotations.append(arrow())
            model.dirty = true
            // Another app crops the file.
            let cropped = try #require(try current().cropping(to: CGRect(x: 0, y: 0, width: 500, height: 200)))
            try #require(NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:])).write(to: url)
            let outside = try Data(contentsOf: url)

            guard case let .saved(copy) = await AppState.shared.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(copy.currentURL != url)
            #expect(try Data(contentsOf: url) == outside)
            let image = try #require(EditorRenderer.load(copy.currentURL)).image
            #expect(image.width == 900)
            #expect(try pixel(CGPoint(x: 300, y: 330), of: image) != [255, 255, 255])
        }

        @Test func hidePrivateInfoUnderAnOpenEditorIsKept() async throws {
            let model = try #require(EditorModel(item: item))
            model.annotations.append(arrow())
            model.dirty = true
            guard case let .hidden(hidden) = try await Redactor.apply(itemID: id, url: url).outcome else { Issue.record("not hidden"); return }
            guard case .needsReview = await AppState.shared.saveEdits(model) else { Issue.record("saved without showing"); return }
            #expect(model.annotations.count == hidden + 1)
        }

        @Test func deletedFileIsNotWritten() async throws {
            let model = try #require(EditorModel(item: item))
            model.annotations.append(arrow())
            model.dirty = true
            try FileManager.default.removeItem(at: url)
            guard case .failed = await AppState.shared.saveEdits(model) else { Issue.record("expected a failure"); return }
            #expect(model.hasUnsavedWork)
            #expect(!FileManager.default.fileExists(atPath: url.path))
            #expect(!EditBackup.exists(id))
        }
    }
}
