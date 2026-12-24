import SwiftUI

/// Explains why screenshots don't reach the shelf and offers a way to fix it.
/// Closes by itself once the folder works again.
struct FolderHelpView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: state.folderProblem == nil ? "checkmark.circle" : "folder.badge.questionmark")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(state.folderProblem?.title.text ?? tr("Всё работает", "Everything works"))
                    .font(.system(size: 17, weight: .bold))
                Text(state.folderProblem?.explanation.text ?? "")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                switch state.folderProblem {
                case .denied:
                    main(tr("Открыть настройки macOS", "Open System Settings")) { state.openFolderPrivacySettings() }
                    other(tr("Выбрать другую папку…", "Choose Another Folder…")) { state.chooseFolder() }
                case .missing:
                    main(tr("Выбрать папку…", "Choose Folder…")) { state.chooseFolder() }
                    other(tr("Создать «Screenshots» в «Изображениях»", "Create “Screenshots” in Pictures")) {
                        state.useFolder(ScreencaptureSettings.suggestedFolder)
                    }
                case .notSavedAsFiles:
                    main(tr("Сохранять в файлы", "Save as Files")) { state.saveScreenshotsAsFiles() }
                    other(tr("Оставить как есть", "Leave as Is")) { WindowManager.shared.close(id: "folder") }
                case nil:
                    main(tr("Готово", "Done")) { WindowManager.shared.close(id: "folder") }
                }
            }
        }
        .padding(28)
        .frame(width: 420)
    }

    private func main(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
    }

    private func other(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }
}
