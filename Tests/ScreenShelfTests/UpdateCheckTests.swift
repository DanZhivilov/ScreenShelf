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
            for key in ["lastUpdateCheck", "foundUpdate", "skippedUpdateVersion", "updateRemindAfter", "installingUpdateVersion"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            state.availableUpdate = nil
            state.updateStatus = nil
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

        @Test func nextCheckTime() {
            #expect(Updater.untilNextCheck(last: nil, now: start) == 0)
            #expect(Updater.untilNextCheck(last: start, now: start + 23 * hour) == hour)
            #expect(Updater.untilNextCheck(last: start, now: start + 25 * hour) == 0)
            // The clock was set back: don't wait for a year.
            #expect(Updater.untilNextCheck(last: start + 9000 * hour, now: start) == 0)
        }
    }
}
