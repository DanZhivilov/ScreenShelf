import Foundation
import Testing
@testable import ScreenShelf

@Suite struct FeedbackTests {
    private func feedback(_ kind: Feedback.Kind, _ text: String) -> Feedback {
        Feedback(kind: kind, text: text, appVersion: "2.14", system: "macOS 26.1")
    }

    private func fields(_ url: URL?) throws -> [String: String] {
        let link = try #require(url)
        let items = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    /// Characters that usually break links must arrive unchanged.
    @Test func textSurvivesTheLink() throws {
        let text = "C++ & C#: 50% = ?\nВторая строка 🙂"
        let item = feedback(.problem, "  \(text)\n")
        let expected = "Problem · ScreenShelf 2.14, macOS 26.1\n\n\(text)"
        #expect(try fields(item.telegramAppURL(in: .english)) == ["domain": Feedback.telegram, "text": expected])
        #expect(try fields(item.telegramWebURL(in: .english)) == ["text": expected])
        // A bare plus turns into a space on the other side.
        #expect(item.telegramWebURL(in: .english)?.absoluteString.contains("+") == false)
        #expect(item.message(in: .russian).hasPrefix("Проблема · "))
    }

    @Test func emptyTextIsNotSent() {
        #expect(feedback(.idea, " \n ").isEmpty)
        #expect(!feedback(.idea, "Dark icon").isEmpty)
    }

    @Test func longTextStillMakesALink() {
        let item = feedback(.problem, String(repeating: "ж", count: Feedback.maxLength))
        #expect(item.telegramAppURL(in: .russian) != nil)
        #expect(item.gitHubURL != nil)
    }

    /// The form fields are filled by id, so the ids must exist in the templates.
    @Test(arguments: Feedback.Kind.allCases)
    func gitHubFieldsMatchTheTemplates(kind: Feedback.Kind) throws {
        var fields = try fields(feedback(kind, "Text").gitHubURL)
        let name = try #require(fields["template"])
        fields["template"] = nil
        let template = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".github/ISSUE_TEMPLATE/\(name)")
        let form = try String(contentsOf: template, encoding: .utf8)
        #expect(!fields.isEmpty)
        for id in fields.keys { #expect(form.contains("id: \(id)\n")) }
    }
}
