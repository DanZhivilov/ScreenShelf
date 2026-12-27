import Foundation
import Testing
@testable import ScreenShelf

/// Updates on a small disk that really runs out of space.
@Suite struct UpdaterTests {
    private let fm = FileManager.default

    private struct Failed: Error { let text: String }

    @discardableResult
    private func run(_ path: String, _ arguments: [String], environment: [String: String]? = nil) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        if let environment { process.environment = environment }
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failed(text: text) }
        return text
    }

    /// A signed app of about 3 MB that does nothing.
    private func makeApp(_ app: URL, version: String, oldFile: Bool = false) throws {
        let contents = app.appendingPathComponent("Contents")
        for name in ["MacOS", "Resources"] {
            try fm.createDirectory(at: contents.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let info = ["CFBundleIdentifier": "test.screenshelf.updater", "CFBundleExecutable": "ScreenShelf",
                    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        try fm.copyItem(atPath: "/usr/bin/true", toPath: contents.appendingPathComponent("MacOS/ScreenShelf").path)
        var noise = Data(count: 3_000_000)
        noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try noise.write(to: contents.appendingPathComponent("Resources/data"))
        if oldFile { try Data("old".utf8).write(to: contents.appendingPathComponent("Resources/old.strings")) }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    }

    private func version(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private func isIntact(_ app: URL) -> Bool {
        (try? run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])) != nil
            && fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/ScreenShelf").path)
    }

    /// folder is on the usual disk, disk is a separate one of the given size.
    private func withDisk(megabytes: Int, _ body: (_ folder: URL, _ disk: URL) throws -> Void) throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        let disk = folder.appendingPathComponent("disk", isDirectory: true)
        try fm.createDirectory(at: disk, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let image = folder.appendingPathComponent("disk.dmg")
        try run("/usr/bin/hdiutil", ["create", "-quiet", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", "Updater", image.path])
        try run("/usr/bin/hdiutil", ["attach", image.path, "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", disk.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", disk.path, "-force", "-quiet"]) }
        try body(folder, disk)
    }

    @Test func fullDiskKeepsTheOldVersion() throws {
        try withDisk(megabytes: 5) { folder, disk in
            let current = disk.appendingPathComponent("ScreenShelf.app"), new = folder.appendingPathComponent("ScreenShelf.app")
            try makeApp(current, version: "1.0")
            try makeApp(new, version: "2.0")
            #expect(throws: Updater.UpdateError.noSpace) { try Updater.stage(new, nextTo: current) }
            #expect(try fm.contentsOfDirectory(atPath: disk.path).filter { $0.hasPrefix("ScreenShelf") } == ["ScreenShelf.app"])
            #expect(isIntact(current))
            #expect(version(current) == "1.0")
        }
    }

    @Test func noSpaceToUnpack() throws {
        try withDisk(megabytes: 2) { folder, disk in
            let new = folder.appendingPathComponent("ScreenShelf.app"), zip = folder.appendingPathComponent("a.zip")
            try makeApp(new, version: "2.0")
            try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, zip.path])
            #expect(throws: Updater.UpdateError.noSpace) { try Updater.unpack(zip, to: disk.appendingPathComponent("unpacked")) }
            try Data("not a zip".utf8).write(to: zip)
            #expect(throws: Updater.UpdateError.unpack) { try Updater.unpack(zip, to: folder.appendingPathComponent("unpacked")) }
        }
    }

    @Test func damagedCopyIsNotInstalled() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let current = folder.appendingPathComponent("ScreenShelf.app"), new = folder.appendingPathComponent("new/ScreenShelf.app")
        try makeApp(current, version: "1.0")
        try makeApp(new, version: "2.0")
        try fm.removeItem(at: new.appendingPathComponent("Contents/MacOS/ScreenShelf"))
        #expect(throws: Updater.UpdateError.copy) { try Updater.stage(new, nextTo: current) }
        #expect(!fm.fileExists(atPath: current.path + ".new"))
        #expect(isIntact(current))
    }

    /// The whole swap with enough space.
    @Test func swapInstallsTheNewVersion() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let current = folder.appendingPathComponent("ScreenShelf.app"), work = folder.appendingPathComponent("work")
        let new = work.appendingPathComponent("ScreenShelf.app")
        try makeApp(current, version: "1.0", oldFile: true)
        try makeApp(new, version: "2.0")
        let staged = try Updater.stage(new, nextTo: current)
        let ready = Updater.Prepared(staged: staged, currentApp: current, work: work)
        // No process has this number, and nothing is opened.
        let swap = try Updater.startSwap(ready, after: 999_999_999, open: "/usr/bin/true")
        swap.waitUntilExit()
        #expect(version(current) == "2.0")
        #expect(!fm.fileExists(atPath: current.appendingPathComponent("Contents/Resources/old.strings").path), "nothing of the old version")
        #expect(isIntact(current))
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["ScreenShelf.app"])
    }

    /// Something happened to the new copy after the check.
    @Test func swapWithoutANewVersionKeepsTheOldOne() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let current = folder.appendingPathComponent("ScreenShelf.app")
        try makeApp(current, version: "1.0")
        let staged = URL(fileURLWithPath: current.path + ".new")
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        let ready = Updater.Prepared(staged: staged, currentApp: current, work: folder.appendingPathComponent("work"))
        try Updater.startSwap(ready, after: 999_999_999, open: "/usr/bin/true").waitUntilExit()
        #expect(version(current) == "1.0")
        #expect(isIntact(current))
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["ScreenShelf.app"])
    }

    // MARK: install.sh

    /// Runs the installer with a local archive. It installs to the given folder, and stops or opens nothing.
    private func install(_ app: URL, to applications: URL, work: URL) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let script = try String(contentsOf: root.appendingPathComponent("install.sh"), encoding: .utf8)
            .replacingOccurrences(of: "$HOME/Applications", with: "/Applications")
            .replacingOccurrences(of: "/Applications", with: applications.path)
        // Not a single way to the real folder.
        try #require(!script.replacingOccurrences(of: applications.path, with: "").contains("/Applications"))
        let file = work.appendingPathComponent("install.sh"), bin = work.appendingPathComponent("bin")
        try script.write(to: file, atomically: true, encoding: .utf8)
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, work.appendingPathComponent("a.zip").path])
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let stubs = [
            "curl": "cp '\(work.path)/a.zip' \"${@: -1}\"", "pkill": ":", "open": "echo OPENED",
            "sysctl": "echo 1", "sw_vers": "echo 26.0",
            // The test app has another certificate. Everything else is checked for real.
            "codesign": "exec /usr/bin/codesign --verify --deep --strict \"${@: -1}\"",
        ]
        for (name, body) in stubs {
            let stub = bin.appendingPathComponent(name)
            try "#!/bin/bash\n\(body)\n".write(to: stub, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        }
        return try run("/bin/bash", [file.path], environment: [
            "PATH": "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin", "HOME": work.path, "TMPDIR": work.path,
        ])
    }

    @Test func installerOnAFullDiskKeepsTheOldVersion() throws {
        try withDisk(megabytes: 5) { folder, disk in
            let current = disk.appendingPathComponent("ScreenShelf.app"), new = folder.appendingPathComponent("ScreenShelf.app")
            try makeApp(current, version: "1.0")
            try makeApp(new, version: "2.0")
            let error = #expect(throws: Failed.self) { try install(new, to: disk, work: folder) }
            #expect(error?.text.contains("isn't enough disk space") == true)
            #expect(error?.text.contains("OPENED") == false)
            #expect(try fm.contentsOfDirectory(atPath: disk.path).filter { $0.hasPrefix("ScreenShelf") } == ["ScreenShelf.app"])
            #expect(isIntact(current))
            #expect(version(current) == "1.0")
        }
    }

    @Test func installerRejectsADamagedArchive() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let place = folder.appendingPathComponent("Apps"), new = folder.appendingPathComponent("ScreenShelf.app")
        let current = place.appendingPathComponent("ScreenShelf.app")
        try makeApp(current, version: "1.0")
        try makeApp(new, version: "2.0")
        try Data("changed".utf8).write(to: new.appendingPathComponent("Contents/Resources/data"))
        let error = #expect(throws: Failed.self) { try install(new, to: place, work: folder) }
        #expect(error?.text.contains("signature doesn't match") == true)
        #expect(version(current) == "1.0")
        #expect(isIntact(current))
    }

    @Test func installerReplacesTheOldVersion() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        let place = folder.appendingPathComponent("Apps"), new = folder.appendingPathComponent("ScreenShelf.app")
        let current = place.appendingPathComponent("ScreenShelf.app")
        try makeApp(current, version: "1.0", oldFile: true)
        try makeApp(new, version: "2.0")
        #expect(try install(new, to: place, work: folder).contains("OPENED"))
        #expect(version(current) == "2.0")
        #expect(!fm.fileExists(atPath: current.appendingPathComponent("Contents/Resources/old.strings").path), "nothing of the old version")
        #expect(isIntact(current))
        #expect(try fm.contentsOfDirectory(atPath: place.path) == ["ScreenShelf.app"])
    }
}
