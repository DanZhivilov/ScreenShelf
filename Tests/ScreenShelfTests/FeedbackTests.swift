import AppKit
import SwiftUI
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
    @Test(arguments: ["a", "ж", "é", "漢", "🙂", "👨‍👩‍👧‍👦", "\n", "я не вижу скрин, "])
    func longestTextStillOpens(piece: String) throws {
        // The longest text that can be sent. Spaces at the ends are trimmed, so there is a letter there.
        var text = "a"
        while feedback(.idea, text + piece + "a").canSend { text += piece }
        text += "a"
        #expect(text.count > 30)
        #expect(!feedback(.idea, text + piece).canSend)
        for kind in Feedback.Kind.allCases {
            let item = Feedback(kind: kind, text: text, appVersion: "2.14.10", system: "macOS 26.10.1")
            for url in [item.telegramAppURL(in: .russian), item.telegramWebURL(in: .russian), item.gitHubURL] {
                #expect(try #require(url).absoluteString.count <= 3500)
            }
        }
    }

    @Test func counterCountsCharacters() {
        #expect(Feedback.length(of: "") == 0)
        #expect(Feedback.length(of: "Не вижу скрин") == 13)
        #expect(Feedback.length(of: "C++ & C#: 50%\n") == 14)
    }

    /// The number on the counter is the one that turns the buttons off, with emoji too.
    @Test(arguments: ["ж", "a", "🙂", "👨‍👩‍👧‍👦"])
    func counterAndLimitAgree(last: String) {
        let size = Feedback.length(of: last)
        let full = feedback(.idea, String(repeating: "ж", count: Feedback.maxLength - size) + last)
        #expect(full.length == Feedback.maxLength && full.excess == 0 && full.canSend)
        let over = feedback(.idea, full.text + "ж")
        #expect(over.length == Feedback.maxLength + 1 && over.excess == 1 && !over.canSend)
        #expect(feedback(.idea, String(repeating: "ж", count: 770)).excess == 270)
        #expect(!feedback(.idea, "  ").canSend)
    }

    /// The real field in a window that is never shown: paste, delete and undo.
    @MainActor
    @Test func counterFollowsTheField() async throws {
        let state = AppState.shared
        state.feedbackText = ""
        defer { state.feedbackText = "" }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(tab: .feedback).environment(state))
        window.layoutIfNeeded()
        func find(_ view: NSView) -> NSView? {
            if let field = view as? NSTextField, field.isEditable { return field }
            if let text = view as? NSTextView, text.isEditable { return text }
            return view.subviews.lazy.compactMap(find).first
        }
        let field = try #require(window.contentView.flatMap(find))
        #expect(window.makeFirstResponder(field))
        let editor = try #require(window.firstResponder as? NSTextView)
        func settle() async throws {
            for _ in 0..<5 { try await Task.sleep(for: .milliseconds(20)); window.layoutIfNeeded() }
        }

        /// Every step is undone on its own, as with real keys.
        let undo = try #require(editor.undoManager)
        undo.groupsByEvent = false
        func step(_ change: () -> Void) async throws {
            undo.beginUndoGrouping()
            change()
            editor.breakUndoCoalescing()
            undo.endUndoGrouping()
            try await settle()
        }
        func expect(_ count: Int, _ excess: Int) {
            #expect(editor.string.count == count)
            #expect(state.feedback.length == count)
            #expect(state.feedback.excess == excess)
            #expect(state.feedback.canSend == (excess == 0))
        }

        try await step { editor.insertText(String(repeating: "ж", count: 770), replacementRange: NSRange(location: 0, length: 0)) }
        expect(770, 270)
        try await step { editor.deleteBackward(nil) }
        expect(769, 269)
        try await step { editor.insertText("", replacementRange: NSRange(location: 500, length: 269)) }
        expect(500, 0)
        undo.undo()
        try await settle()
        expect(769, 269)
        undo.redo()
        try await settle()
        expect(500, 0)
        try await step { editor.insertText("ж", replacementRange: NSRange(location: 500, length: 0)) }
        expect(501, 1)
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
