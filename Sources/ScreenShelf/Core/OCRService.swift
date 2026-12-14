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

    static func recognize(url: URL, timeout: TimeInterval = 30) async -> [OCRLine] {
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: 2000) else { return [] }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            DispatchQueue.global(qos: .utility).async {
                let started = Date()
                let lines = perform(on: image)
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
