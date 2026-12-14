import AppKit
import SwiftUI

struct MenuContent: View {
    @Environment(AppState.self) private var state

    var body: some View {
        // Статус: работает ли приложение и за какой папкой следит.
        if let problem = state.problem {
            Text("⚠︎ \(problem)")
            Button("Попробовать снова") { state.startWatching() }
        } else {
            Text("● Следит за «\(state.watchedFolder.lastPathComponent)»")
        }

        Divider()

        Button("Показать полочку  \(state.hotKeyPreset.title)") { state.shelf.toggle() }
        Button("Открыть папку скринов") { state.openRoot() }
        Menu("Последние") {
            if state.history.isEmpty {
                Text("Пока пусто")
            }
            ForEach(Array(state.history.prefix(10))) { item in
                Button(item.displayName) { state.reveal(item) }
            }
        }

        Divider()

        Toggle("Всплывать после скрина", isOn: Binding(
            get: { !state.pausePopup },
            set: { state.pausePopup = !$0 }
        ))
        Button("Настройки…") { state.showSettings() }
            .keyboardShortcut(",")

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
                Divider()
                Button("Перечитать папку скриншотов") { state.startWatching() }
                Button("Открыть журнал") { state.openDebugLog() }
            }
        }

        Button("Выйти") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
