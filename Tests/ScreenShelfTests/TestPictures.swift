import AppKit
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ScreenShelf

/// Pictures for tests: text at known places, saved to a temporary folder.
enum TestPicture {
    struct Line {
        let text: String
        let x: CGFloat
        /// From the top.
        let y: CGFloat
        var size: CGFloat = 40
    }

    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    static func context(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func draw(_ width: Int, _ height: Int, _ lines: [Line], corners: Bool = false) -> CGImage {
        let context = context(width, height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for line in lines {
            let text = NSAttributedString(string: line.text, attributes: [
                .font: NSFont.systemFont(ofSize: line.size), .foregroundColor: NSColor.black,
            ])
            context.textPosition = CGPoint(x: line.x, y: CGFloat(height) - line.y - line.size)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        if corners {
            for (corner, color) in zip(cornerPoints(width, height), cornerColors) {
                context.setFillColor(CGColor(srgbRed: color[0], green: color[1], blue: color[2], alpha: 1))
                context.fill(CGRect(x: corner.x - 30, y: CGFloat(height) - corner.y - 30, width: 60, height: 60))
            }
        }
        return context.makeImage()!
    }

    /// Top left red, top right green, bottom left blue, bottom right black.
    static let cornerColors: [[CGFloat]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [0, 0, 0]]
    static func cornerPoints(_ width: Int, _ height: Int) -> [CGPoint] {
        let right = CGFloat(width) - 30, bottom = CGFloat(height) - 30
        return [CGPoint(x: 30, y: 30), CGPoint(x: right, y: 30), CGPoint(x: 30, y: bottom), CGPoint(x: right, y: bottom)]
    }

    /// What is in the corners, in the order of cornerColors. Compression changes colors a little.
    static func corners(of image: CGImage) -> [[CGFloat]] {
        let bitmap = NSBitmapImageRep(cgImage: image)
        return cornerPoints(image.width, image.height).map { point in
            let color = bitmap.colorAt(x: Int(point.x), y: Int(point.y))!.usingColorSpace(.sRGB)!
            return [color.redComponent, color.greenComponent, color.blueComponent].map { $0 > 0.5 ? 1 : 0 }
        }
    }

    /// The pixels as a camera stores them: a viewer turns them upright by the EXIF orientation.
    static func stored(_ upright: CGImage, orientation: Int) -> CGImage {
        let turned = orientation > 4
        let width = turned ? upright.height : upright.width, height = turned ? upright.width : upright.height
        let from = context(upright.width, upright.height), to = context(width, height)
        from.draw(upright, in: CGRect(x: 0, y: 0, width: upright.width, height: upright.height))
        let source = from.data!.assumingMemoryBound(to: UInt32.self), result = to.data!.assumingMemoryBound(to: UInt32.self)
        for y in 0..<height {
            for x in 0..<width {
                let (u, v) = switch orientation {
                case 2: (width - 1 - x, y)
                case 3: (width - 1 - x, height - 1 - y)
                case 4: (x, height - 1 - y)
                case 5: (y, x)
                case 6: (height - 1 - y, x)
                case 7: (height - 1 - y, width - 1 - x)
                case 8: (y, width - 1 - x)
                default: (x, y)
                }
                result[y * to.bytesPerRow / 4 + x] = source[v * from.bytesPerRow / 4 + u]
            }
        }
        return to.makeImage()!
    }

    static func newURL(_ ext: String = "png") -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("picture-\(UUID().uuidString).\(ext)")
    }

    static func save(_ image: CGImage, to url: URL, orientation: Int? = nil) throws {
        let type = try #require(UTType(filenameExtension: url.pathExtension))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, properties)
        try #require(CGImageDestinationFinalize(destination))
    }

    static func item(_ url: URL, searchText: String? = nil) -> HistoryItem {
        HistoryItem(originalName: url.lastPathComponent, currentURL: url, category: .other, date: Date(), isVideo: false,
                    searchText: searchText)
    }

    /// As any other app shows the file: with the orientation applied.
    static func shown(_ url: URL) throws -> CGImage {
        try #require(Thumbnailer.cgImage(url: url, maxPixelSize: 20000))
    }
}
