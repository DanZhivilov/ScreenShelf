import AppKit
import PDFKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Photos from a phone: the pixels lie on their side, and EXIF says how to turn them.
    @MainActor
    @Suite struct OrientationTests {
        let phone = "+7 777 123 45 67"

        private func photo(_ orientation: Int, _ ext: String = "jpg") throws -> URL {
            let upright = TestPicture.draw(900, 1200, [
                .init(text: "Delivery", x: 120, y: 200), .init(text: phone, x: 120, y: 500, size: 50),
            ], corners: true)
            let url = TestPicture.newURL(ext)
            try TestPicture.save(TestPicture.stored(upright, orientation: orientation), to: url, orientation: orientation)
            #expect(TestPicture.corners(of: try TestPicture.shown(url)) == TestPicture.cornerColors, "the test photo itself")
            return url
        }

        private func expectUpright(_ url: URL) throws {
            let image = try TestPicture.shown(url)
            #expect(image.width == 900 && image.height == 1200)
            #expect(TestPicture.corners(of: image) == TestPicture.cornerColors)
        }

        @Test(arguments: 1...8, ["jpg", "heic"])
        func hidePrivateInfo(orientation: Int, ext: String) async throws {
            let url = try photo(orientation, ext), id = UUID()
            defer { EditBackup.remove(id); try? FileManager.default.removeItem(at: url) }
            #expect(try await Redactor.apply(itemID: id, url: url).outcome == .hidden(1))
            try expectUpright(url)
            let text = await OCRService.extract(url: url).text
            #expect(text.contains("Delivery") && !text.contains("777") && !text.contains("45"), "\(text)")
            // Once more: nothing turns a second time.
            #expect(try await Redactor.apply(itemID: id, url: url).outcome == .alreadyHidden)
            try expectUpright(url)
            // The original comes back as it was, together with its orientation.
            try EditBackup.restore(id, to: url, expecting: EditBackup.fingerprint(url))
            try expectUpright(url)
        }

        @Test(arguments: 1...8)
        func editorAndExport(orientation: Int) async throws {
            let state = AppState.shared
            let url = try photo(orientation), item = TestPicture.item(url)
            state.history = [item]
            defer { state.history = []; EditBackup.remove(item.id); try? FileManager.default.removeItem(at: url) }
            // Twice: the second time the editor continues the first edit.
            for step in 0..<2 {
                let model = try #require(EditorModel(item: item))
                #expect(model.pixelSize == CGSize(width: 900, height: 1200))
                #expect(model.annotations.count == step)
                let mark = CGRect(x: 300 + CGFloat(step) * 200, y: 800, width: 100, height: 100)
                model.annotations.append(Annotation(shape: .blur(mark, .cover, 1), ink: .red, width: 4))
                model.dirty = true
                guard case .saved = await state.saveEdits(model) else { Issue.record("not saved"); return }
                try expectUpright(url)
                let pixel = NSBitmapImageRep(cgImage: try TestPicture.shown(url)).colorAt(x: Int(mark.midX), y: Int(mark.midY))
                #expect((pixel?.brightnessComponent ?? 1) < 0.9, "the edit is where it was drawn")
            }
        }

        @Test(arguments: 1...8)
        func pdfAndClipboard(orientation: Int) throws {
            let url = try photo(orientation)
            defer { try? FileManager.default.removeItem(at: url) }
            let pdf = try PDFExporter.export([url])
            defer { try? FileManager.default.removeItem(at: pdf) }
            let page = try #require(PDFDocument(url: pdf)?.page(at: 0))
            let size = page.bounds(for: .mediaBox).size
            #expect(size.width < size.height)
            let context = TestPicture.context(900, 1200)
            context.scaleBy(x: 900 / size.width, y: 1200 / size.height)
            page.draw(with: .mediaBox, to: context)
            #expect(TestPicture.corners(of: context.makeImage()!) == TestPicture.cornerColors)

            AppState.shared.copy(TestPicture.item(url))
            let copied = try #require(NSImage(pasteboard: AppProfile.pasteboard)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            #expect(TestPicture.corners(of: copied) == TestPicture.cornerColors)
        }

        @Test func stitchedPhotosAreUpright() throws {
            let urls = try [6, 1].map { try photo($0) }
            defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
            let made = try Stitcher.stitch(urls)
            defer { try? FileManager.default.removeItem(at: made) }
            let image = try TestPicture.shown(made)
            #expect(image.width == 900 && image.height == 2400)
            let first = try #require(image.cropping(to: CGRect(x: 0, y: 0, width: 900, height: 1200)))
            #expect(TestPicture.corners(of: first) == TestPicture.cornerColors)
        }

        /// Edits from earlier versions were made on the picture as it lies in the file.
        @Test(arguments: 1...8)
        func oldEditsStayInPlace(orientation: Int) throws {
            let url = try photo(orientation), id = UUID()
            defer { EditBackup.remove(id); try? FileManager.default.removeItem(at: url) }
            // Over the red corner, in the coordinates of the file.
            let turned = orientation > 4
            let width: CGFloat = turned ? 1200 : 900, height: CGFloat = turned ? 900 : 1200
            let right = [2, 3, 7, 8].contains(orientation), bottom = [3, 4, 6, 7].contains(orientation)
            // Where the top left corner of the photo lies.
            let corner = switch orientation {
            case 2: CGPoint(x: width - 60, y: 0)
            case 3: CGPoint(x: width - 60, y: height - 60)
            case 4: CGPoint(x: 0, y: height - 60)
            case 6: CGPoint(x: 0, y: height - 60)
            case 7: CGPoint(x: width - 60, y: height - 60)
            case 8: CGPoint(x: width - 60, y: 0)
            default: CGPoint.zero
            }
            #expect((corner.x > 0) == right && (corner.y > 0) == bottom)
            let old = EditDocument(annotations: [
                Annotation(shape: .blur(CGRect(origin: corner, size: CGSize(width: 60, height: 60)), .cover, 1), ink: .red, width: 4),
            ])
            try FileManager.default.createDirectory(at: EditBackup.directory, withIntermediateDirectories: true)
            let base = EditBackup.directory.appendingPathComponent(id.uuidString)
            try FileManager.default.copyItem(at: url, to: base)
            try JSONEncoder().encode(old).write(to: base.appendingPathExtension("json"))
            try Data(EditBackup.fingerprint(url)!.utf8).write(to: base.appendingPathExtension("sha256"))

            let document = try #require(EditBackup.source(id, url)?.document)
            guard case let .blur(rect, _, _) = document.annotations[0].shape else { Issue.record("not a blur"); return }
            #expect(rect == CGRect(x: 0, y: 0, width: 60, height: 60))
        }
    }
}
