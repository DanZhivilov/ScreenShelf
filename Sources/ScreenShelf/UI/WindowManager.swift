import AppKit
import SwiftUI

/// Обычные окна (приветствие, настройки) для приложения без иконки в Dock.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var windows: [String: NSWindow] = [:]
    private var guards: [String: CloseGuard] = [:]
    private var keyHandlers: [String: (NSEvent) -> Bool] = [:]
    /// Как обновить заголовки открытого окна после смены языка.
    private var retitlers: [String: () -> Void] = [:]

    /// Содержимое окон SwiftUI перерисует сам, а заголовки и подписи вкладок — дело AppKit.
    func languageChanged() {
        retitlers.values.forEach { $0() }
    }

    func show<Content: View>(id: String, title: Phrase?, size: CGSize,
                             resizable: Bool = false,
                             toolbar: Bool = false,
                             shouldClose: (() -> Bool)? = nil,
                             onKey: ((NSEvent) -> Bool)? = nil,
                             onClose: (() -> Void)? = nil,
                             @ViewBuilder content: () -> Content) {
        if let window = windows[id] {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: content())
        if toolbar {
            // .toolbar и .searchable из SwiftUI попадают в настоящую панель окна.
            hosting.sceneBridgingOptions = [.toolbars, .title]
        }
        let window = NSWindow(contentViewController: hosting)
        window.title = title?.text ?? ""
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        if resizable {
            window.styleMask.formUnion([.resizable, .miniaturizable])
        }
        window.titlebarAppearsTransparent = !toolbar
        if toolbar { window.toolbarStyle = .unified }
        window.setContentSize(size)
        if let title {
            retitlers[id] = { [weak window] in window?.title = title.text }
        }
        present(window, id: id, shouldClose: shouldClose, onKey: onKey, onClose: onClose)
    }

    /// Окно настроек: вкладки в панели, как в системных программах.
    func showTabs(id: String, title: Phrase, tabs: [(title: Phrase, item: NSTabViewItem)],
                  onClose: (() -> Void)? = nil) {
        if let window = windows[id] {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = NSTabViewController()
        controller.tabStyle = .toolbar
        func labelTabs() {
            for tab in tabs {
                tab.item.label = tab.title.text
                tab.item.viewController?.title = tab.title.text
            }
        }
        labelTabs()
        controller.tabViewItems = tabs.map(\.item)
        let window = NSWindow(contentViewController: controller)
        window.title = title.text
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        retitlers[id] = { [weak window, weak controller] in
            guard let window, let controller else { return }
            // До первого переключения вкладок в заголовке название окна, потом — название вкладки.
            let showsWindowTitle = [title.ru, title.en].contains(window.title)
            labelTabs()
            let index = controller.selectedTabViewItemIndex
            window.title = showsWindowTitle || !tabs.indices.contains(index) ? title.text : tabs[index].title.text
        }
        present(window, id: id, onClose: onClose)
    }

    private func present(_ window: NSWindow, id: String,
                         shouldClose: (() -> Bool)? = nil,
                         onKey: ((NSEvent) -> Bool)? = nil,
                         onClose: (() -> Void)? = nil) {
        window.isReleasedWhenClosed = false
        window.center()
        windows[id] = window
        if let shouldClose {
            let closeGuard = CloseGuard(shouldClose)
            guards[id] = closeGuard
            window.delegate = closeGuard
        }
        keyHandlers[id] = onKey

        let observer = ObserverToken()
        observer.token = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                self?.windows[id] = nil
                self?.guards[id] = nil
                self?.keyHandlers[id] = nil
                self?.retitlers[id] = nil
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

    /// Закрыть сразу, без вопросов.
    func close(id: String) {
        windows[id]?.close()
    }

    /// Закрыть как красной кнопкой: окно может сначала спросить (см. shouldClose).
    func requestClose(id: String) {
        windows[id]?.performClose(nil)
    }

    func window(id: String) -> NSWindow? { windows[id] }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let key = NSApp.keyWindow,
              let id = windows.first(where: { $0.value === key })?.key else { return false }
        return keyHandlers[id]?(event) ?? false
    }

    // MARK: ⌘Q и ⌘W

    private var keyMonitor: Any?

    /// ⌘Q и ⌘W закрывают только окно ScreenShelf (настройки, редактор, полочку),
    /// а не всю программу. Выйти совсем — только через «Выйти» в меню значка.
    /// Клавиши ловим по положению (Q/W), чтобы работало и на русской раскладке.
    func installCloseShortcuts() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let isQuit = event.keyCode == 12   // Q
            let isClose = event.keyCode == 13  // W
            guard modifiers == .command, isQuit || isClose else {
                let handled = MainActor.assumeIsolated { WindowManager.shared.handleKey(event) }
                return handled ? nil : event
            }
            let closed = MainActor.assumeIsolated { WindowManager.shared.closeFrontWindow() }
            // ⌘Q никогда не закрывает программу целиком; ⌘W без нашего окна — как обычно.
            return (closed || isQuit) ? nil : event
        }
    }

    /// Закрывает окно ScreenShelf, которое сейчас в фокусе.
    @discardableResult
    func closeFrontWindow() -> Bool {
        guard let key = NSApp.keyWindow else { return false }
        if key is ShelfPanel {
            AppState.shared.shelf.hide()
            return true
        }
        if windows.values.contains(where: { $0 === key }) {
            key.performClose(nil)
            return true
        }
        return false
    }
}

/// Спрашивает окно, можно ли закрыться (красная кнопка, ⌘W, ⌘Q).
private final class CloseGuard: NSObject, NSWindowDelegate {
    private let shouldClose: () -> Bool

    init(_ shouldClose: @escaping () -> Bool) {
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { shouldClose() }
}

/// Хранит токен подписки, чтобы снять её из самого обработчика.
private final class ObserverToken {
    var token: NSObjectProtocol?
}
