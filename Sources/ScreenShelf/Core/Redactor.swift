import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Private info on a picture: where it is and what it says.
struct PrivatePlace: Equatable, Sendable {
    var area: CGRect
    var texts: [String]
}

/// "Hide Private Info": finds card and phone numbers, emails, amounts and tokens
/// and covers them. All on the Mac, no network. The result is regular editor edits:
/// the original stays in a backup, and blurs can be moved or removed later.
enum Redactor {
    enum Failure: Error { case read, render, animated }

    enum Outcome: Equatable, Sendable {
        /// The number of areas hidden now.
        case hidden(Int)
        /// All private info was hidden before.
        case alreadyHidden
        case nothingPrivate
    }

    /// Hides private info and writes the result over the screenshot. Also returns what is hidden there:
    /// it must not stay in the name of the file.
    static func apply(itemID: UUID, url: URL) async throws -> (outcome: Outcome, texts: [String]) {
        let file = HistoryItem(originalName: "", currentURL: url, category: .other, date: Date(), isVideo: false)
        guard !file.hasManyFrames else { throw Failure.animated }
        // Already edited: work with the original and add to its previous edits (as the editor does).
        // Changed by another app since then: work with the file as it is now.
        guard let source = EditBackup.source(itemID, url) else { throw Failure.read }
        var document = source.document ?? EditDocument()

        guard let loaded = EditorRenderer.load(source.url) else { throw Failure.read }
        let base = loaded.image
        let size = CGSize(width: base.width, height: base.height)

        // The same image "unit" as in the editor, so blurs look identical.
        let dpi = (loaded.properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let density = max(1, CGFloat(dpi) / 72)
        let unit = max(density, min(size.width, size.height) / 900)

        let found = try await privatePlaces(in: base, pixelSize: size)
        let texts = found.flatMap(\.texts)
        let fresh = visible(found.map(\.area), under: document.annotations, unit: unit)
        guard !fresh.isEmpty else { return (found.isEmpty ? .nothingPrivate : .alreadyHidden, texts) }

        for rect in fresh {
            document.annotations.append(Annotation(shape: .blur(rect, .cover, 1), ink: .black, width: unit * 4))
        }

        guard let image = EditorRenderer.render(base: base, document: document, unit: unit)
        else { throw Failure.render }
        try EditBackup.save(image, document: document, id: itemID, over: url,
                            source: source, properties: loaded.properties)
        return (.hidden(fresh.count), texts)
    }

    /// The areas that the edits don't hide completely.
    static func visible(_ areas: [CGRect], under annotations: [Annotation], unit: CGFloat) -> [CGRect] {
        areas.filter { area in !annotations.contains { EditorRenderer.hides(area, under: $0, unit: unit) } }
    }

    /// Recognition loses small text on a picture larger than this.
    private static let partSize: CGFloat = 2400
    /// Parts overlap by a long number and by a line, so what is cut by the edge of one is whole in another.
    private static let overlap = CGSize(width: 800, height: 400)

    /// The parts that a large picture is read in. An ordinary one is a single part.
    static func parts(of size: CGSize) -> [CGRect] {
        func starts(_ length: CGFloat, _ overlap: CGFloat) -> [CGFloat] {
            guard length > partSize * 1.25 else { return [0] }
            let last = length - partSize
            return Array(stride(from: 0, to: last, by: partSize - overlap)) + [last]
        }
        return starts(size.height, overlap.height).flatMap { y in
            starts(size.width, overlap.width).map { x in
                CGRect(x: x, y: y, width: partSize * 1.25 < size.width ? partSize : size.width,
                       height: partSize * 1.25 < size.height ? partSize : size.height)
            }
        }
    }

    /// Private data, in pixels of an image of pixelSize (origin at the top left).
    /// Throws if any part of the picture could not be read: that must not look like "nothing private here".
    static func privatePlaces(in image: CGImage, pixelSize: CGSize,
                              read: (CGImage) async throws -> [PrivatePlace] = read) async throws -> [PrivatePlace] {
        let parts = parts(of: pixelSize)
        // Only on the whole picture: text so large that the edges cut it in every part. Small text is misread there.
        var places = parts.count < 2 ? [] : try await read(image).filter {
            $0.area.width > overlap.width * 0.8 || $0.area.height > overlap.height * 0.8
        }
        for part in parts {
            try Task.checkCancellation()
            // A part uses the pixels of the whole picture and doesn't copy them.
            guard let piece = parts.count > 1 ? image.cropping(to: part) : image else { throw Failure.read }
            places += try await read(piece).map { PrivatePlace(area: $0.area.offsetBy(dx: part.minX, dy: part.minY), texts: $0.texts) }
        }
        // Nothing can be hidden outside of the picture.
        return merged(places.map { PrivatePlace(area: $0.area.intersection(CGRect(origin: .zero, size: pixelSize)), texts: $0.texts) }
            .filter { !$0.area.isEmpty })
    }

    /// Reads one picture or part. The time limit is for each of them.
    static func read(_ image: CGImage) async throws -> [PrivatePlace] {
        let input = Unchecked(value: image)
        return try await RecognitionQueue.shared.run(timeout: 60) { try findPlaces(in: input.value) }
    }

    private static func findPlaces(in image: CGImage) throws -> [PrivatePlace] {
        let pixelSize = CGSize(width: image.width, height: image.height)
        let request = VNRecognizeTextRequest()
        RecognitionLanguages.configure(request)
        // Digits matter more than words: autocorrection could "fix" a number.
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.ocr.error("Redact OCR failed: \(Log.code(error), privacy: .public)")
            throw error
        }

        let pieces = (request.results ?? []).compactMap { observation -> TextPiece? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let line = pixels(observation.boundingBox, of: pixelSize)
            return TextPiece(text: candidate.string, box: line) { range in
                // If the exact place is unknown, the whole line is hidden: skipping it would leave the number visible.
                (try? candidate.boundingBox(for: range)?.boundingBox).map { pixels($0, of: pixelSize) } ?? line
            }
        }
        return places(in: pieces).map { place in
            let pad = max(2, place.area.height * 0.25)
            return PrivatePlace(area: place.area.insetBy(dx: -pad, dy: -pad), texts: place.texts)
        }
    }

    /// Vision: frame fractions, Y axis up → pixels, Y axis down.
    private static func pixels(_ box: CGRect, of size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
    }

    /// Private data in recognized text.
    static func places(in pieces: [TextPiece]) -> [PrivatePlace] {
        pieces.flatMap { piece in
            Patterns.privateRanges(in: piece.text).map { PrivatePlace(area: piece.place($0), texts: [String(piece.text[$0])]) }
        } + SplitNumbers.places(in: pieces)
    }

    /// Merges overlapping areas (an amount and a number on one line).
    static func merged(_ places: [PrivatePlace]) -> [PrivatePlace] {
        var result: [PrivatePlace] = []
        for var place in places {
            // The merged area may reach others.
            while let index = result.firstIndex(where: { $0.area.intersects(place.area) }) {
                let other = result.remove(at: index)
                place = PrivatePlace(area: place.area.union(other.area), texts: place.texts + other.texts)
            }
            result.append(place)
        }
        return result
    }
}
