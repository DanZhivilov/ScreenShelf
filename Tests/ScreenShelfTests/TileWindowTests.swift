import Foundation
import Testing
@testable import ScreenShelf

@MainActor
@Suite struct TileWindowTests {
    @Test func visibleTilesAppearAtOnce() {
        let tiles = TileWindow()
        tiles.show(rows: 0..<4, columns: 4, total: 50)
        #expect(tiles.built == 0..<16)
        // A jump far down: nothing from the old place is kept.
        tiles.show(rows: 9..<13, columns: 4, total: 50)
        #expect(tiles.built == 36..<50)
        tiles.reset()
        #expect(tiles.built.isEmpty)
    }

    @Test func fewTilesPerStepUntilReady() {
        var built = 16..<32
        let wanted = 8..<48
        var steps = 0
        while let next = TileWindow.closer(built, to: wanted) {
            #expect(abs(next.lowerBound - built.lowerBound) <= TileWindow.step)
            #expect(abs(next.upperBound - built.upperBound) <= TileWindow.step)
            built = next
            steps += 1
            guard steps < 100 else { break }
        }
        #expect(built == wanted)
        #expect(steps == 12)
        // Distant tiles are removed.
        #expect(TileWindow.closer(0..<48, to: 8..<48) == 2..<48)
        #expect(TileWindow.closer(8..<60, to: 8..<48) == 8..<58)
    }

    /// Thousands of screenshots scrolled without a pause: the number of tiles stays the same.
    @Test func longScrollDoesNotPileUp() {
        let tiles = TileWindow()
        for row in 0..<246 {
            tiles.show(rows: row..<row + 4, columns: 4, total: 1000)
            #expect(tiles.built.count <= 16 * 4)
        }
        tiles.reset()
    }

    @Test func deletedTilesAreNotShown() {
        let tiles = TileWindow()
        tiles.show(rows: 0..<4, columns: 4, total: 16)
        tiles.show(rows: 0..<4, columns: 4, total: 5)
        #expect(tiles.built == 0..<5)
        tiles.show(rows: 0..<4, columns: 4, total: 0)
        #expect(tiles.built.isEmpty)
    }

    @Test func fillsAndLoadsNearbyPreviews() async throws {
        let tiles = TileWindow(), near = LoadedPreview(), far = LoadedPreview()
        tiles.register(near, at: 17)
        tiles.register(far, at: 40)
        tiles.show(rows: 0..<4, columns: 4, total: 1000)
        for _ in 0..<100 where tiles.built != 0..<28 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tiles.built == 0..<28)
        #expect(near.isNear)
        #expect(!far.isNear)
        tiles.reset()
    }
}
