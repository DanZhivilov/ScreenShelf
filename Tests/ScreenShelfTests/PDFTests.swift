import AppKit
import PDFKit
import Testing
@testable import ScreenShelf

@MainActor
@Suite struct PDFTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// It used to stop at 50 without a word.
    @Test func everyScreenshotIsThere() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // The width of each picture tells its page.
        let urls = try (0..<120).map { index in
            let url = folder.appendingPathComponent("\(index).png")
            try TestPicture.save(TestPicture.draw(100 + index, 80, []), to: url)
            return url
        }
        let result = try PDFExporter.export(urls)
        let pdf = try #require(PDFDocument(url: result))
        #expect(pdf.pageCount == 120)
        let widths = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.bounds(for: .mediaBox).width }
        #expect(widths == urls.compactMap { NSImage(contentsOf: $0)?.size.width })
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 121, "no temporary files")
    }

    @Test func pictureIsComplete() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.png")
        try TestPicture.save(TestPicture.draw(600, 400, [], corners: true), to: url)
        let page = try #require(PDFDocument(url: PDFExporter.export([url]))?.page(at: 0)?.pageRef)
        let context = TestPicture.context(600, 400)
        context.drawPDFPage(page)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        for (point, color) in zip(TestPicture.cornerPoints(600, 400), TestPicture.cornerColors) {
            let start = Int(point.y) * context.bytesPerRow + Int(point.x) * 4
            let found = (0..<3).map { Int(pixels[start + $0]) }
            #expect(zip(found, color).allSatisfy { abs($0 - Int($1 * 255)) <= 2 }, "\(point) \(found)")
        }
    }

    @Test func damagedPictureLeavesNothing() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("a.png"), bad = folder.appendingPathComponent("b.png")
        try TestPicture.save(TestPicture.draw(100, 80, []), to: good)
        try Data("broken".utf8).write(to: bad)
        #expect(throws: PDFExporter.Failure.self) { try PDFExporter.export([good, bad]) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["a.png", "b.png"])
    }

    /// 60 full-size screenshots take gigabytes together.
    @Test func memoryDoesNotGrow() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("big.png")
        try TestPicture.save(TestPicture.draw(3000, 2000, [.init(text: "Page", x: 100, y: 100)]), to: url)
        let before = Self.footprint()
        var peak = before
        _ = try PDFExporter.export(Array(repeating: url, count: 60)) { peak = max(peak, Self.footprint()) }
        #expect(peak - before < 400 << 20, "\((peak - before) >> 20) MB")
    }

    private static func footprint() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Int(info.phys_footprint)
    }
}
