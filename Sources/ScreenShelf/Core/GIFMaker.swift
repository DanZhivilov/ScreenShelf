import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Screen recording → lightweight looping GIF next to it (for Telegram, Notion, README).
/// Limits keep the file and memory small: first 15 seconds, 10 fps, up to 540 px wide.
enum GIFMaker {
    enum Failure: Error { case read, write }

    static let fps = 10.0
    static let maxSeconds = 15.0
    static let maxWidth: CGFloat = 540

    /// Returns the GIF URL and whether the recording was over the limit (only the beginning is used then).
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
            // The frame couldn't be read: repeat the previous one to keep the frame count.
            let frame = (try? await generator.image(at: time).image) ?? last
            guard let frame else { continue }
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
            last = frame
        }
        guard last != nil, CGImageDestinationFinalize(destination) else { throw Failure.write }
        return (destinationURL, duration > maxSeconds)
    }
}
