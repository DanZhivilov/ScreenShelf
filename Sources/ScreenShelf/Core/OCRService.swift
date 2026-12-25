import CoreGraphics
import CoreText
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
    /// macOS prepares the recognition model once for every new build of the app, which takes up to
    /// half a minute. Done right after an install or update, so the first screenshot doesn't wait.
    static func warmUpIfNeeded() {
        let info = Bundle.main.infoDictionary
        let build = "\(info?["CFBundleVersion"] ?? "") \(info?["ScreenShelfBuilt"] ?? "")"
        let key = "recognitionReadyBuild"
        guard UserDefaults.standard.string(forKey: key) != build else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            // The model loads only when there is something to read, so a blank image isn't enough.
            guard let image = sampleImage() else { return }
            let started = Date()
            let lines = perform(on: image)
            DebugLog.write("ocr warm-up: \(String(format: "%.1f", Date().timeIntervalSince(started)))s, lines: \(lines.count)")
            if !lines.isEmpty { UserDefaults.standard.set(build, forKey: key) }
        }
    }

    private static func sampleImage() -> CGImage? {
        guard let context = CGContext(
            data: nil, width: 640, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 120))
        let font = CTFontCreateWithName("Helvetica" as CFString, 40, nil)
        let text = NSAttributedString(string: "Привет Hello 2026", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ])
        context.textPosition = CGPoint(x: 20, y: 45)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()
    }

    /// Recognizes text for a name. If the user's languages give nothing, tries any language,
    /// but not for long: a name is needed now, and the model will be ready next time.
    static func recognize(url: URL, timeout: TimeInterval = 45) async -> [OCRLine] {
        // 1600 px is enough for a file name and takes a third less work.
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: 1600) else { return [] }
        let lines = await recognize(image, anyLanguage: false, timeout: timeout)
        guard let lines, lines.isEmpty else { return lines ?? [] }
        return await recognize(image, anyLanguage: true, timeout: 4) ?? []
    }

    /// The top of a window at full size: titles are small, and one wrong letter would give another name.
    static func recognizeHeader(_ image: CGImage) async -> [OCRLine] {
        await recognize(image, anyLanguage: false, timeout: 10) ?? []
    }

    /// nil means it took too long.
    private static func recognize(_ image: CGImage, anyLanguage: Bool, timeout: TimeInterval) async -> [OCRLine]? {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            // .utility stays economical, while .background can stall for a minute on a busy Mac.
            DispatchQueue.global(qos: .utility).async {
                let started = Date()
                // Temporary recognition objects are released right after the screenshot.
                let lines = autoreleasepool { perform(on: image, anyLanguage: anyLanguage) }
                DebugLog.write("ocr took \(String(format: "%.1f", Date().timeIntervalSince(started)))s, any language: \(anyLanguage)")
                once { continuation.resume(returning: lines) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                once {
                    Log.ocr.warning("OCR timeout")
                    DebugLog.write("ocr timeout, any language: \(anyLanguage)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func perform(on image: CGImage, anyLanguage: Bool = false) -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        RecognitionLanguages.configure(request, anyLanguage: anyLanguage)
        request.usesLanguageCorrection = true
        // Small text doesn't affect the name, so skip it for speed.
        request.minimumTextHeight = image.height < 700 ? 0 : 0.008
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
            let box = observation.boundingBox
            return OCRLine(text: candidate.string,
                           box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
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
                RecognitionLanguages.configure(textRequest)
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
