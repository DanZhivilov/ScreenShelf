import CoreGraphics
import Foundation
import Testing
@testable import ScreenShelf

/// Whole pages and long chats. Recognition reads them badly in one piece.
extension SharedStateTests {
    @MainActor
    @Suite struct LongPictureTests {
        private func page(_ width: Int, _ height: Int, step: Int, size: CGFloat = 28) -> (image: CGImage, count: Int) {
            let rows = Array(stride(from: 100, to: height - 100, by: step))
            return (TestPicture.draw(width, height, rows.map {
                .init(text: "Client phone +7 777 123 45 67 thanks", x: 80, y: CGFloat($0), size: size)
            }), rows.count)
        }

        @Test(arguments: [(1600, 6000), (1600, 16000)])
        func everyNumberOnALongPage(width: Int, height: Int) async throws {
            let (image, count) = page(width, height, step: 500)
            let url = TestPicture.newURL(), id = UUID()
            try TestPicture.save(image, to: url)
            defer { EditBackup.remove(id); try? FileManager.default.removeItem(at: url) }
            // The editor and the shelf.
            #expect(try await Redactor.privatePlaces(in: image, pixelSize: CGSize(width: width, height: height)).count == count)
            #expect(try await Redactor.apply(itemID: id, url: url).outcome == .hidden(count))
            // The saved file is really covered, from top to bottom.
            let saved = try #require(EditorRenderer.load(url)).image
            #expect(try await Redactor.privatePlaces(in: saved, pixelSize: CGSize(width: width, height: height)).isEmpty)
        }

        /// Lines are so close that some of them are cut by any edge between the parts.
        @Test func linesOnTheEdgesOfParts() async throws {
            let height = 9000
            for part in Redactor.parts(of: CGSize(width: 1600, height: height)).dropLast() {
                for shift in [-30, -14, 0, 10] as [CGFloat] {
                    let image = TestPicture.draw(1600, height, [.init(text: "Phone +7 777 123 45 67", x: 80, y: part.maxY + shift, size: 28)])
                    let places = try await Redactor.privatePlaces(in: image, pixelSize: CGSize(width: 1600, height: height))
                    #expect(places.count == 1, "edge \(part.maxY), shift \(shift)")
                }
            }
        }

        @Test(arguments: [(1600, 16000), (900, 300), (5120, 2880), (20000, 1500), (3000, 4001), (1, 50000), (12000, 12000)])
        func partsCoverEverything(width: Int, height: Int) {
            let parts = Redactor.parts(of: CGSize(width: width, height: height)), whole = CGRect(x: 0, y: 0, width: width, height: height)
            #expect(parts.reduce(CGRect.null) { $0.union($1) } == whole)
            for part in parts {
                #expect(whole.contains(part))
                // Every inner edge lies well inside of another part.
                for edge in [CGPoint(x: part.midX, y: part.maxY), CGPoint(x: part.maxX, y: part.midY)] where edge.y < whole.maxY && edge.x < whole.maxX {
                    #expect(parts.contains { $0.insetBy(dx: edge.x == part.maxX ? 150 : 0, dy: edge.y == part.maxY ? 150 : 0).contains(edge) })
                }
            }
        }

        /// One part could not be read: this is a failure, and not "nothing private" or "hidden".
        @Test func aFailedPartIsAFailure() async throws {
            struct Broken: Error {}
            let (image, _) = page(1600, 9000, step: 500)
            let size = CGSize(width: 1600, height: 9000)
            #expect(Redactor.parts(of: size).count > 2)
            for bad in Redactor.parts(of: size).indices {
                var index = 0
                await #expect(throws: Broken.self) {
                    try await Redactor.privatePlaces(in: image, pixelSize: size) { part in
                        defer { index += 1 }
                        if index == bad { throw Broken() }
                        return try await Redactor.read(part)
                    }
                }
            }
        }

        /// A number wider than the overlap of the parts, across an edge between them.
        @Test func hugeText() async throws {
            let image = TestPicture.draw(4000, 3200, [.init(text: "8 777 123 45 67", x: 700, y: 2000, size: 360)])
            let places = try await Redactor.privatePlaces(in: image, pixelSize: CGSize(width: 4000, height: 3200))
            #expect(places.count == 1 && (places.first?.area.minX ?? 9999) < 740 && (places.first?.area.maxX ?? 0) > 3000, "\(places)")
        }

        /// An ordinary large screenshot with small text.
        @Test func largeScreen() async throws {
            let (image, count) = page(5120, 2880, step: 180, size: 22)
            #expect(try await Redactor.privatePlaces(in: image, pixelSize: CGSize(width: 5120, height: 2880)).count == count)
        }
    }
}
