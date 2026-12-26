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

    /// Measured in December 2026: t.me answers with an error somewhere above 4,000 characters in a link,
    /// and GitHub loses the text while signing in above 4,000. English takes 1 to 3 of them for a letter, Russian 6.
    @MainActor
    @Test(arguments: ["a", "ж", "é", "漢", "🙂", "👨‍👩‍👧‍👦", "\n", "я не вижу скрин, "])
    func longestTextStillOpens(piece: String) throws {
        let state = AppState.shared
        defer { state.feedbackText = "" }
        state.feedbackText = String(repeating: piece, count: 3000)
        let text = state.feedbackText
        #expect(text.count > 30)
        #expect(Feedback.length(of: text) <= Feedback.maxLength)
        // Text of spaces only is trimmed, so put a letter at the end.
        for kind in Feedback.Kind.allCases {
            let item = Feedback(kind: kind, text: "a" + text + "a", appVersion: "2.14.10", system: "macOS 26.10.1")
            for url in [item.telegramAppURL(in: .russian), item.telegramWebURL(in: .russian), item.gitHubURL] {
                #expect(try #require(url).absoluteString.count <= 3500)
            }
        }
    }

    @MainActor
    @Test func counterCountsCharacters() {
        #expect(Feedback.length(of: "") == 0)
        #expect(Feedback.length(of: "Не вижу скрин") == 13)
        #expect(Feedback.length(of: "C++ & C#: 50%\n") == 14)
        // A text within the limit is not touched.
        let text = String(repeating: "ж", count: Feedback.maxLength)
        let state = AppState.shared
        defer { state.feedbackText = "" }
        state.feedbackText = text
        #expect(state.feedbackText == text)
        state.feedbackText = text + "ж"
        #expect(state.feedbackText == text)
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
