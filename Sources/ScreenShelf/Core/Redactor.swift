import CoreGraphics
import Foundation
import ImageIO
import Vision

/// «Скрыть личное»: находит на скрине номера карт и телефонов, почты, суммы и токены
/// и закрывает их размытием. Всё на Маке, без сети. Результат — обычные правки редактора:
/// оригинал остаётся в резервной копии, размытия можно подвинуть или убрать потом.
enum Redactor {
    enum Failure: Error { case read, render }

    /// Скрывает личное и записывает результат поверх скрина. Возвращает, сколько областей скрыто.
    static func apply(itemID: UUID, url: URL) throws -> Int {
        // Скрин уже правили — работаем с оригиналом и дополняем прошлые правки (как редактор).
        let original = EditBackup.originalURL(itemID)
        let previous = original != nil ? EditBackup.loadDocument(itemID) : nil
        let sourceURL = (previous != nil ? original : nil) ?? url
        var document = previous ?? EditDocument()

        guard let loaded = EditorRenderer.load(sourceURL),
              let forOCR = Thumbnailer.cgImage(url: sourceURL, maxPixelSize: 3000)
        else { throw Failure.read }
        let base = loaded.image
        let size = CGSize(width: base.width, height: base.height)

        let existing: [CGRect] = document.annotations.compactMap { annotation in
            if case let .blur(rect, _, _) = annotation.shape { return rect.standardized }
            return nil
        }
        let fresh = sensitiveRects(in: forOCR, pixelSize: size).filter { rect in
            !existing.contains { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        }
        guard !fresh.isEmpty else { return 0 }

        // Та же «единица» картинки, что в редакторе, — чтобы размытие выглядело одинаково.
        let dpi = (loaded.properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let density = max(1, CGFloat(dpi) / 72)
        let unit = max(density, min(size.width, size.height) / 900)
        for rect in fresh {
            document.annotations.append(Annotation(shape: .blur(rect, .blur, 1), ink: .black, width: unit * 4))
        }

        guard let image = EditorRenderer.render(base: base, document: document, unit: unit)
        else { throw Failure.render }
        try EditBackup.saveIfNeeded(itemID, from: url)
        try EditorRenderer.write(image, over: url, sourceProperties: loaded.properties)
        EditBackup.saveDocument(document, for: itemID)
        return fresh.count
    }

    /// Области с личными данными, в пикселях картинки размера pixelSize (начало — слева сверху).
    static func sensitiveRects(in image: CGImage, pixelSize: CGSize) -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        // Цифры важнее слов: автозамена может «исправить» номер.
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.ocr.error("Redact OCR failed: \(error.localizedDescription, privacy: .public)")
            return []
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
                    // Vision: доли кадра, ось Y вверх → пиксели, ось Y вниз.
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
        return merged(rects)
    }

    /// Пересекающиеся области (сумма и номер в одной строке) — в одну.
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
