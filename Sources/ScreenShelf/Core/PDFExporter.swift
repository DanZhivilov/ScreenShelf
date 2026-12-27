import AppKit
import Foundation

/// Combines screenshots into one PDF: one page per screenshot, original size, however many there are.
/// Each page is written to the file before the next image is read, so they are never in memory together.
enum PDFExporter {
    enum Failure: Error { case read, write }

    /// pageDone is for tests.
    static func export(_ urls: [URL], pageDone: () -> Void = {}) throws -> URL {
        guard let first = urls.first else { throw Failure.read }
        let folder = first.deletingLastPathComponent()
        // Nobody sees half a document.
        let temp = folder.appendingPathComponent(".screenshelf-pdf-\(UUID().uuidString).pdf")
        do {
            guard let context = CGContext(temp as CFURL, mediaBox: nil, nil) else { throw Failure.write }
            defer { context.closePDF() }
            for url in urls {
                try autoreleasepool { try addPage(url, to: context) }
                pageDone()
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        do {
            // A full disk is noticed only here: the document has no end then.
            guard CGPDFDocument(temp as CFURL)?.numberOfPages == urls.count else { throw Failure.write }
            let base = first.deletingPathExtension().lastPathComponent + "-pdf"
            let destination = FileOrganizer.uniqueURL(in: folder, base: base, ext: "pdf")
            try FileManager.default.moveItem(at: temp, to: destination)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw Failure.write
        }
    }

    private static func addPage(_ url: URL, to context: CGContext) throws {
        // The size in points, as Preview shows it. The picture itself is drawn as is: NSImage changes the colors a bit.
        guard let size = NSImage(contentsOf: url)?.size, size.width > 0, size.height > 0,
              let image = EditorRenderer.load(url)?.image else { throw Failure.read }
        var box = CGRect(origin: .zero, size: size)
        context.beginPage(mediaBox: &box)
        context.draw(image, in: box)
        context.endPage()
    }
}
