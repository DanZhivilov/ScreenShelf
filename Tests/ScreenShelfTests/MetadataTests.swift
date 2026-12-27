import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ScreenShelf

extension SharedStateTests {
    /// A hidden picture must not carry the original in its metadata: a small copy, the place, the camera's notes.
    @MainActor
    @Suite struct MetadataTests {
        let state = AppState.shared
        static let secret = "SECRETNOTE"
        static let whereFroms = "com.apple.metadata:kMDItemWhereFroms", tags = "com.apple.metadata:_kMDItemUserTags"
        static let resources = "com.apple.ResourceFork", finderInfo = "com.apple.FinderInfo"

        /// As from a phone: Display P3, on its side, with everything a file can have.
        private func photo(_ ext: String) throws -> URL {
            let upright = TestPicture.draw(900, 1200, [
                .init(text: "Delivery", x: 120, y: 200), .init(text: "+7 777 123 45 67", x: 120, y: 500, size: 50),
            ], corners: true)
            let stored = TestPicture.stored(upright, orientation: 6)
            // The same numbers in a wider space: clear green is not a color of sRGB.
            let picture = try #require(stored.copy(colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!))
            let url = TestPicture.newURL(ext), type = try #require(UTType(filenameExtension: ext))
            let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
            let xmp = CGImageMetadataCreateMutable()
            CGImageMetadataSetValueWithPath(xmp, nil, "dc:description" as CFString, Self.secret as CFString)
            CGImageDestinationAddImageAndMetadata(destination, picture, xmp, [
                kCGImagePropertyOrientation: 6, kCGImageDestinationEmbedThumbnail: true,
                kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144,
                kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 43.238, kCGImagePropertyGPSLatitudeRef: "N",
                                                kCGImagePropertyGPSLongitude: 76.945, kCGImagePropertyGPSLongitudeRef: "E"],
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: Self.secret, kCGImagePropertyExifDateTimeOriginal: "2026:12:24 15:09:00"],
                kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: Self.secret, kCGImagePropertyTIFFSoftware: Self.secret],
                kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: Self.secret],
            ] as CFDictionary)
            if ext == "heic" {
                let map = Data(repeating: 200, count: 300 * 225)
                CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, [
                    kCGImageAuxiliaryDataInfoData: map,
                    kCGImageAuxiliaryDataInfoDataDescription: ["PixelFormat": 0x4C303038, "Width": 300, "Height": 225, "BytesPerRow": 300],
                ] as CFDictionary)
            }
            try #require(CGImageDestinationFinalize(destination))
            // What macOS keeps next to a file.
            for name in [Self.whereFroms, Self.tags] {
                try set(name, PropertyListSerialization.data(fromPropertyList: [Self.secret], format: .binary, options: 0), url)
            }
            try set(Self.resources, Data(Self.secret.utf8), url)
            var info = [UInt8](repeating: 0, count: 32)
            info[8] = 0x04 // It has its own icon, a small copy of the picture.
            info[9] = 0x0C // An old Finder label.
            try set(Self.finderInfo, Data(info), url)
            try set(InboxWatcher.captureMarker, PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0), url)
            return url
        }

        private func set(_ name: String, _ data: Data, _ url: URL) throws {
            try #require(data.withUnsafeBytes { setxattr(url.path, name, $0.baseAddress, data.count, 0, 0) } == 0, "\(name)")
        }

        private func attribute(_ name: String, _ url: URL) -> Data? {
            let size = getxattr(url.path, name, nil, 0, 0, 0)
            guard size >= 0 else { return nil }
            var data = Data(count: size)
            _ = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, size, 0, 0) }
            return data
        }

        /// Everything that is left of the original.
        private func traces(_ url: URL) throws -> Set<String> {
            var found = Set<String>()
            let data = try Data(contentsOf: url)
            if data.range(of: Data(Self.secret.utf8)) != nil { found.insert("text in the file") }
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            if CGImageSourceGetCount(source) != 1 { found.insert("more pictures") }
            if url.pathExtension == "jpg" {
                // For JPEG, macOS gives the picture itself instead of a missing thumbnail. A real one is a JPEG inside of the JPEG.
                let start = Data([0xFF, 0xD8, 0xFF])
                if data.dropFirst(3).range(of: start) != nil { found.insert("thumbnail") }
            } else if CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageIfAbsent: false] as CFDictionary) != nil {
                found.insert("thumbnail")
            }
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            if properties[kCGImagePropertyGPSDictionary] != nil { found.insert("place") }
            if properties[kCGImagePropertyIPTCDictionary] != nil { found.insert("notes") }
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
            if exif[kCGImagePropertyExifDateTimeOriginal] != nil || exif[kCGImagePropertyExifUserComment] != nil { found.insert("camera") }
            for type in [kCGImageAuxiliaryDataTypeHDRGainMap, kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypeDisparity] {
                if CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type) != nil { found.insert("second picture") }
            }
            if attribute(Self.whereFroms, url) != nil { found.insert("address") }
            if attribute(Self.resources, url) != nil { found.insert("resources") }
            if let info = attribute(Self.finderInfo, url), info[8] & 0x04 != 0 { found.insert("icon") }
            return found
        }

        /// The numbers of the colors and their space are as they were.
        private func expectSamePicture(_ url: URL) throws {
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            #expect((properties[kCGImagePropertyProfileName] as? String)?.contains("P3") == true)
            #expect(properties[kCGImagePropertyDPIWidth] as? Double == 144)
            #expect(properties[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
            let image = try TestPicture.shown(url)
            #expect(image.width == 900 && image.height == 1200)
            let bitmap = NSBitmapImageRep(cgImage: image)
            for (point, expected) in zip(TestPicture.cornerPoints(900, 1200), TestPicture.cornerColors) {
                var pixel = [Int](repeating: 0, count: 4)
                bitmap.getPixel(&pixel, atX: Int(point.x), y: Int(point.y))
                for (value, color) in zip(pixel, expected) { #expect(abs(value - Int(color * 255)) < 12, "\(point) \(pixel)") }
            }
        }

        private func check(_ url: URL) throws {
            let left = try traces(url)
            #expect(left.isEmpty, "\(left.sorted())")
            try expectSamePicture(url)
            // The user's tags and label and the mark of a screenshot are not about the picture.
            #expect(attribute(Self.tags, url) != nil && attribute(InboxWatcher.captureMarker, url) != nil)
            #expect(attribute(Self.finderInfo, url)?[9] == 0x0C)
        }

        private func allTraces(_ ext: String) -> Set<String> {
            var all: Set = ["text in the file", "thumbnail", "place", "camera", "address", "resources", "icon"]
            if ext == "heic" { all.insert("second picture") }
            return all
        }

        @Test(arguments: ["jpg", "heic"])
        func hidePrivateInfo(ext: String) async throws {
            let url = try photo(ext), id = UUID(), before = try Data(contentsOf: url)
            defer { EditBackup.remove(id); try? FileManager.default.removeItem(at: url) }
            #expect(try traces(url).isSuperset(of: allTraces(ext)), "the test photo itself")
            #expect(try await Redactor.apply(itemID: id, url: url).outcome == .hidden(1))
            try check(url)
            // The original comes back with everything it had.
            try EditBackup.restore(id, to: url, expecting: EditBackup.fingerprint(url))
            #expect(try Data(contentsOf: url) == before)
            #expect(try traces(url).isSuperset(of: allTraces(ext)))
        }

        @Test(arguments: ["jpg", "heic"], [BlurKind.cover, .blur, .pixelate])
        func blurByHand(ext: String, kind: BlurKind) async throws {
            let url = try photo(ext), item = TestPicture.item(url)
            state.history = [item]
            defer { state.history = []; EditBackup.remove(item.id); try? FileManager.default.removeItem(at: url) }
            let model = try #require(EditorModel(item: item))
            model.annotations.append(Annotation(shape: .blur(CGRect(x: 100, y: 480, width: 600, height: 90), kind, 1), ink: .black, width: 4))
            model.dirty = true
            guard case .saved = await state.saveEdits(model) else { Issue.record("not saved"); return }
            try check(url)
        }
    }
}
