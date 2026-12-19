import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Запись экрана → лёгкий зацикленный GIF рядом с ней (для Telegram, Notion, README).
/// Ограничения держат файл и память маленькими: первые 15 секунд, 10 кадров в секунду, ширина до 540 px.
enum GIFMaker {
    enum Failure: Error { case read, write }

    static let fps = 10.0
    static let maxSeconds = 15.0
    static let maxWidth: CGFloat = 540

    /// Возвращает адрес GIF и была ли запись длиннее предела (тогда взято только начало).
    static func make(from url: URL) async throws -> (url: URL, trimmed: Bool) {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw Failure.read }
        let length = min(duration, maxSeconds)
        let count = max(1, Int(length * fps))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxWidth, height: maxWidth * 3)
        let tolerance = CMTime(value: 1, timescale: 20)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let destinationURL = FileOrganizer.uniqueURL(
            in: url.deletingLastPathComponent(),
            base: url.deletingPathExtension().lastPathComponent,
            ext: "gif"
        )
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL, UTType.gif.identifier as CFString, count, nil
        ) else { throw Failure.write }
        let loop: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(destination, loop as CFDictionary)
        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / fps],
        ]

        var last: CGImage?
        for index in 0..<count {
            let time = CMTime(seconds: Double(index) / fps, preferredTimescale: 600)
            // Кадр не прочитался — повторяем прошлый, чтобы число кадров совпало.
            let frame = (try? await generator.image(at: time).image) ?? last
            guard let frame else { continue }
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
            last = frame
        }
        guard last != nil, CGImageDestinationFinalize(destination) else { throw Failure.write }
        return (destinationURL, duration > maxSeconds)
    }
}
