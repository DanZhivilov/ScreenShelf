import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// README: GitHub is asked once a day, however often the app is opened.
    @MainActor
    @Suite struct UpdateCheckTests {
        let state = AppState.shared
        let start = Date()
        let hour: TimeInterval = 3600

        /// Forgets everything the checks have saved.
        private func reset() {
            for key in ["lastUpdateCheck", "foundUpdate", "skippedUpdateVersion", "updateRemindAfter", "installingUpdateVersion", "lastGoodUpdateCheck", "updateCheckError"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            state.availableUpdate = nil
            state.checkingUpdate = false
            state.restoreFoundUpdate()
            state.updateInstallError = nil
            state.installingUpdate = false
            state.fetchLatest = { nil }
        }

        /// Skipped by the user, so its window doesn't open during the tests.
        private func update(_ version: String) -> AvailableUpdate {
            UserDefaults.standard.set(version, forKey: "skippedUpdateVersion")
            return AvailableUpdate(version: version, url: URL(fileURLWithPath: "/nowhere.zip"), notes: "Notes")
        }

        /// The app is open again, but the version is the old one.
        @Test func failedUpdateIsReportedOnce() {
            reset()
            defer { reset() }
            state.reportFailedUpdate(currentVersion: "2.0")
            #expect(state.updateInstallError == nil)
            UserDefaults.standard.set("2.1", forKey: "installingUpdateVersion")
            state.reportFailedUpdate(currentVersion: "2.0")
            #expect(state.updateInstallError?.en.contains("wasn’t installed") == true)
            state.updateInstallError = nil
            state.reportFailedUpdate(currentVersion: "2.0")
            #expect(state.updateInstallError == nil)
            // It went well.
            UserDefaults.standard.set("2.1", forKey: "installingUpdateVersion")
            state.reportFailedUpdate(currentVersion: "2.1")
            #expect(state.updateInstallError == nil)
        }

        @Test func cancelledUpdateSaysSo() {
            reset()
            defer { reset() }
            state.installingUpdate = true
            state.updateCancelled()
            #expect(!state.installingUpdate && state.updateInstallError?.en.contains("didn’t quit") == true)
        }

        @Test func onceADayWhateverTheNumberOfLaunches() async {
            reset()
            defer { reset() }
            var asked = 0
            state.fetchLatest = { asked += 1; return nil }
            for hours in [0, 0.1, 1, 8, 23.9] { await state.checkForUpdatesIfDue(now: start + hours * hour) }
            #expect(asked == 1)
            await state.checkForUpdatesIfDue(now: start + 24.1 * hour)
            #expect(asked == 2)
            await state.checkForUpdatesIfDue(now: start + 30 * hour)
            #expect(asked == 2)
        }

        @Test func offlineIsTriedAgain() async {
            reset()
            defer { reset() }
            var asked = 0
            state.fetchLatest = { asked += 1; throw Updater.CheckError.network }
            await state.checkForUpdatesIfDue(now: start)
            await state.checkForUpdatesIfDue(now: start + hour)
            #expect(asked == 2)
            // GitHub has answered, even if with an error: that was the request of the day.
            state.fetchLatest = { asked += 1; throw Updater.CheckError.badResponse }
            await state.checkForUpdatesIfDue(now: start + 2 * hour)
            await state.checkForUpdatesIfDue(now: start + 3 * hour)
            #expect(asked == 3)
        }

        @Test func checkNowAlwaysAsks() async {
            reset()
            defer { reset() }
            var asked = 0
            state.fetchLatest = { asked += 1; return nil }
            await state.checkForUpdates(manual: true)
            await state.checkForUpdates(manual: true)
            #expect(asked == 2)
            // It counts as the check of the day.
            await state.checkForUpdatesIfDue(now: Date() + hour)
            #expect(asked == 2)
        }

        /// Without a request at launch the menu still offers the update.
        @Test func foundUpdateIsRemembered() async {
            reset()
            defer { reset() }
            let found = update("99.1")
            state.fetchLatest = { found }
            await state.checkForUpdatesIfDue(now: start)
            state.availableUpdate = nil
            state.restoreFoundUpdate()
            #expect(state.availableUpdate == found)
            // Installed already.
            state.restoreFoundUpdate(currentVersion: "99.1")
            #expect(state.availableUpdate == nil)
        }

        // MARK: What the menu says

        @Test func latestOnlyAfterAnAnswer() async {
            reset()
            defer { reset() }
            #expect(state.updateStatus() == .unknown, "nobody has asked yet")
            state.fetchLatest = { throw Updater.CheckError.network }
            await state.checkForUpdates()
            #expect(state.updateStatus() == .failed(.network))
            state.fetchLatest = { throw Updater.CheckError.badResponse }
            await state.checkForUpdates()
            #expect(state.updateStatus() == .failed(.badResponse))
            // The same after a relaunch.
            state.restoreFoundUpdate()
            #expect(state.updateStatus() == .failed(.badResponse))
            state.fetchLatest = { nil }
            await state.checkForUpdates()
            #expect(state.updateStatus() == .latest)
            state.restoreFoundUpdate()
            #expect(state.updateStatus() == .latest)
            // Checks are turned off: an old answer means nothing.
            #expect(state.updateStatus(now: Date() + 72 * hour) == .unknown)
        }

        @Test func newVersionStaysWhenTheNetworkIsGone() async {
            reset()
            defer { reset() }
            let found = update("99.1")
            state.fetchLatest = { found }
            await state.checkForUpdates()
            #expect(state.updateStatus() == .available("99.1"))
            state.fetchLatest = { throw Updater.CheckError.network }
            await state.checkForUpdates()
            #expect(state.updateStatus() == .available("99.1"))
            state.installingUpdate = true
            #expect(state.updateStatus() == .installing("99.1"))
        }

        @Test func checkingIsVisible() async {
            reset()
            defer { reset() }
            var during: UpdateStatus?
            state.fetchLatest = { during = self.state.updateStatus(); return nil }
            await state.checkForUpdates()
            #expect(during == .checking && state.updateStatus() == .latest)
        }

        @Test func onlyANewVersionCallsForAClick() {
            let all: [UpdateStatus] = [.unknown, .checking, .latest, .available("3.0"), .installing("3.0"), .failed(.network), .failed(.badResponse)]
            #expect(all.filter(\.isProminent) == [.available("3.0")])
            #expect(Set(all.map { $0.text(version: "2.0").ru }).count == all.count)
            #expect(UpdateStatus.latest.text(version: "2.0") == Phrase("У тебя последняя версия, 2.0", "You’re up to date: 2.0"))
            #expect(UpdateStatus.available("3.0").text(version: "2.0") == Phrase("Обновить до 3.0", "Update to 3.0"))
            for error in [Updater.CheckError.network, .badResponse] {
                #expect(!UpdateStatus.failed(error).text(version: "2.0").ru.contains("последняя"))
            }
        }

        /// 2.14.2 has not saved whether its last check went well, so the first launch of a newer version asks.
        @Test func firstLaunchAfterAnOlderVersion() async {
            reset()
            defer { reset() }
            UserDefaults.standard.set(start, forKey: "lastUpdateCheck")
            var asked = 0
            state.fetchLatest = { asked += 1; return nil }
            await state.checkForUpdatesIfDue(now: start + hour)
            await state.checkForUpdatesIfDue(now: start + 2 * hour)
            #expect(asked == 1)
        }

        /// A release without the file to install is not "up to date".
        @Test func releaseAnswers() throws {
            func answer(_ tag: String, _ assets: String) throws -> AvailableUpdate? {
                try Updater.update(from: Data(#"{"tag_name":"\#(tag)","body":"New","assets":[\#(assets)]}"#.utf8), current: "2.14.2")
            }
            let zip = #"{"name":"ScreenShelf.zip","browser_download_url":"https://example.com/a.zip"}"#
            #expect(try answer("v2.15", zip)?.version == "2.15")
            #expect(try answer("v2.14.2", zip) == nil && answer("v2.14.2", "") == nil)
            #expect(throws: Updater.CheckError.badResponse) { try answer("v2.15", "") }
            #expect(throws: Updater.CheckError.badResponse) { try Updater.update(from: Data("{}".utf8), current: "2.14.2") }
        }

        @Test func nextCheckTime() {
            #expect(Updater.untilNextCheck(last: nil, now: start) == 0)
            #expect(Updater.untilNextCheck(last: start, now: start + 23 * hour) == hour)
            #expect(Updater.untilNextCheck(last: start, now: start + 25 * hour) == 0)
            // The clock was set back: don't wait for a year.
            #expect(Updater.untilNextCheck(last: start + 9000 * hour, now: start) == 0)
        }
    }
}
