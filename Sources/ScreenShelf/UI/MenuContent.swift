import AppKit
import SwiftUI

struct MenuContent: View {
    @Environment(AppState.self) private var state

    var body: some View {
        // Status: whether the app is working and which folder it watches.
        if let problem = state.folderProblem {
            Text("⚠︎ \(problem.title.text)")
            Button(tr("Исправить…", "Fix…")) { state.showFolderHelp() }
        } else {
            Text(tr("● Следит за «\(state.watchedFolder.lastPathComponent)»", "● Watching “\(state.watchedFolder.lastPathComponent)”"))
        }

        updates

        Divider()

        Button(tr("Показать полочку", "Show Shelf")) { state.shelf.toggle() }
            .keyboardShortcut(state.hotKeyPreset.menuShortcut)
        Button(tr("История скринов…", "Screenshot History…")) { state.showHistory() }
            .keyboardShortcut("y")
        Button(tr("Скопировать последний скрин", "Copy Latest Screenshot")) { state.copyLastScreen() }
            .disabled(state.history.isEmpty)
        Button(tr("Открыть папку скринов", "Open Screenshots Folder")) { state.openRoot() }
        if state.archiveAfterDays > 0 {
            Button(tr("Открыть архив", "Open Archive")) { state.openArchive() }
        }
        Menu(tr("Последние", "Recent")) {
            if state.history.isEmpty {
                Text(tr("Пока пусто", "Nothing yet"))
            }
            ForEach(Array(state.history.prefix(10))) { item in
                Button(item.title) { state.reveal(item) }
            }
        }

        Divider()

        Toggle(tr("Всплывать после скрина", "Show Shelf After Screenshot"), isOn: Binding(
            get: { !state.pausePopup },
            set: { state.pausePopup = !$0 }
        ))
        Button(tr("Настройки…", "Settings…")) { state.showSettings() }
            .keyboardShortcut(",")
        Button(tr("Написать разработчику…", "Send Feedback…")) { state.showSettings(tab: .feedback) }

        if let error = state.updateError {
            Divider()
            Text("⚠︎ \(error)")
            Button("Показать лог ошибки") { state.openUpdateLog() }
        }

        Divider()

        if state.isDeveloperBuild {
            Menu("Разработка") {
                Button(state.updating ? "Обновляю… (около минуты)" : "Обновить ScreenShelf") {
                    state.updateApp()
                }
                .disabled(state.updating)
                Text("Версия от \(state.buildTime)")
                Button("Выпустить обновление…") { state.promptRelease() }
                    .disabled(state.updating)
                if let status = state.releaseStatus {
                    Text(status)
                }
                Divider()
                Button("Перечитать папку скриншотов") { state.startWatching() }
                Button("Открыть журнал") { state.openDebugLog() }
                Button("Показать приветствие") { state.showWelcome() }
            }
        }

        Button(tr("Выйти", "Quit ScreenShelf")) { NSApplication.shared.terminate(nil) }
    }

    /// One line: only a new version is a button that stands out.
    @ViewBuilder
    private var updates: some View {
        let status = state.updateStatus(), text = status.text(version: state.currentVersion).text
        switch status {
        case .available:
            Button { state.isDeveloperBuild ? state.updateApp() : state.showUpdateWindow() } label: {
                Label(text, systemImage: "arrow.down.circle.fill")
            }
        case .checking, .latest, .installing:
            Text(text)
        case .unknown:
            Button(tr("Проверить обновления…", "Check for Updates…")) { check() }
        case .failed:
            Text("⚠︎ \(text)")
            Button(tr("Проверить ещё раз…", "Check Again…")) { check() }
        }
    }

    private func check() { Task { await state.checkForUpdates(manual: true, alertIfNone: true) } }
}
