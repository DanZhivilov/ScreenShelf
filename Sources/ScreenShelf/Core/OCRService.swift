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
    /// Warm-up for the very first launch: macOS prepares the recognition models once per user,
    /// which can take longer than the timeout below. Done during the welcome window,
    /// so the first screenshot already gets a real name.
    static func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async {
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

    /// Recognizes text once, with low priority and a timeout.
    static func recognize(url: URL, timeout: TimeInterval = 45) async -> [OCRLine] {
        // 1600 px is enough for a file name and takes a third less work.
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: 1600) else { return [] }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            // .background uses the efficiency cores: no heat, no fans.
            DispatchQueue.global(qos: .background).async {
                let started = Date()
                // Temporary recognition objects are released right after the screenshot.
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
        // Small text doesn't affect the name, so skip it for speed.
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

/// All text from the screenshot and the links found (in text and QR codes).
struct ScreenText: Sendable {
    var text: String
    var links: [URL]
}

extension OCRService {
    /// Full recognition on user request ("Copy Text", "Open Link or QR Code"):
    /// includes small text and QR codes. All on the Mac, no network.
    static func extract(url: URL) async -> ScreenText {
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: 3000) else {
            return ScreenText(text: "", links: [])
        }
        let input = Unchecked(value: image)
        return await Task.detached(priority: .userInitiated) { () -> ScreenText in
            autoreleasepool { () -> ScreenText in
                let textRequest = VNRecognizeTextRequest()
                textRequest.recognitionLevel = .accurate
                textRequest.recognitionLanguages = ["ru-RU", "en-US"]
                textRequest.usesLanguageCorrection = true
                let barcodeRequest = VNDetectBarcodesRequest()
                let handler = VNImageRequestHandler(cgImage: input.value, options: [:])
                do {
                    try handler.perform([textRequest, barcodeRequest])
                } catch {
                    Log.ocr.error("Extract failed: \(error.localizedDescription, privacy: .public)")
                    return ScreenText(text: "", links: [])
                }
                let lines = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                let text = lines.joined(separator: "\n")

                var links: [URL] = []
                func add(_ url: URL?) {
                    guard let url, let scheme = url.scheme?.lowercased(),
                          scheme == "http" || scheme == "https",
                          !links.contains(url) else { return }
                    links.append(url)
                }
                // QR codes first: that is surely the link someone wanted to show.
                for barcode in barcodeRequest.results ?? [] {
                    if let payload = barcode.payloadStringValue {
                        add(URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)))
                    }
                }
                if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
                    let range = NSRange(text.startIndex..., in: text)
                    for match in detector.matches(in: text, options: [], range: range) {
                        add(match.url)
                    }
                }
                return ScreenText(text: text, links: links)
            }
        }.value
    }
}
