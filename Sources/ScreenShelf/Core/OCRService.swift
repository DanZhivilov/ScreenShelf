import CoreGraphics
import Foundation
import Vision

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func callAsFunction(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}

enum OCRService {
    /// Распознаёт текст один раз, с низким приоритетом и таймаутом.
    /// Прогрев: macOS загружает модели распознавания при первом запросе.
    /// Делаем это при запуске, чтобы первый скрин не ждал.
    static func warmUp() {
        DispatchQueue.global(qos: .background).async {
            let width = 320, height = 80
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            guard let image = context.makeImage() else { return }
            let started = Date()
            _ = perform(on: image)
            DebugLog.write("ocr warm-up: \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        }
    }

    static func recognize(url: URL, timeout: TimeInterval = 45) async -> [OCRLine] {
        // 1600 px хватает для имени файла, а работы меньше в полтора раза.
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: 1600) else { return [] }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            // .background — энергоэффективные ядра M-чипа: без нагрева и вентиляторов.
            DispatchQueue.global(qos: .background).async {
                let started = Date()
                // Временные объекты распознавания освобождаются сразу после скрина.
                let lines = autoreleasepool { perform(on: image) }
                DebugLog.write("ocr took \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                once { continuation.resume(returning: lines) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                once {
                    Log.ocr.warning("OCR timeout")
                    continuation.resume(returning: [])
                }
            }
        }
    }

    private static func perform(on image: CGImage) -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.usesLanguageCorrection = true
        // Мелкий текст на имя не влияет — пропускаем его, это быстрее.
        request.minimumTextHeight = 0.008
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.ocr.error("OCR failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
        let observations = request.results ?? []
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return OCRLine(text: candidate.string, height: Double(observation.boundingBox.height))
        }
    }
}
