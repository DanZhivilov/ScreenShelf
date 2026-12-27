import Foundation
import Testing
@testable import ScreenShelf

@Suite struct ReleaseRunTests {
    typealias Step = ReleaseRun.Step

    @Test func stepsFromTheLog() {
        let log = """
        @check start
        @check done
        @tests already
        @build start
        ▸ Compiling...
        """
        let going = ReleaseRun.parse(log)
        #expect(going.marks == [.check: .done, .tests: .done, .build: .running] && going.problem == nil)
        let failed = ReleaseRun.parse(log + "\n✗ Сборка не удалась | The build failed\n")
        #expect(failed.marks[.build] == .failed && failed.problem == Phrase("Сборка не удалась", "The build failed"))
        #expect(ReleaseRun.parse("@unknown start\n✗ without a translation\n@tests").marks.isEmpty)
    }

    @Test func plan() throws {
        let text = "current=2.14.2\nresume=\nminor=2.15\npatch=2.14.3\nnew=Sources/a=b.swift\n"
        let plan = try #require(ReleaseRun.Plan(text))
        #expect(plan.versions == ["2.15", "2.14.3"] && plan.newFiles == ["Sources/a=b.swift"] && plan.dirty.isEmpty)
        // A started release can't change its number.
        #expect(ReleaseRun.Plan(text.replacingOccurrences(of: "resume=", with: "resume=2.15"))?.versions == ["2.15"])
        #expect(ReleaseRun.Plan("✗ Нет связи | No connection") == nil)
    }

    @Test func notesInTwoLanguages() {
        let english = "ScreenShelf 2.15: new\n• One\n\nMore", russian = "ScreenShelf 2.15: новое\n• Раз\n\nЕщё"
        let notes = ReleaseRun.join(english: english + "\n ", russian: russian)
        #expect(notes == "\(english)\n\n\(russian)\n")
        #expect(ReleaseRun.split(notes) == (english, russian))
        #expect(ReleaseRun.split("Only English") == ("Only English", "") && ReleaseRun.split("Ёж") == ("", "Ёж"))
    }

    /// Without the project there is nothing to release, so users never see the button.
    @MainActor @Test func hiddenInReleases() {
        #expect(!ReleaseRun.shared.isAvailable && !ReleaseRun.shared.canStart)
    }
}
