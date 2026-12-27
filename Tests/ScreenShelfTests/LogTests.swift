import Foundation
import Testing
@testable import ScreenShelf

/// Names of screenshots say what is on them, so they don't get into the logs. Messages of macOS have them too.
@Suite struct LogTests {
    @Test func errorsHaveNoNames() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Anna-secret-\(UUID().uuidString).png")
        var thrown: Error?
        do { try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("x")) } catch { thrown = error }
        let error = try #require(thrown)
        #expect(error.localizedDescription.contains("Anna-secret"))
        #expect(Log.code(error) == "NSCocoaErrorDomain 4, NSPOSIXErrorDomain 2")
    }

    @Test func noLineWritesAName() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var checked = 0
        for file in files {
            for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated()
            where line.contains(#/(Log\.(watcher|ocr|files|ui)\.|DebugLog\.write\(|NSLog\(|\bprint\()/#) {
                checked += 1
                let rest = line.replacing("Log.code(error), privacy: .public", with: "").replacing("Log.code(error)", with: "")
                // Errors of an update are about the app itself.
                let found = rest.contains(#/localizedDescription|errorText|[a-z]Name\b|\.name\b|lastPathComponent|\.title|reason|searchText|privacy: \.public/#)
                    || (rest.contains("\\(error)") && !rest.contains("\"update "))
                #expect(!found, "\(file.lastPathComponent):\(number + 1)")
            }
        }
        #expect(checked > 30)
    }
}
