import AppKit
import SwiftUI

struct MenuContent: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if let problem = state.problem {
            Text(problem)
            Divider()
        }

        Text("Папка: \(state.watchedFolder.lastPathComponent)")
        Button("Перечитать папку скриншотов") { state.startWatching() }

        Divider()

        Button("Показать полочку  \(state.hotKeyPreset.title)") { state.shelf.toggle() }
        Button("Открыть папку") { state.openRoot() }
        Menu("Последние 10") {
            if state.history.isEmpty {
                Text("Пока пусто")
            }
            ForEach(Array(state.history.prefix(10))) { item in
                Button(item.displayName) { state.reveal(item) }
            }
        }

        Divider()

        Toggle("Полочка всплывает сама", isOn: Binding(
            get: { !state.pausePopup },
            set: { state.pausePopup = !$0 }
        ))
        Button("Настройки…") { state.showSettings() }
            .keyboardShortcut(",")

        Divider()

        Text("Версия от \(state.buildTime)")
        Button(state.updating ? "Обновляю… (около минуты)" : "Обновить ScreenShelf") {
            state.updateApp()
        }
        .disabled(state.updating)
        if let error = state.updateError {
            Text(error)
            Button("Показать лог ошибки") { state.openUpdateLog() }
        }
        Button(state.publishing ? "Отправляю на GitHub…" : "Отправить на GitHub") {
            state.publishToGitHub()
        }
        .disabled(state.publishing)
        if let result = state.publishResult {
            Text(result)
            if result != "Отправлено на GitHub ✓" {
                Button("Показать лог отправки") { state.openPublishLog() }
            }
        }

        Divider()

        Button("Выйти") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
