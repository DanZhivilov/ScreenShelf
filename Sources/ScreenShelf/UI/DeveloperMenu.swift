import AppKit
import SwiftUI

/// "Developer" in the menu of local builds.
struct DeveloperMenu: View {
    @Environment(AppState.self) private var state
    private let developer = Developer.shared

    var body: some View {
        switch developer.build {
        case .fresh, .building:
            Text(developer.build.text.text)
        case .outdated:
            Button { developer.rebuild() } label: { Label(developer.build.text.text, systemImage: "hammer.fill") }
        case .unknown, .failed:
            Text("⚠︎ \(developer.build.text.text)")
            Button(tr("Пересобрать", "Rebuild")) { developer.rebuild() }
            if case .failed = developer.build {
                Button(tr("Показать лог ошибки", "Show Error Log")) { developer.openLog() }
            }
        }
        Text(tr("Версия \(state.currentVersion), собрана \(developer.builtAt)", "Version \(state.currentVersion), built \(developer.builtAt)"))
        Divider()
        if ReleaseRun.shared.isAvailable {
            Button(tr("Выпустить обновление…", "Release an Update…")) { ReleaseRun.shared.show() }
            Divider()
        }
        Button(tr("Перечитать папку скриншотов", "Reload Screenshots Folder")) { state.startWatching() }
        Button(tr("Открыть журнал", "Open Debug Log")) { state.openDebugLog() }
        Button(tr("Показать приветствие", "Show Welcome Window")) { state.showWelcome() }
    }
}
