import AppKit
import Foundation
import Testing
@testable import ScreenShelf

@MainActor
@Suite struct EditorModelTests {
    private func makeModel() throws -> EditorModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        let item = HistoryItem(originalName: "a.png", currentURL: url, category: .other, date: Date(), isVideo: false)
        return try #require(EditorModel(item: item))
    }

    private func press(_ character: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode
        ))
    }

    @Test func russianLayoutPicksTools() throws {
        let model = try makeModel()
        for (character, keyCode, tool) in [("и", 11, .blur), ("ф", 0, .arrow), ("к", 15, .rect), ("з", 35, .pen),
                                           ("е", 17, .text), ("с", 8, .crop), ("м", 9, .select)]
            as [(String, UInt16, EditorTool)] {
            #expect(model.handleToolKey(try press(character, keyCode)))
            #expect(model.tool == tool)
        }
    }

    @Test func latinCommandsAndArrowsAreLeftAlone() throws {
        let model = try makeModel()
        let before = model.tool
        #expect(!model.handleToolKey(try press("b", 11)))
        #expect(!model.handleToolKey(try press("и", 11, .command)))
        #expect(!model.handleToolKey(try press("\u{F700}", 126)))
        #expect(model.tool == before)
    }

    @Test func unsavedWorkIsNoticed() throws {
        let model = try makeModel()
        #expect(!model.hasUnsavedWork)
        model.setBackground(model.background == nil ? .ocean : nil)
        #expect(model.hasUnsavedWork)
    }
}
