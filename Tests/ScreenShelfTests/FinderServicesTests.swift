import AppKit
import Testing
@testable import ScreenShelf

/// Finder → right click → Services: three items in the language of macOS, English if it isn't Russian.
@Suite struct FinderServicesTests {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func info() throws -> NSDictionary {
        try #require(NSDictionary(contentsOf: root.appendingPathComponent("Support/Info.plist")))
    }

    private func services() throws -> [[String: Any]] { try #require(try info()["NSServices"] as? [[String: Any]]) }

    private func titles() throws -> [String] {
        try services().map { service in
            let names = try #require(service["NSMenuItem"] as? [String: String])
            #expect(Array(names.keys) == ["default"], "translations are in ServicesMenu.strings")
            return try #require(names["default"])
        }
    }

    private func translations(_ language: String) throws -> [String: String] {
        try #require(NSDictionary(contentsOf: root.appendingPathComponent("Support/\(language).lproj/ServicesMenu.strings")) as? [String: String])
    }

    @Test func threeItems() throws {
        #expect(try services().count == 3 && Set(titles()).count == 3)
        #expect(try Set(services().compactMap { $0["NSMessage"] as? String }).count == 3)
    }

    /// macOS shows the default title in every language without a translation.
    @Test func titlesInBothLanguages() throws {
        let titles = try titles(), english = try translations("en"), russian = try translations("ru")
        #expect(Set(english.keys) == Set(titles) && Set(russian.keys) == Set(titles))
        func isRussian(_ text: String) -> Bool { text.contains(#/\p{Cyrillic}/#) }
        for title in titles {
            #expect(!isRussian(title) && english[title] == title, "\(title)")
            #expect(isRussian(russian[title] ?? ""), "\(title)")
        }
        #expect(Set(russian.values).count == 3)
        #expect(try info()["CFBundleDevelopmentRegion"] as? String == "en")
    }

    @Test func everyItemHasAHandler() throws {
        for service in try services() {
            let message = try #require(service["NSMessage"] as? String)
            #expect(ServiceProvider.shared.responds(to: Selector("\(message):userData:error:")), "\(message)")
            // The port is the name of the app that macOS sends the files to.
            #expect(service["NSPortName"] as? String == (try info()["CFBundleExecutable"] as? String))
        }
    }

    /// Another registered copy may add its own items or answer instead of the installed app.
    @Test func buildScripts() throws {
        let build = try String(contentsOf: root.appendingPathComponent("build.sh"), encoding: .utf8)
        let copied = try #require(build.range(of: "cp -R Support/ru.lproj Support/en.lproj"))
        let signed = try #require(build.range(of: "codesign --force"))
        #expect(copied.upperBound < signed.lowerBound, "translations are signed too")
        #expect(build.components(separatedBy: "\nforget_copy \"$APP\"").count == 2 && build.contains("    forget_copy \"$APP\""))
        let test = try String(contentsOf: root.appendingPathComponent("Support/test-build.sh"), encoding: .utf8)
        #expect(test.contains("Delete :NSServices"))
    }
}
