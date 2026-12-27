import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Private info counts as hidden only if it is covered completely and can't be read.
    @MainActor
    @Suite struct CoverageTests {
        enum Blur: CaseIterable {
            case middle, half, weak, weakPixels, strong, cover
            var isEnough: Bool { self == .strong || self == .cover }

            func shape(over rect: CGRect) -> Annotation.Shape {
                let wide = rect.insetBy(dx: -10, dy: -10)
                return switch self {
                case .middle: .blur(CGRect(x: rect.midX - 25, y: rect.midY - 25, width: 50, height: 50), .blur, 1)
                case .half: .blur(CGRect(x: wide.minX, y: wide.minY, width: wide.width * 0.6, height: wide.height), .cover, 1)
                case .weak: .blur(wide, .blur, 0)
                case .weakPixels: .blur(wide, .pixelate, 0)
                case .strong: .blur(wide, .blur, 1)
                case .cover: .blur(rect, .cover, 1)
                }
            }
        }

        private func picture() throws -> (url: URL, image: CGImage) {
            let url = TestPicture.newURL()
            let image = TestPicture.draw(1200, 500, [.init(text: "+7 777 123 45 67", x: 60, y: 200, size: 60)])
            try TestPicture.save(image, to: url)
            return (url, image)
        }

        private func place(in image: CGImage) async throws -> CGRect {
            let size = CGSize(width: image.width, height: image.height)
            return try #require(try await Redactor.privatePlaces(in: image, pixelSize: size).first).area
        }

        @Test(arguments: Blur.allCases)
        func onTheShelf(blur: Blur) async throws {
            let (url, image) = try picture(), id = UUID()
            defer { EditBackup.remove(id); try? FileManager.default.removeItem(at: url) }
            let shape = blur.shape(over: try await place(in: image))
            let document = EditDocument(annotations: [Annotation(shape: shape, ink: .red, width: 4)])
            let source = try #require(EditBackup.source(id, url))
            try EditBackup.save(try #require(EditorRenderer.render(base: image, document: document, unit: 1)),
                                document: document, id: id, over: url, source: source, properties: [:])
            #expect(try await Redactor.apply(itemID: id, url: url).outcome == (blur.isEnough ? .alreadyHidden : .hidden(1)))
            #expect(await !OCRService.extract(url: url).text.contains { $0.isNumber })
        }

        @Test(arguments: Blur.allCases)
        func inTheEditor(blur: Blur) async throws {
            let (url, image) = try picture()
            defer { try? FileManager.default.removeItem(at: url) }
            let model = try #require(EditorModel(item: TestPicture.item(url)))
            model.annotations = [Annotation(shape: blur.shape(over: try await place(in: image)), ink: .red, width: 4)]
            model.addPrivateBlurs()
            _ = await model.finishPrivateSearch()
            #expect(model.annotations.count == (blur.isEnough ? 1 : 2))
            #expect(model.note?.en.contains("already hidden") == blur.isEnough)
        }

        /// A blur on something else doesn't turn "nothing found" into "already hidden".
        @Test func nothingFoundIsNotAlreadyHidden() async throws {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(800, 300, [.init(text: "Hello", x: 60, y: 100)]), to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let model = try #require(EditorModel(item: TestPicture.item(url)))
            model.annotations = [Annotation(shape: .blur(CGRect(x: 400, y: 100, width: 100, height: 50), .cover, 1), ink: .red, width: 4)]
            model.addPrivateBlurs()
            _ = await model.finishPrivateSearch()
            #expect(model.note?.en.hasPrefix("No private info found") == true)
        }

        /// Text at the very edge: nothing can be drawn outside of the picture.
        @Test func edgeOfThePicture() async throws {
            let image = TestPicture.draw(700, 60, [.init(text: "+7 777 123 45 67", x: 2, y: 2, size: 50)])
            let place = try await place(in: image)
            #expect(CGRect(x: 0, y: 0, width: 700, height: 60).contains(place))
        }
    }
}
