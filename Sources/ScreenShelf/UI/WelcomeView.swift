import AppKit
import SwiftUI

/// Welcome window on first launch: what this is, two settings, and the first screenshot.
struct WelcomeView: View {
    static let size = CGSize(width: 460, height: 500)

    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch state.welcomeStep {
                case .hello: hello
                case .setup: setup
                case .firstShot: firstShot
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)

            VStack(spacing: 16) {
                Button {
                    state.continueWelcome()
                } label: {
                    Text(buttonTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)

                dots
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: state.welcomeStep)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: state.welcomeShot)
        .padding(.horizontal, 40)
        .padding(.top, 36)
        .padding(.bottom, 22)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var buttonTitle: String {
        switch state.welcomeStep {
        case .hello, .setup: tr("Продолжить", "Continue")
        case .firstShot: state.welcomeShot == nil ? tr("Сделаю позже", "I’ll Do It Later") : tr("Готово", "Done")
        }
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(AppState.WelcomeStep.allCases, id: \.self) { step in
                Circle()
                    .fill(Color.primary.opacity(step == state.welcomeStep ? 0.55 : 0.18))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Шаг \(state.welcomeStep.rawValue + 1) из 3", "Step \(state.welcomeStep.rawValue + 1) of 3"))
    }

    // MARK: Steps

    private var hello: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .accessibilityHidden(true)
                heading(tr("Это ScreenShelf", "Welcome to ScreenShelf"),
                        tr("Твои скрины сами получают имена.", "Your screenshots name themselves."))
            }
            VStack(alignment: .leading, spacing: 18) {
                row("text.viewfinder", tr("Имя берётся из текста на скрине", "Named after the text in them"))
                row("rectangle.stack", tr("Полочка в углу — перетащи скрин в любой чат", "A shelf in the corner. Drag into any chat"))
                row("lock", tr("Скрины не покидают Мак", "Nothing leaves your Mac"))
            }
        }
    }

    private var setup: some View {
        VStack(spacing: 24) {
            heading(tr("Две настройки", "Two quick settings"),
                    tr("Их можно поменять в любой момент.", "You can change them anytime."))

            VStack(spacing: 0) {
                Toggle(isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Открывать при входе", "Open at login"))
                            .font(.system(size: 14, weight: .semibold))
                        Text(tr("Иначе после перезагрузки ScreenShelf придётся открыть самому.",
                                "Otherwise you’ll need to open ScreenShelf after each restart."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .controlSize(.large)
                .padding(16)

                Divider().padding(.horizontal, 16)

                HStack {
                    Text(tr("Папка скринов", "Screenshots folder"))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    folderMenu
                }
                .padding(16)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if let error = state.loginError {
                Text(error.text).font(.system(size: 12)).foregroundStyle(.red)
            }

            Text(tr("macOS может спросить доступ к этой папке. Нажми «Разрешить».",
                    "macOS may ask for access to this folder. Click Allow."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var firstShot: some View {
        if let problem = state.folderProblem {
            VStack(spacing: 20) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                heading(problem.title.text, problem.explanation.text)
                Button(tr("Исправить…", "Fix…")) { state.showFolderHelp() }
                    .controlSize(.large)
            }
        } else if let shot = state.welcomeShot {
            VStack(spacing: 20) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                heading(shot.title, tr("Так теперь называется твой скрин. Он на полочке в углу экрана.",
                                       "That’s the name of your screenshot now. It’s on the shelf in the corner of your screen."))
                Text(tr("Открыть полочку в любой момент: \(state.hotKeyPreset.title)", "Open the shelf anytime with \(state.hotKeyPreset.title)"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 28) {
                HStack(spacing: 10) {
                    key("⌘"); key("⇧"); key("4")
                }
                .accessibilityElement()
                .accessibilityLabel(tr("Command, Shift, 4", "Command, Shift, 4"))
                heading(tr("Сделай первый скрин", "Take your first screenshot"),
                        tr("Нажми эти клавиши и выдели любую область с текстом.",
                           "Press these keys and select any area with text."))
            }
        }
    }

    // MARK: Parts

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 14))
        }
    }

    private func key(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 26, weight: .medium, design: .rounded))
            .frame(width: 60, height: 60)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.14)))
    }

    /// The current folder stays unless the user picks another one. Nothing changes until Continue.
    private var folderMenu: some View {
        Menu {
            Button(tr("Оставить «\(state.watchedFolder.lastPathComponent)»", "Keep “\(state.watchedFolder.lastPathComponent)”")) {
                state.welcomeFolder = nil
            }
            Button(tr("Папка «Screenshots» в «Изображениях»", "“Screenshots” in Pictures")) {
                state.welcomeFolder = ScreencaptureSettings.suggestedFolder
            }
            Button(tr("Выбрать папку…", "Choose Folder…")) {
                if let folder = state.pickFolder() { state.welcomeFolder = folder }
            }
        } label: {
            Text((state.welcomeFolder ?? state.watchedFolder).lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: 180, alignment: .trailing)
        .help((state.welcomeFolder ?? state.watchedFolder).path)
        .accessibilityLabel(tr("Папка скринов", "Screenshots folder"))
    }
}
