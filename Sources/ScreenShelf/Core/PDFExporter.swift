import AppKit
import Foundation
import PDFKit

/// Собирает скрины в один PDF: по странице на скрин, в исходном размере.
/// Кадры читаются по одному, чтобы не держать все картинки в памяти сразу.
enum PDFExporter {
    enum Failure: Error { case read, write }

    static let maxCount = 50

    static func export(_ urls: [URL]) throws -> URL {
        let urls = Array(urls.prefix(maxCount))
        guard let first = urls.first else { throw Failure.read }
        let document = PDFDocument()
        for url in urls {
            let page: PDFPage? = autoreleasepool {
                guard let image = NSImage(contentsOf: url) else { return nil }
                return PDFPage(image: image)
            }
            guard let page else { throw Failure.read }
            document.insert(page, at: document.pageCount)
        }
        let base = first.deletingPathExtension().lastPathComponent + "-pdf"
        let destination = FileOrganizer.uniqueURL(
            in: first.deletingLastPathComponent(), base: base, ext: "pdf"
        )
        guard document.write(to: destination) else { throw Failure.write }
        return destination
    }
}
