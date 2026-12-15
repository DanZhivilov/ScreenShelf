import AppKit
import SwiftUI

/// Обычные окна (приветствие, настройки) для приложения без иконки в Dock.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var windows: [String: NSWindow] = [:]

    func show<Content: View>(id: String, title: String, size: CGSize,
                             resizable: Bool = false,
                             onClose: (() -> Void)? = nil,
                             @ViewBuilder content: () -> Content) {
        if let window = windows[id] {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: content())
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        if resizable {
            window.styleMask.formUnion([.resizable, .miniaturizable])
        }
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.setContentSize(size)
        window.center()
        windows[id] = window

        let observer = ObserverToken()
        observer.token = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                self?.windows[id] = nil
                // Слушатель больше не нужен — убираем, чтобы не копился.
                if let token = observer.token {
                    NotificationCenter.default.removeObserver(token)
                    observer.token = nil
                }
                onClose?()
                // Отпускаем содержимое окна (картинки редактора и т.п.) сразу после закрытия.
                DispatchQueue.main.async {
                    window?.contentViewController = nil
                }
            }
        }

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close(id: String) {
        windows[id]?.close()
    }
}

/// Хранит токен подписки, чтобы снять её из самого обработчика.
private final class ObserverToken {
    var token: NSObjectProtocol?
}
