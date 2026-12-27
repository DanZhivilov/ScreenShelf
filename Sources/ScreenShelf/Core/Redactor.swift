import CoreGraphics
import Foundation
import ImageIO
import Vision

/// "Hide Private Info": finds card and phone numbers, emails, amounts and tokens
/// and covers them. All on the Mac, no network. The result is regular editor edits:
/// the original stays in a backup, and blurs can be moved or removed later.
enum Redactor {
    enum Failure: Error { case read, render }

    enum Outcome: Equatable, Sendable {
        /// The number of areas hidden now.
        case hidden(Int)
        /// All private info was hidden before.
        case alreadyHidden
        case nothingPrivate
    }

    /// Hides private info and writes the result over the screenshot.
    static func apply(itemID: UUID, url: URL) async throws -> Outcome {
        // Already edited: work with the original and add to its previous edits (as the editor does).
        // Changed by another app since then: work with the file as it is now.
        guard let source = EditBackup.source(itemID, url) else { throw Failure.read }
        var document = source.document ?? EditDocument()

        guard let loaded = EditorRenderer.load(source.url),
              let forOCR = Thumbnailer.cgImage(url: source.url, maxPixelSize: 3000)
        else { throw Failure.read }
        let base = loaded.image
        let size = CGSize(width: base.width, height: base.height)

        // The same image "unit" as in the editor, so blurs look identical.
        let dpi = (loaded.properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let density = max(1, CGFloat(dpi) / 72)
        let unit = max(density, min(size.width, size.height) / 900)

        let found = try await sensitiveRects(in: forOCR, pixelSize: size)
        let fresh = visible(found, under: document.annotations, unit: unit)
        guard !fresh.isEmpty else { return found.isEmpty ? .nothingPrivate : .alreadyHidden }

        for rect in fresh {
            document.annotations.append(Annotation(shape: .blur(rect, .cover, 1), ink: .black, width: unit * 4))
        }

        guard let image = EditorRenderer.render(base: base, document: document, unit: unit)
        else { throw Failure.render }
        try EditBackup.save(image, document: document, id: itemID, over: url,
                            source: source, properties: loaded.properties)
        return .hidden(fresh.count)
    }

    /// The areas that the edits don't hide completely.
    static func visible(_ areas: [CGRect], under annotations: [Annotation], unit: CGFloat) -> [CGRect] {
        areas.filter { area in !annotations.contains { EditorRenderer.hides(area, under: $0, unit: unit) } }
    }

    /// Areas with private data, in pixels of an image of pixelSize (origin at the top left).
    /// Throws if the text could not be read: that must not look like "nothing private here".
    static func sensitiveRects(in image: CGImage, pixelSize: CGSize) async throws -> [CGRect] {
        let input = Unchecked(value: image)
        return try await RecognitionQueue.shared.run(timeout: 60) {
            try findRects(in: input.value, pixelSize: pixelSize)
        }
    }

    private static func findRects(in image: CGImage, pixelSize: CGSize) throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        RecognitionLanguages.configure(request)
        // Digits matter more than words: autocorrection could "fix" a number.
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.ocr.error("Redact OCR failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }

        var rects: [CGRect] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            let whole = NSRange(text.startIndex..., in: text)
            for regex in Patterns.sensitive {
                for match in regex.matches(in: text, range: whole) {
                    guard let range = Range(match.range, in: text),
                          let box = try? candidate.boundingBox(for: range)?.boundingBox
                    else { continue }
                    // Vision: frame fractions, Y axis up → pixels, Y axis down.
                    let rect = CGRect(
                        x: box.minX * pixelSize.width,
                        y: (1 - box.maxY) * pixelSize.height,
                        width: box.width * pixelSize.width,
                        height: box.height * pixelSize.height
                    )
                    let pad = max(2, rect.height * 0.25)
                    rects.append(rect.insetBy(dx: -pad, dy: -pad))
                }
            }
        }
        // Nothing can be hidden outside of the picture.
        return merged(rects.map { $0.intersection(CGRect(origin: .zero, size: pixelSize)) }.filter { !$0.isEmpty })
    }

    /// Merges overlapping areas (an amount and a number on one line).
    static func merged(_ rects: [CGRect]) -> [CGRect] {
        var result: [CGRect] = []
        for rect in rects {
            if let index = result.firstIndex(where: { $0.intersects(rect) }) {
                result[index] = result[index].union(rect)
            } else {
                result.append(rect)
            }
        }
        return result
    }
}
